from datetime import date, timedelta
from django.db.models import Q
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from rest_framework import generics, status
from rest_framework.response import Response
from rest_framework.views import APIView
from rest_framework.permissions import AllowAny, IsAuthenticated

from .permissions import IsLegalAdministrator
from .models import (
    Category,
    Law,
    LegalSection,
    LegalMatter,
    LegalSectionVersion,
    LegalUpdateRecord,
    DatabaseSyncInfo,
    PublishedLegalUpdate,
    AwarenessTopic,
    AwarenessTopicVersion,
)
from .serializers import (
    CategorySerializer,
    LawSerializer,
    LegalSectionSerializer,
    LegalMatterSerializer,
    LegalSectionVersionSerializer,
    LegalUpdateRecordSerializer,
    DatabaseSyncInfoSerializer,
    PublishedLegalUpdateSerializer,
    AwarenessTopicSerializer,
)
from .updater import (
    check_official_sources,
    approve_update,
    publish_update,
    approve_and_publish_update,
    reject_update,
    request_verification_update,
    get_sync_overview,
    validate_legal_update_record,
)


# ─────────────────────────────────────────────────────────
# PUBLIC / USER ENDPOINTS
# ─────────────────────────────────────────────────────────

class HealthCheckView(APIView):
    """
    Production health check endpoint.
    Tests database connectivity without leaking credentials or secrets.
    """
    permission_classes = [AllowAny]

    def get(self, request):
        db_status = "connected"
        migrated = False
        try:
            from django.db import connection
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
                cursor.execute("PRAGMA table_info(laws_legalsection)")
                cols = [row[1] for row in cursor.fetchall()]
                cursor.execute("PRAGMA table_info(laws_category)")
                cat_cols = [row[1] for row in cursor.fetchall()]
                cursor.execute("PRAGMA table_info(laws_legalupdaterecord)")
                rec_cols = [row[1] for row in cursor.fetchall()]
                cursor.execute("PRAGMA table_info(laws_databasesyncinfo)")
                sync_cols = [row[1] for row in cursor.fetchall()]
                cursor.execute("SELECT name FROM sqlite_master WHERE type='table' AND name='accounts_userroleauditlog'")
                has_audit_table = bool(cursor.fetchone())

                if ('provision_key' not in cols or
                    'name_hi' not in cat_cols or
                    'act_name' not in rec_cols or
                    'last_source_check_status' not in sync_cols or
                    not has_audit_table):
                    from django.core.management import call_command
                    call_command('migrate', interactive=False)
                    migrated = True

            import re
            empty_keys = LegalSection.objects.filter(provision_key='')
            if empty_keys.exists():
                for s in empty_keys:
                    clean = re.sub(r'[^a-zA-Z0-9]', '_', s.section_number.lower()).strip('_')
                    clean = re.sub(r'_+', '_', clean)
                    s.provision_key = f"{s.law_id}_{clean}"
                    s.save(update_fields=['provision_key'])

        except Exception as e:
            db_status = f"error: {str(e)}"

        resp_data = {
            "status": "ok",
            "service": "LegalGuide API",
            "database": db_status,
            "migrated": migrated,
        }
        return Response(resp_data, status=status.HTTP_200_OK)


class CategoryListView(generics.ListAPIView):
    queryset = Category.objects.all()
    serializer_class = CategorySerializer
    permission_classes = [AllowAny]


class LawListView(generics.ListAPIView):
    queryset = Law.objects.all()
    serializer_class = LawSerializer
    permission_classes = [AllowAny]


class LegalSectionListView(generics.ListAPIView):
    serializer_class = LegalSectionSerializer
    permission_classes = [AllowAny]

    def get_queryset(self):
        valid_published_statuses = ["current", "historical", "amended", "repealed"]
        qs = LegalSection.objects.filter(status__in=valid_published_statuses).select_related("law")
        law_id = self.request.query_params.get("law_id")
        if law_id:
            qs = qs.filter(law_id=law_id)
        status_param = self.request.query_params.get("status")
        if status_param and status_param.lower() != "all":
            if status_param.lower() in valid_published_statuses:
                qs = qs.filter(status=status_param.lower())
            else:
                qs = qs.none()
        return qs.order_by("law_id", "id").distinct()


class LegalMatterListView(generics.ListAPIView):
    queryset = LegalMatter.objects.all()
    serializer_class = LegalMatterSerializer
    permission_classes = [AllowAny]


class LegalSyncView(APIView):
    """
    Incremental delta synchronization endpoint for mobile clients.
    Supports ?since=<ISO_TIMESTAMP>.
    If since is provided, only modified and new records are transferred.
    """
    permission_classes = [AllowAny]

    def get(self, request):
        since_param = request.query_params.get("since")
        since_dt = None
        if since_param:
            try:
                since_dt = parse_datetime(since_param)
            except Exception:
                since_dt = None

        sync_info = DatabaseSyncInfo.get_info()
        now = timezone.now()

        valid_published_statuses = ["current", "historical", "amended", "repealed"]
        if since_dt:
            categories_qs = Category.objects.filter(updated_at__gt=since_dt)
            laws_qs = Law.objects.filter(updated_at__gt=since_dt)
            sections_qs = LegalSection.objects.filter(updated_at__gt=since_dt, status__in=valid_published_statuses)
            matters_qs = LegalMatter.objects.filter(updated_at__gt=since_dt)
            versions_qs = LegalSectionVersion.objects.filter(archived_at__gt=since_dt)
            awareness_qs = AwarenessTopic.objects.filter(status="published", enabled=True, updated_at__gt=since_dt)
            is_incremental = True
        else:
            categories_qs = Category.objects.all()
            laws_qs = Law.objects.all()
            sections_qs = LegalSection.objects.filter(status__in=valid_published_statuses)
            matters_qs = LegalMatter.objects.all()
            versions_qs = LegalSectionVersion.objects.all()
            awareness_qs = AwarenessTopic.objects.filter(status="published", enabled=True)
            is_incremental = False

        # Deleted / repealed section IDs
        deleted_ids = list(
            LegalSection.objects.filter(status="repealed").values_list("id", flat=True)
        )

        return Response({
            "sync_timestamp": now.isoformat(),
            "server_version": sync_info.server_version,
            "is_incremental": is_incremental,
            "source_name": sync_info.primary_source_name,
            "source_url": sync_info.primary_source_url,
            "last_verified": date.today().isoformat(),
            "categories": CategorySerializer(categories_qs, many=True).data,
            "laws": LawSerializer(laws_qs, many=True).data,
            "sections": LegalSectionSerializer(sections_qs, many=True).data,
            "matters": LegalMatterSerializer(matters_qs, many=True).data,
            "versions": LegalSectionVersionSerializer(versions_qs, many=True).data,
            "awareness_topics": AwarenessTopicSerializer(awareness_qs, many=True).data,
            "deleted_section_ids": deleted_ids if is_incremental else [],
        }, status=status.HTTP_200_OK)


class DatabaseSyncStatusView(APIView):
    """Returns database sync status, official source verification, and update counts."""
    permission_classes = [AllowAny]

    def get(self, request):
        overview = get_sync_overview()
        return Response(overview, status=status.HTTP_200_OK)


# ─────────────────────────────────────────────────────────
# USER: Published Legal Updates  (VERIFIED, PUBLISHED only)
# Normal users receive ONLY what has been admin-approved.
# ─────────────────────────────────────────────────────────

class PublishedLegalUpdatesView(APIView):
    """
    Returns the list of published (admin-approved) legal updates for normal users.
    Enforces the 15-day publication retention window for the user-facing listing.
    Supports ?since=<ISO_TIMESTAMP> for incremental sync.
    Optionally filter with ?latest=1 to return only the newest N updates.
    """
    permission_classes = [AllowAny]

    def get(self, request):
        since_param = request.query_params.get("since")
        latest_param = request.query_params.get("latest")
        all_published = PublishedLegalUpdate.objects.filter(
            Q(source_update_record__isnull=True) | Q(source_update_record__status="published")
        )
        # Compute the timestamp of the latest published legal update overall
        latest_published = all_published.order_by("-published_at").first()
        last_updated_ts = latest_published.published_at.isoformat() if latest_published and latest_published.published_at else None

        # 15-day publication retention window for published updates listing
        now = timezone.now()
        retention_cutoff = now - timedelta(days=15)
        # Safely handle records with missing publication timestamps without silent deletion
        qs = all_published.filter(
            Q(published_at__gte=retention_cutoff) | Q(published_at__isnull=True)
        )

        if since_param:
            try:
                since_dt = parse_datetime(since_param)
                if since_dt:
                    qs = qs.filter(published_at__gt=since_dt)
            except Exception:
                pass
        if latest_param:
            try:
                qs = qs[:int(latest_param)]
            except ValueError:
                pass
        serializer = PublishedLegalUpdateSerializer(qs, many=True)
        return Response({
            "count": qs.count() if not latest_param else len(serializer.data),
            "last_sync": now.isoformat(),
            "last_updated": last_updated_ts,
            "retention_days": 15,
            "updates": serializer.data,
        }, status=status.HTTP_200_OK)



class PublishedLegalUpdateDetailView(APIView):
    """Returns detail for a single published legal update."""
    permission_classes = [AllowAny]

    def get(self, request, pk):
        try:
            update = PublishedLegalUpdate.objects.filter(
                Q(source_update_record__isnull=True) | Q(source_update_record__status="published")
            ).get(pk=pk)
        except PublishedLegalUpdate.DoesNotExist:
            return Response({"error": "Not found."}, status=status.HTTP_404_NOT_FOUND)
        return Response(PublishedLegalUpdateSerializer(update).data)


# ─────────────────────────────────────────────────────────
# ADMIN-ONLY ENDPOINTS  (IsLegalAdministrator enforced on every route)
# ─────────────────────────────────────────────────────────

class AdminCheckUpdatesView(APIView):
    """
    Triggers an official government source scan (India Code, Gazette of India, e-Gazette).
    Stages any newly detected amendments, replacements, or notifications into LegalUpdateRecord
    with status='pending_review' or 'detected'.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        admin_user = request.user.username if request.user else "admin"
        created = check_official_sources(requested_by=admin_user)
        sync_info = DatabaseSyncInfo.get_info()
        serializer = LegalUpdateRecordSerializer(created, many=True)
        return Response({
            "message": f"Source check complete. {sync_info.last_source_check_status}.",
            "status": sync_info.last_source_check_status,
            "summary": sync_info.last_source_check_summary,
            "last_source_check": sync_info.last_source_check.isoformat() if sync_info.last_source_check else None,
            "new_updates_count": len(created),
            "updates": serializer.data,
        }, status=status.HTTP_200_OK)


class AdminApproveUpdateView(APIView):
    """
    Approves a staged update without immediately publishing it to canonical active laws.
    Marks status='approved', records admin username, review timestamp, and notes.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        update_id = request.data.get("update_id")
        notes = request.data.get("notes", "")
        if not update_id:
            return Response({"error": "update_id is required"}, status=status.HTTP_400_BAD_REQUEST)

        try:
            admin_user = request.user.username if request.user else "admin"
            record = approve_update(update_id, admin_user=admin_user, notes=notes)
            return Response({
                "message": f"Update {record.id} for section '{record.section_number}' approved. Ready for publication.",
                "record": LegalUpdateRecordSerializer(record).data,
            }, status=status.HTTP_200_OK)
        except Exception as e:
            return Response({"error": str(e)}, status=status.HTTP_400_BAD_REQUEST)


class AdminPublishUpdateView(APIView):
    """
    Publishes an approved update into the canonical LegalSection database.
    Performs validation, updates the section, archives the previous version in LegalSectionVersion,
    increments the database sync version, marks status='published', and creates a PublishedLegalUpdate notification.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        update_id = request.data.get("update_id")
        if not update_id:
            return Response({"error": "update_id is required"}, status=status.HTTP_400_BAD_REQUEST)

        try:
            admin_user = request.user.username if request.user else "admin"
            section, pub_notif = publish_update(update_id, admin_user=admin_user)
            return Response({
                "message": f"Section {section.section_number} updated to version {section.version}. Published to mobile clients.",
                "section": LegalSectionSerializer(section).data,
                "published_notification": PublishedLegalUpdateSerializer(pub_notif).data if pub_notif else None,
            }, status=status.HTTP_200_OK)
        except Exception as e:
            return Response({"error": str(e)}, status=status.HTTP_400_BAD_REQUEST)


class AdminApproveAndPublishUpdateView(APIView):
    """
    Single-step workflow: approves and immediately publishes a staged update.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        update_id = request.data.get("update_id")
        notes = request.data.get("notes", "")
        if not update_id:
            return Response({"error": "update_id is required"}, status=status.HTTP_400_BAD_REQUEST)

        try:
            admin_user = request.user.username if request.user else "admin"
            section, pub_notif = approve_and_publish_update(update_id, admin_user=admin_user, notes=notes)
            return Response({
                "message": f"Section {section.section_number} approved and published to version {section.version}.",
                "section": LegalSectionSerializer(section).data,
                "published_notification": PublishedLegalUpdateSerializer(pub_notif).data if pub_notif else None,
            }, status=status.HTTP_200_OK)
        except Exception as e:
            return Response({"error": str(e)}, status=status.HTTP_400_BAD_REQUEST)


class AdminRejectUpdateView(APIView):
    """
    Rejects a staged update record.
    Requires a non-empty rejection reason.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        update_id = request.data.get("update_id")
        reason = request.data.get("reason", "").strip()
        if not update_id:
            return Response({"error": "update_id is required"}, status=status.HTTP_400_BAD_REQUEST)
        if not reason:
            return Response({"error": "A rejection reason is required."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            admin_user = request.user.username if request.user else "admin"
            record = reject_update(update_id, admin_user=admin_user, reason=reason)
            return Response({
                "message": f"Update {record.id} rejected.",
                "record": LegalUpdateRecordSerializer(record).data,
            }, status=status.HTTP_200_OK)
        except Exception as e:
            return Response({"error": str(e)}, status=status.HTTP_400_BAD_REQUEST)


class AdminRequestVerificationView(APIView):
    """
    Marks an update record as 'needs_verification' and appends review notes.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        update_id = request.data.get("update_id")
        notes = request.data.get("notes", "").strip()
        if not update_id:
            return Response({"error": "update_id is required"}, status=status.HTTP_400_BAD_REQUEST)
        if not notes:
            return Response({"error": "Verification notes explaining what needs to be checked are required."}, status=status.HTTP_400_BAD_REQUEST)

        try:
            admin_user = request.user.username if request.user else "admin"
            record = request_verification_update(update_id, admin_user=admin_user, notes=notes)
            return Response({
                "message": f"Update {record.id} flagged for verification.",
                "record": LegalUpdateRecordSerializer(record).data,
            }, status=status.HTTP_200_OK)
        except Exception as e:
            return Response({"error": str(e)}, status=status.HTTP_400_BAD_REQUEST)


class AdminEditUpdateView(APIView):
    """
    Allows administrators to edit the proposed text, punishment, source, or effective date
    of a staged update record before approving or publishing it.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def patch(self, request, pk):
        try:
            record = LegalUpdateRecord.objects.get(pk=pk)
        except LegalUpdateRecord.DoesNotExist:
            return Response({"error": f"Update record {pk} not found."}, status=status.HTTP_404_NOT_FOUND)

        if record.status in ["approved", "published"]:
            return Response(
                {"error": f"Cannot edit record in '{record.status}' state. Only pending or verification-flagged updates can be modified."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        editable_fields = [
            "title", "proposed_text", "proposed_punishment", "bailable", "cognizable",
            "compoundable", "triable_by", "source_name", "source_url", "gazette_notification_number",
            "effective_date", "notes", "update_type", "section_number", "provision_key",
        ]
        for field in editable_fields:
            if field in request.data:
                setattr(record, field, request.data[field])

        # Validate with official validation engine
        validation = validate_legal_update_record(record)
        if not validation["is_valid"]:
            return Response({
                "error": "Validation failed.",
                "errors": validation["errors"],
                "warnings": validation["warnings"],
            }, status=status.HTTP_400_BAD_REQUEST)

        record.save()
        return Response({
            "message": f"Update record {record.id} modified successfully.",
            "record": LegalUpdateRecordSerializer(record).data,
            "validation": validation,
        }, status=status.HTTP_200_OK)


class AdminPendingUpdatesView(APIView):
    """
    Returns pending, unverified, and approved update records awaiting admin review or publication.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        status_filter = request.query_params.get("status")
        if status_filter:
            qs = LegalUpdateRecord.objects.filter(status=status_filter).order_by("-detected_at")
        else:
            qs = LegalUpdateRecord.objects.filter(
                status__in=["pending_review", "pending", "detected", "needs_verification", "approved"]
            ).order_by("-detected_at")

        days_param = request.query_params.get("days")
        if days_param:
            try:
                days = int(days_param)
                cutoff = timezone.now() - timedelta(days=days)
                qs = qs.filter(
                    Q(detected_at__gte=cutoff) | Q(detected_at__isnull=True)
                )
            except (ValueError, TypeError):
                pass

        search_filter = request.query_params.get("search", "").strip()
        if search_filter:
            qs = qs.filter(
                Q(proposed_title__icontains=search_filter)
                | Q(section_number__icontains=search_filter)
                | Q(act_name__icontains=search_filter)
                | Q(law__name__icontains=search_filter)
                | Q(law__short_name__icontains=search_filter)
            )

        return Response({
            "count": qs.count(),
            "updates": LegalUpdateRecordSerializer(qs, many=True).data,
        }, status=status.HTTP_200_OK)


class AdminAllUpdatesView(APIView):
    """
    Returns all update records (pending, approved, published, rejected, needs_verification).
    Supports filters: status, update_type, search, days (retention window), review_only.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        qs = LegalUpdateRecord.objects.all().order_by("-detected_at")

        days_param = request.query_params.get("days")
        if days_param:
            try:
                days = int(days_param)
                cutoff = timezone.now() - timedelta(days=days)
                qs = qs.filter(
                    Q(detected_at__gte=cutoff) | Q(detected_at__isnull=True)
                )
            except (ValueError, TypeError):
                pass

        review_only = request.query_params.get("review_only")
        if review_only and review_only.lower() in ("1", "true", "yes"):
            qs = qs.filter(
                status__in=["pending_review", "pending", "detected", "needs_verification", "approved", "rejected"]
            )

        status_filter = request.query_params.get("status")
        if status_filter:
            qs = qs.filter(status=status_filter)

        update_type_filter = request.query_params.get("update_type")
        if update_type_filter:
            qs = qs.filter(update_type=update_type_filter)

        search = request.query_params.get("search", "").strip()
        if search:
            qs = qs.filter(
                Q(proposed_title__icontains=search)
                | Q(section_number__icontains=search)
                | Q(act_name__icontains=search)
                | Q(law__name__icontains=search)
                | Q(law__short_name__icontains=search)
            )

        return Response({
            "count": qs.count(),
            "updates": LegalUpdateRecordSerializer(qs, many=True).data,
        }, status=status.HTTP_200_OK)


class AdminSectionVersionsView(APIView):
    """
    Returns all historical versions (LegalSectionVersion) for a section.
    Allows administrators to audit every past text, punishment, amendment, and gazette notice.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request, pk):
        try:
            sec = LegalSection.objects.get(pk=pk)
        except LegalSection.DoesNotExist:
            return Response({"error": "Legal section not found."}, status=status.HTTP_404_NOT_FOUND)

        versions = sec.versions.all().order_by("-version_number")
        return Response({
            "section_id": sec.id,
            "section_number": sec.section_number,
            "current_version": sec.version,
            "status": sec.status,
            "versions_count": versions.count(),
            "versions": LegalSectionVersionSerializer(versions, many=True).data,
        }, status=status.HTTP_200_OK)


class AdminLegalDatabaseView(APIView):
    """
    Admin-only comprehensive database view:
    - total laws/acts, sections, versions
    - dynamic list of acts with verified sections count
    - section status breakdown (current, amended, historical, repealed)
    - pending / approved / rejected update counts
    - published notifications count
    - last sync info
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        from django.db.models import Q
        sync_info = DatabaseSyncInfo.get_info()
        overview = get_sync_overview()

        acts_qs = Law.objects.all().select_related("category").prefetch_related("sections")

        search_query = request.query_params.get("search", "").strip()
        if search_query:
            acts_qs = acts_qs.filter(
                Q(name__icontains=search_query) |
                Q(short_name__icontains=search_query) |
                Q(year__icontains=search_query) |
                Q(category__name__icontains=search_query)
            )

        status_filter = request.query_params.get("status", "").strip().lower()
        if status_filter and status_filter != "all":
            if status_filter in ["amended", "historical"]:
                acts_qs = acts_qs.filter(sections__status=status_filter).distinct()
            elif status_filter in ["current", "repealed"]:
                acts_qs = acts_qs.filter(
                    Q(sections__status=status_filter) | Q(status=status_filter)
                ).distinct()
            else:
                acts_qs = acts_qs.none()

        domain_filter = request.query_params.get("domain", "").strip()
        if domain_filter and domain_filter.lower() != "all":
            acts_qs = acts_qs.filter(category__name__iexact=domain_filter)

        acts_list = []
        for law in acts_qs:
            secs = law.sections.all()
            acts_list.append({
                "id": law.id,
                "name": law.name,
                "short_name": law.short_name,
                "year": law.year,
                "act_number": law.act_number,
                "domain": law.category.name if law.category else "General",
                "category_id": law.category_id,
                "status": law.status,
                "source_name": law.source_name,
                "source_url": law.source_url,
                "last_verified": law.last_verified.isoformat() if law.last_verified else None,
                "updated_at": law.updated_at.isoformat() if law.updated_at else None,
                "verified_sections_count": secs.count(),
                "sections_count": secs.count(),
                "current_sections_count": sum(1 for s in secs if s.status == "current"),
                "amended_sections_count": sum(1 for s in secs if s.status == "amended"),
                "historical_sections_count": sum(1 for s in secs if s.status == "historical"),
                "repealed_sections_count": sum(1 for s in secs if s.status == "repealed"),
            })

        overview.update({
            "total_acts": Law.objects.count(),
            "total_laws": Law.objects.count(),
            "total_sections": LegalSection.objects.count(),
            "current_sections": LegalSection.objects.filter(status="current").count(),
            "amended_sections": LegalSection.objects.filter(status="amended").count(),
            "historical_sections": LegalSection.objects.filter(status="historical").count(),
            "repealed_sections": LegalSection.objects.filter(status="repealed").count(),
            "total_section_versions": LegalSectionVersion.objects.count(),
            "published_updates_count": PublishedLegalUpdate.objects.count(),
            "server_version": sync_info.server_version,
            "sync_version": sync_info.server_version,
            "last_sync_date": sync_info.last_sync_date.isoformat() if sync_info.last_sync_date else None,
            "last_synchronized": sync_info.last_sync_date.isoformat() if sync_info.last_sync_date else None,
            "last_source_check": sync_info.last_source_check.isoformat() if sync_info.last_source_check else None,
            "last_source_check_status": getattr(sync_info, 'last_source_check_status', 'verified'),
            "primary_source_name": sync_info.primary_source_name,
            "primary_source_url": sync_info.primary_source_url,
            "acts": acts_list,
        })
        return Response(overview, status=status.HTTP_200_OK)


class AdminLegalSectionsView(APIView):
    """
    Admin-only endpoint returning canonical LegalSection records filtered by
    status (current, amended, historical, repealed), law_id, or search query.
    Never exposes pending LegalUpdateRecord drafts.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        from django.db.models import Q
        valid_statuses = ["current", "amended", "historical", "repealed"]
        qs = LegalSection.objects.filter(status__in=valid_statuses).select_related("law", "law__category")

        status_param = request.query_params.get("status", "").strip().lower()
        if status_param and status_param != "all":
            if status_param in valid_statuses:
                qs = qs.filter(status=status_param)
            else:
                qs = qs.none()

        law_id = request.query_params.get("law_id", "").strip()
        if law_id:
            qs = qs.filter(law_id=law_id)

        search_query = request.query_params.get("search", "").strip()
        if search_query:
            qs = qs.filter(
                Q(section_number__icontains=search_query) |
                Q(title__icontains=search_query) |
                Q(simple_explanation__icontains=search_query) |
                Q(amendment_info__icontains=search_query) |
                Q(previous_version_ref__icontains=search_query) |
                Q(law__name__icontains=search_query) |
                Q(law__short_name__icontains=search_query)
            )

        qs = qs.order_by("law_id", "id").distinct()
        return Response({
            "count": qs.count(),
            "status_filter": status_param or "all",
            "sections": LegalSectionSerializer(qs, many=True).data,
        }, status=status.HTTP_200_OK)


class AdminPublishedUpdatesView(APIView):
    """
    Admin view of all PublishedLegalUpdate records (what users see).
    ADMIN ONLY — used for admin dashboard / audit trail.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        qs = PublishedLegalUpdate.objects.all()
        return Response({
            "count": qs.count(),
            "updates": PublishedLegalUpdateSerializer(qs, many=True).data,
        }, status=status.HTTP_200_OK)


# ─────────────────────────────────────────────────────────
# APPLICATION VERSION & REMOTE FEATURE CONFIGURATION
# ─────────────────────────────────────────────────────────

class AppVersionView(APIView):
    """
    Returns application binary version, minimum supported version, release notes, and store URL.
    Used for genuine APK / Google Play updates (distinct from remote content / legal sync).
    """
    permission_classes = [AllowAny]

    def get(self, request):
        return Response({
            "latestVersion": "1.0.0",
            "minimumSupportedVersion": "1.0.0",
            "updateAvailable": False,
            "forceUpdate": False,
            "releaseNotes": [
                "Emergency Rights Guide",
                "Indian Railway Rules & Fines",
                "Traffic Rules & Driver Rights",
                "Centralized User Analytics & User Directory",
                "Verified Legal Database Synchronization"
            ],
            "storeUrl": "https://play.google.com/store/apps/details?id=com.example.legalguide_app"
        }, status=status.HTTP_200_OK)


class FeatureConfigView(APIView):
    """
    Returns dynamic feature toggles and remote configurations for installed capabilities.
    Allows enabling/disabling Legal Awareness categories without requiring an APK update.
    """
    permission_classes = [AllowAny]

    def get(self, request):
        return Response({
            "version": 1,
            "features": [
                {
                    "featureKey": "emergency_rights",
                    "enabled": True,
                    "type": "LEGAL_AWARENESS",
                    "title": {
                        "en": "Emergency Rights Guide",
                        "te": "అత్యవసర హక్కుల గైడ్",
                        "hi": "आपातकालीन अधिकार गाइड"
                    }
                },
                {
                    "featureKey": "railway_rules",
                    "enabled": True,
                    "type": "LEGAL_AWARENESS",
                    "title": {
                        "en": "Indian Railway Rules & Fines",
                        "te": "భారతీయ రైల్వే నిబంధనలు & జరిమానాలు",
                        "hi": "भारतीय रेलवे नियम और जुर्माना"
                    }
                },
                {
                    "featureKey": "traffic_rules",
                    "enabled": True,
                    "type": "LEGAL_AWARENESS",
                    "title": {
                        "en": "Traffic Rules & Driver Rights",
                        "te": "ట్రాఫిక్ నిబంధనలు & డ్రైవర్ హక్కులు",
                        "hi": "ट्रैफिक नियम और ड्राइवर अधिकार"
                    }
                }
            ]
        }, status=status.HTTP_200_OK)


# ─────────────────────────────────────────────────────────
# ADMIN-ONLY EDUCATIONAL MEDIA & EXAMPLE UPDATE ENDPOINT
# ─────────────────────────────────────────────────────────

class AdminSectionMediaUpdateView(APIView):
    """
    Admin-only endpoint for editing section educational media, examples, and citizen guidance.
    Persists updates directly into the central production database so that:
    1. Admin app patches media
    2. Central DB updates the section row and bumps updated_at
    3. Mobile clients receive the updated illustration / video via incremental delta sync
    4. Normal users receive 403 Forbidden
    """
    permission_classes = [IsLegalAdministrator]

    def patch(self, request, pk):
        try:
            section = LegalSection.objects.get(pk=pk)
        except LegalSection.DoesNotExist:
            # Fallback by provision_key if passed
            section = LegalSection.objects.filter(provision_key=str(pk)).first()
            if not section:
                return Response(
                    {"error": f"Legal section with ID or key '{pk}' not found."},
                    status=status.HTTP_404_NOT_FOUND
                )

        allowed_fields = [
            "visual_image_url",
            "visual_caption",
            "visual_caption_te",
            "visual_caption_hi",
            "visual_alt_text",
            "is_visual_illustrative",
            "video_url",
            "video_title",
            "video_duration",
            "video_thumbnail_url",
            "video_transcript",
            "example_title",
            "example_title_te",
            "example_title_hi",
            "example_situation",
            "example_situation_te",
            "example_situation_hi",
            "example_explanation",
            "example_explanation_te",
            "example_explanation_hi",
            "example_disclaimer",
            "example_steps",
            "what_you_should_do",
            "what_you_should_do_te",
            "what_you_should_do_hi",
            "consequences_type",
        ]

        updated_fields = []
        for field in allowed_fields:
            if field in request.data:
                val = request.data.get(field)
                if field == "is_visual_illustrative":
                    val = bool(val)
                elif field == "example_steps" and isinstance(val, (list, dict)):
                    import json
                    val = json.dumps(val)
                setattr(section, field, val)
                updated_fields.append(field)

        if not updated_fields:
            return Response(
                {"error": "No valid media or example fields provided for update."},
                status=status.HTTP_400_BAD_REQUEST
            )

        # Bump updated_at so delta sync (/api/laws/sync/?since=...) propagates to all user devices
        section.updated_at = timezone.now()
        updated_fields.append("updated_at")
        section.save(update_fields=updated_fields)

        return Response({
            "message": f"Media and educational content for {section.section_number} updated and published to server.",
            "section": LegalSectionSerializer(section).data,
        }, status=status.HTTP_200_OK)


# ─────────────────────────────────────────────────────────
# PUBLIC / USER AWARENESS ENDPOINTS
# ─────────────────────────────────────────────────────────

class PublicAwarenessTopicListView(APIView):
    """
    Returns only published, active Legal Awareness topics for mobile users.
    Pending, rejected, or unapproved records are NEVER returned.
    """
    permission_classes = [AllowAny]

    def get(self, request):
        topics = AwarenessTopic.objects.filter(status="published", enabled=True).order_by("display_order", "id")
        return Response(AwarenessTopicSerializer(topics, many=True).data, status=status.HTTP_200_OK)


class PublicAwarenessTopicDetailView(APIView):
    """
    Returns a single published, active Legal Awareness topic by topic_id.
    """
    permission_classes = [AllowAny]

    def get(self, request, topic_id):
        try:
            topic = AwarenessTopic.objects.get(topic_id=topic_id, status="published", enabled=True)
            return Response(AwarenessTopicSerializer(topic).data, status=status.HTTP_200_OK)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found or not published."}, status=status.HTTP_404_NOT_FOUND)


# ─────────────────────────────────────────────────────────
# ADMIN AWARENESS MANAGEMENT ENDPOINTS
# ─────────────────────────────────────────────────────────

class AdminCreateAwarenessTopicView(APIView):
    """
    Allows an authorized administrator to propose or create a new Legal Awareness topic.
    Sets status='pending_review' so it enters the Admin Review pipeline.
    Does NOT publish or expose to ordinary users until approved and explicitly published.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        data = request.data
        topic_id = (data.get("topic_id") or "").strip().lower()
        title = (data.get("title") or "").strip()
        subtitle = (data.get("subtitle") or "").strip()
        source_url = (data.get("official_source_url") or "").strip()

        if not title:
            return Response({"error": "Title is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not subtitle:
            return Response({"error": "Subtitle is required."}, status=status.HTTP_400_BAD_REQUEST)

        # Generate slug if empty
        if not topic_id:
            import re
            topic_id = re.sub(r'[^a-z0-9]+', '_', title.lower()).strip('_')

        # Source verification
        verification_status = "unverified"
        if source_url.startswith("http"):
            verification_status = "verified"

        admin_user = request.user.username if request.user else "admin"

        existing = AwarenessTopic.objects.filter(topic_id=topic_id).first()
        if existing and existing.status == "published":
            # Preserve existing published version for all citizens.
            # Stage amendment for admin review.
            existing.pending_amendment = {
                "title": title,
                "title_te": data.get("title_te", existing.title_te),
                "title_hi": data.get("title_hi", existing.title_hi),
                "subtitle": subtitle,
                "subtitle_te": data.get("subtitle_te", existing.subtitle_te),
                "subtitle_hi": data.get("subtitle_hi", existing.subtitle_hi),
                "category": data.get("category", existing.category),
                "rights_json": data.get("rights_json", existing.rights_json),
                "laws_json": data.get("laws_json", existing.laws_json),
                "scenarios_json": data.get("scenarios_json", existing.scenarios_json),
                "sources_json": data.get("sources_json", existing.sources_json),
                "official_source_name": data.get("official_source_name", existing.official_source_name),
                "official_source_url": source_url or existing.official_source_url,
            }
            existing.amendment_status = "pending_review"
            existing.amendment_submitted_by = admin_user
            if not isinstance(existing.audit_log, list):
                existing.audit_log = []
            existing.audit_log.append({
                "action": "amendment_submitted",
                "by": admin_user,
                "timestamp": timezone.now().isoformat(),
                "source_name": data.get("official_source_name", existing.official_source_name),
                "source_url": source_url or existing.official_source_url,
                "verification_status": verification_status,
            })
            existing.save()
            return Response({
                "message": f"Amendment proposal for published topic '{existing.title}' submitted. Active version remains published while proposal awaits admin review.",
                "topic": AwarenessTopicSerializer(existing).data,
            }, status=status.HTTP_200_OK)

        initial_audit = [{
            "action": "submitted",
            "by": admin_user,
            "timestamp": timezone.now().isoformat(),
            "source_name": data.get("official_source_name", "Official Government Gazette"),
            "source_url": source_url or "https://www.indiacode.gov.in/",
            "verification_status": verification_status,
        }]

        topic, created = AwarenessTopic.objects.update_or_create(
            topic_id=topic_id,
            defaults={
                "title": title,
                "title_te": data.get("title_te", ""),
                "title_hi": data.get("title_hi", ""),
                "subtitle": subtitle,
                "subtitle_te": data.get("subtitle_te", ""),
                "subtitle_hi": data.get("subtitle_hi", ""),
                "category": data.get("category", "Legal Awareness"),
                "icon_name": data.get("icon_name", "shield"),
                "accent_color": data.get("accent_color", "#0D9488"),
                "gradient_colors": data.get("gradient_colors", []),
                "helpline_number": data.get("helpline_number", ""),
                "helpline_label": data.get("helpline_label", ""),
                "portal_name": data.get("portal_name", ""),
                "portal_url": data.get("portal_url", ""),
                "rights_json": data.get("rights_json", []),
                "laws_json": data.get("laws_json", []),
                "scenarios_json": data.get("scenarios_json", []),
                "sources_json": data.get("sources_json", []),
                "official_source_name": data.get("official_source_name", "Official Government Gazette"),
                "official_source_url": source_url or "https://www.indiacode.gov.in/",
                "status": "pending_review",  # ALWAYS pending review on creation
                "verification_status": verification_status,
                "display_order": data.get("display_order", 10),
                "enabled": data.get("enabled", True),
                "submitted_by": admin_user,
                "audit_log": initial_audit,
            }
        )

        return Response({
            "message": f"Legal Awareness topic '{topic.title}' submitted for review. It is saved in Pending Review.",
            "topic": AwarenessTopicSerializer(topic).data,
        }, status=status.HTTP_201_CREATED if created else status.HTTP_200_OK)


class AdminAwarenessTopicListView(APIView):
    """
    Lists all Legal Awareness topics for administrators with status filtering.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        status_param = request.query_params.get("status")
        qs = AwarenessTopic.objects.all().order_by("display_order", "-updated_at")
        if status_param:
            qs = qs.filter(status=status_param)
        return Response({
            "count": qs.count(),
            "topics": AwarenessTopicSerializer(qs, many=True).data,
        }, status=status.HTTP_200_OK)


class AdminAwarenessTopicDetailView(APIView):
    """
    Allows administrator to preview and edit a topic before approval.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def get(self, request, pk):
        try:
            topic = AwarenessTopic.objects.get(pk=pk)
            return Response(AwarenessTopicSerializer(topic).data, status=status.HTTP_200_OK)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found."}, status=status.HTTP_404_NOT_FOUND)

    def patch(self, request, pk):
        try:
            topic = AwarenessTopic.objects.get(pk=pk)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found."}, status=status.HTTP_404_NOT_FOUND)

        for key, val in request.data.items():
            if hasattr(topic, key) and key not in ["id", "pk", "created_at"]:
                setattr(topic, key, val)
        topic.save()
        return Response(AwarenessTopicSerializer(topic).data, status=status.HTTP_200_OK)


class AdminApproveAwarenessTopicView(APIView):
    """
    Approves a pending Legal Awareness topic or its pending amendment.
    Sets status='approved' (or amendment_status='approved'). Does NOT publish immediately.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        try:
            topic = AwarenessTopic.objects.get(pk=pk)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found."}, status=status.HTTP_404_NOT_FOUND)

        admin_user = request.user.username if request.user else "admin"

        if topic.amendment_status == "pending_review":
            topic.amendment_status = "approved"
            topic.amendment_admin_notes = f"{topic.amendment_admin_notes or ''}\n[Approved by {admin_user}]".strip()
            log = list(topic.audit_log or [])
            log.append({
                "action": "amendment_approved",
                "by": admin_user,
                "timestamp": timezone.now().isoformat(),
                "amendment_details": topic.pending_amendment,
            })
            topic.audit_log = log
            topic.save()
            return Response({
                "message": f"Amendment for topic '{topic.title}' approved. Ready for explicit publication.",
                "topic": AwarenessTopicSerializer(topic).data,
            }, status=status.HTTP_200_OK)

        if topic.status == "rejected":
            return Response({"error": "Rejected topic cannot be approved."}, status=status.HTTP_400_BAD_REQUEST)
        if topic.status == "published":
            return Response({"error": "Topic is already published and has no pending amendment."}, status=status.HTTP_400_BAD_REQUEST)

        topic.status = "approved"
        topic.reviewed_by = admin_user
        topic.admin_notes = f"{topic.admin_notes}\n[Approved by {admin_user}]".strip()
        log = list(topic.audit_log or [])
        log.append({
            "action": "approved",
            "by": admin_user,
            "timestamp": timezone.now().isoformat(),
        })
        topic.audit_log = log
        topic.save()

        return Response({
            "message": f"Topic '{topic.title}' approved. Ready for explicit publication.",
            "topic": AwarenessTopicSerializer(topic).data,
        }, status=status.HTTP_200_OK)


class AdminRejectAwarenessTopicView(APIView):
    """
    Rejects a pending Legal Awareness topic or its pending amendment with mandatory rejection reason.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        try:
            topic = AwarenessTopic.objects.get(pk=pk)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found."}, status=status.HTTP_404_NOT_FOUND)

        reason = request.data.get("reason", "").strip()
        if not reason:
            return Response({"error": "A rejection reason is required."}, status=status.HTTP_400_BAD_REQUEST)

        admin_user = request.user.username if request.user else "admin"

        if topic.amendment_status in ["pending_review", "approved"]:
            topic.amendment_status = "rejected"
            topic.amendment_rejection_reason = reason
            log = list(topic.audit_log or [])
            log.append({
                "action": "amendment_rejected",
                "by": admin_user,
                "timestamp": timezone.now().isoformat(),
                "reason": reason,
            })
            topic.audit_log = log
            topic.save()
            return Response({
                "message": f"Amendment for topic '{topic.title}' rejected. Published version remains active.",
                "topic": AwarenessTopicSerializer(topic).data,
            }, status=status.HTTP_200_OK)

        topic.status = "rejected"
        topic.rejection_reason = reason
        topic.reviewed_by = admin_user
        log = list(topic.audit_log or [])
        log.append({
            "action": "rejected",
            "by": admin_user,
            "timestamp": timezone.now().isoformat(),
            "reason": reason,
        })
        topic.audit_log = log
        topic.save()

        return Response({
            "message": f"Topic '{topic.title}' rejected.",
            "topic": AwarenessTopicSerializer(topic).data,
        }, status=status.HTTP_200_OK)


class AdminPublishAwarenessTopicView(APIView):
    """
    Publishes an approved Legal Awareness topic or an approved amendment.
    Sets status='published', archives prior version to AwarenessTopicVersion if amendment,
    increments version and sync server_version.
    Immediately available in /api/laws/sync/ for all mobile clients.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        try:
            topic = AwarenessTopic.objects.get(pk=pk)
        except AwarenessTopic.DoesNotExist:
            return Response({"error": "Topic not found."}, status=status.HTTP_404_NOT_FOUND)

        admin_user = request.user.username if request.user else "admin"

        if topic.amendment_status == "approved":
            # 1. Archive current published snapshot to AwarenessTopicVersion
            AwarenessTopicVersion.objects.create(
                topic=topic,
                version=topic.version,
                title=topic.title,
                subtitle=topic.subtitle,
                category=topic.category,
                rights_json=topic.rights_json,
                laws_json=topic.laws_json,
                scenarios_json=topic.scenarios_json,
                sources_json=topic.sources_json,
                official_source_name=topic.official_source_name,
                official_source_url=topic.official_source_url,
                status="historical",
                verified_by=admin_user,
            )

            # 2. Apply fields from pending_amendment
            amendment = topic.pending_amendment or {}
            for field in [
                "title", "title_te", "title_hi",
                "subtitle", "subtitle_te", "subtitle_hi",
                "category", "rights_json", "laws_json", "scenarios_json", "sources_json",
                "official_source_name", "official_source_url", "icon_name", "accent_color",
                "gradient_colors", "helpline_number", "helpline_label", "portal_name", "portal_url",
                "display_order", "enabled"
            ]:
                if field in amendment:
                    setattr(topic, field, amendment[field])

            topic.version += 1
            topic.pending_amendment = {}
            topic.amendment_status = "none"
            topic.amendment_submitted_by = ""
            topic.amendment_rejection_reason = ""
            topic.status = "published"
            topic.published_at = timezone.now()
            topic.published_by = admin_user

            log = list(topic.audit_log or [])
            log.append({
                "action": "amendment_published",
                "by": admin_user,
                "timestamp": timezone.now().isoformat(),
                "new_version": topic.version,
            })
            topic.audit_log = log
            topic.save()

            # Bump global database sync server version
            sync_info = DatabaseSyncInfo.get_info()
            sync_info.server_version += 1
            sync_info.last_sync_date = timezone.now()
            sync_info.save()

            return Response({
                "message": f"Amendment for topic '{topic.title}' published successfully as v{topic.version}. Prior version archived.",
                "topic": AwarenessTopicSerializer(topic).data,
            }, status=status.HTTP_200_OK)

        if topic.status != "approved":
            return Response(
                {"error": f"Topic must be approved before publication. Current status: '{topic.status}'."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        topic.status = "published"
        topic.published_at = timezone.now()
        topic.published_by = admin_user
        topic.version = max(topic.version, 1)

        log = list(topic.audit_log or [])
        log.append({
            "action": "published",
            "by": admin_user,
            "timestamp": timezone.now().isoformat(),
            "version": topic.version,
        })
        topic.audit_log = log
        topic.save()

        # Bump global database sync server version so all mobile clients detect new version
        sync_info = DatabaseSyncInfo.get_info()
        sync_info.server_version += 1
        sync_info.last_sync_date = timezone.now()
        sync_info.save()

        return Response({
            "message": f"Topic '{topic.title}' published successfully. Synchronized to mobile clients.",
            "topic": AwarenessTopicSerializer(topic).data,
        }, status=status.HTTP_200_OK)


# ─────────────────────────────────────────────────────────
# ADMIN STATUTORY LAW PROPOSAL ENDPOINT
# ─────────────────────────────────────────────────────────

class AdminCreateUpdateView(APIView):
    """
    Allows administrators to propose or create a new statutory law/section update.
    Stages it as LegalUpdateRecord with status='pending_review'.
    Requires official source URL and valid section parameters.
    Does NOT insert into LegalSection until approved and published.
    ADMIN ONLY.
    """
    permission_classes = [IsLegalAdministrator]

    def post(self, request):
        data = request.data
        act_name = (data.get("act_name") or "").strip()
        section_number = (data.get("section_number") or "").strip()
        proposed_title = (data.get("proposed_title") or "").strip()
        proposed_legal_text = (data.get("proposed_legal_text") or "").strip()
        proposed_simple_explanation = (data.get("proposed_simple_explanation") or "").strip()
        proposed_punishment = (data.get("proposed_punishment") or "").strip()
        source_name = (data.get("source_name") or "India Code / Official Gazette").strip()
        source_url = (data.get("source_url") or "").strip()
        update_type = data.get("update_type", "new_section")

        if not act_name:
            return Response({"error": "Act name is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not section_number:
            return Response({"error": "Section number is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not proposed_title:
            return Response({"error": "Proposed title is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not proposed_legal_text:
            return Response({"error": "Proposed legal text is required."}, status=status.HTTP_400_BAD_REQUEST)
        if not source_url or not source_url.startswith("http"):
            return Response({"error": "A valid official source URL (http/https) is required."}, status=status.HTTP_400_BAD_REQUEST)

        # Look up existing law if present
        law = (
            Law.objects.filter(name__iexact=act_name).first()
            or Law.objects.filter(short_name__iexact=act_name).first()
        )
        existing_section = None
        if law:
            existing_section = LegalSection.objects.filter(law=law, section_number=section_number).first()

        admin_user = request.user.username if request.user else "admin"
        initial_audit = [{
            "action": "submitted",
            "by": admin_user,
            "timestamp": timezone.now().isoformat(),
            "source_name": source_name,
            "source_url": source_url,
            "update_type": update_type,
            "verification_status": "verified",
        }]

        record = LegalUpdateRecord.objects.create(
            act_name=act_name,
            law=law,
            section=existing_section,
            section_number=section_number,
            proposed_title=proposed_title,
            proposed_legal_text=proposed_legal_text,
            proposed_simple_explanation=proposed_simple_explanation,
            proposed_punishment=proposed_punishment,
            source_name=source_name,
            source_url=source_url,
            update_type=update_type,
            status="pending_review",
            verification_status="verified",
            detected_diff="Newly proposed legal provision via Admin App." if not existing_section else "Proposed amendment to active section.",
            audit_log=initial_audit,
        )

        return Response({
            "message": f"Legal update for {act_name} Section {section_number} submitted for review.",
            "record": LegalUpdateRecordSerializer(record).data,
        }, status=status.HTTP_201_CREATED)
