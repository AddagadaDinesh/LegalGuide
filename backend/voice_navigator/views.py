import uuid
from django.db import transaction
from django.shortcuts import get_object_or_404
from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from laws.permissions import IsLegalAdministrator
from .engine import (
    build_mock_summary,
    check_unsupported_or_unsafe_request,
    evaluate_checklist_and_missing,
    extract_slots_from_utterance,
    generate_optional_ai_explanation,
    match_published_service,
    normalize_utterance,
    redact_sensitive_identifiers,
)
from .models import (
    ApprovedCitizenService,
    CitizenServiceCase,
    CitizenServiceTurn,
    ServiceWorkflowAudit,
)
from .serializers import (
    ApprovedCitizenServiceAdminSerializer,
    ApprovedCitizenServicePublicSerializer,
    CitizenServiceCaseSerializer,
    ServiceWorkflowAuditSerializer,
)


def _record_audit(case_obj: CitizenServiceCase, actor: str, event_type: str, detail: str, meta=None):
    ServiceWorkflowAudit.objects.create(
        case=case_obj,
        actor_username=actor or "citizen",
        event_type=event_type,
        detail=detail,
        metadata_json=meta or {},
    )


class PublishedServicesListView(APIView):
    """Public read-only list of organizer-approved PUBLISHED citizen services."""

    permission_classes = [AllowAny]

    def get(self, request):
        qs = ApprovedCitizenService.objects.filter(status="published", enabled=True).order_by("display_order", "id")
        serializer = ApprovedCitizenServicePublicSerializer(qs, many=True)
        return Response({"services": serializer.data, "count": qs.count()}, status=status.HTTP_200_OK)


class PublishedServiceDetailView(APIView):
    """Public read-only detail for a single PUBLISHED citizen service."""

    permission_classes = [AllowAny]

    def get(self, request, service_key):
        svc = get_object_or_404(
            ApprovedCitizenService,
            service_key=service_key,
            status="published",
            enabled=True,
        )
        return Response(ApprovedCitizenServicePublicSerializer(svc).data, status=status.HTTP_200_OK)


class UserCaseListCreateView(APIView):
    """Account-isolated Service-Readiness Case Files for the authenticated user."""

    permission_classes = [IsAuthenticated]

    def get(self, request):
        cases = CitizenServiceCase.objects.filter(user=request.user).select_related("service").prefetch_related("turns", "audit_entries")
        return Response(
            {"cases": CitizenServiceCaseSerializer(cases, many=True).data},
            status=status.HTTP_200_OK,
        )

    def post(self, request):
        service_key = (request.data.get("service_key") or "").strip()
        language_mode = (request.data.get("language_mode") or "en").strip()
        svc = None
        if service_key:
            svc = get_object_or_404(ApprovedCitizenService, service_key=service_key, status="published", enabled=True)

        case_id = f"CVN-{uuid.uuid4().hex[:8].upper()}"
        case_obj = CitizenServiceCase.objects.create(
            case_id=case_id,
            user=request.user,
            service=svc,
            service_key=svc.service_key if svc else "",
            language_mode=language_mode,
            current_step="details_check" if svc else "intent_discovery",
            status="needs_info" if svc else "in_progress",
        )
        if svc:
            eval_res = evaluate_checklist_and_missing(svc, {})
            case_obj.missing_fields_json = eval_res["missing_fields"]
            case_obj.checklist_json = eval_res["checklist"]
            case_obj.readiness_score = eval_res["readiness_score"]
            case_obj.save()

        _record_audit(
            case_obj,
            request.user.username,
            "case_created",
            f"Service-Readiness Case created ({svc.title if svc else 'Open Voice Discovery'})",
            {"language_mode": language_mode},
        )
        return Response(CitizenServiceCaseSerializer(case_obj).data, status=status.HTTP_201_CREATED)


class UserCaseDetailView(APIView):
    """Retrieve, update slots/language, or delete a case belonging strictly to request.user."""

    permission_classes = [IsAuthenticated]

    def get(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        return Response(CitizenServiceCaseSerializer(case_obj).data, status=status.HTTP_200_OK)

    def patch(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        new_lang = request.data.get("language_mode")
        if new_lang and new_lang != case_obj.language_mode:
            old_lang = case_obj.language_mode
            case_obj.language_mode = new_lang
            _record_audit(
                case_obj,
                request.user.username,
                "language_switched",
                f"Switched language from {old_lang} to {new_lang}",
                {"from": old_lang, "to": new_lang},
            )

        incoming_slots = request.data.get("collected_slots")
        if isinstance(incoming_slots, dict):
            # Redact any accidental PII strings passed in slots
            sanitized = {}
            redactions = 0
            for k, v in incoming_slots.items():
                if isinstance(v, str):
                    red_v, c = redact_sensitive_identifiers(v)
                    redactions += c
                    sanitized[str(k)] = red_v
                else:
                    sanitized[str(k)] = v
            merged = dict(case_obj.collected_slots_json or {})
            merged.update(sanitized)
            case_obj.collected_slots_json = merged
            case_obj.redacted_pii_count += redactions
            if case_obj.service:
                eval_res = evaluate_checklist_and_missing(case_obj.service, merged)
                case_obj.missing_fields_json = eval_res["missing_fields"]
                case_obj.checklist_json = eval_res["checklist"]
                case_obj.readiness_score = eval_res["readiness_score"]
                case_obj.current_step = eval_res["next_step"]
                case_obj.status = eval_res["case_status"]
                if not eval_res["missing_fields"]:
                    case_obj.mock_summary_json = build_mock_summary(case_obj, case_obj.service)
            _record_audit(case_obj, request.user.username, "slot_collected", "Updated case preparation details.")

        case_obj.save()
        return Response(CitizenServiceCaseSerializer(case_obj).data, status=status.HTTP_200_OK)

    def delete(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        case_obj.delete()
        return Response({"deleted": True}, status=status.HTTP_200_OK)


class VoiceConverseView(APIView):
    """
    Processes a voice or text turn within the Citizen Voice Service Navigator.
    - Redacts accidental Aadhaar/PAN/account identifiers before storage.
    - Enforces unsupported/official-decision refusals.
    - Matches ONLY organizer-approved PUBLISHED workflows.
    - Retains case context, extracts minimum slots, detects missing info,
      and strictly separates verified facts from AI explanation.
    """

    permission_classes = [IsAuthenticated]

    def post(self, request):
        raw_input = (request.data.get("message") or "").strip()
        if not raw_input:
            return Response({"error": "Message or transcript is required."}, status=status.HTTP_400_BAD_REQUEST)

        case_id = (request.data.get("case_id") or "").strip()
        language_mode = (request.data.get("language_mode") or "en").strip()
        service_key_hint = (request.data.get("service_key") or "").strip()

        redacted_input, pii_hits = redact_sensitive_identifiers(raw_input)
        normalized_text, is_noisy = normalize_utterance(redacted_input)

        if case_id:
            case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
            if language_mode and language_mode != case_obj.language_mode:
                old_lang = case_obj.language_mode
                case_obj.language_mode = language_mode
                _record_audit(case_obj, request.user.username, "language_switched", f"Language switched {old_lang} -> {language_mode}")
        else:
            case_obj = CitizenServiceCase.objects.create(
                case_id=f"CVN-{uuid.uuid4().hex[:8].upper()}",
                user=request.user,
                language_mode=language_mode,
                current_step="intent_discovery",
                status="in_progress",
            )
            _record_audit(case_obj, request.user.username, "case_created", "Case started via voice conversation.")

        if pii_hits > 0:
            case_obj.redacted_pii_count += pii_hits
            _record_audit(case_obj, request.user.username, "pii_redacted", f"Redacted {pii_hits} sensitive identifier(s) automatically.")

        # 1. Safety & unsupported-request refusal
        refusal = check_unsupported_or_unsafe_request(redacted_input, case_obj.language_mode)
        if refusal:
            case_obj.status = "unsupported_refused"
            case_obj.save()
            CitizenServiceTurn.objects.create(
                case=case_obj,
                role="user",
                raw_transcript=redacted_input,
                normalized_text=normalized_text,
                language_code=case_obj.language_mode,
                is_noisy_recovered=is_noisy,
                intent_tag=refusal["refusal_type"],
            )
            CitizenServiceTurn.objects.create(
                case=case_obj,
                role="assistant",
                raw_transcript=refusal["message"],
                normalized_text=refusal["message"],
                language_code=case_obj.language_mode,
                intent_tag=refusal["refusal_type"],
                verified_facts_json={
                    "policy_boundary": "No official eligibility rulings, forged docs, or live government submissions.",
                    "recommended_helpline": "15100",
                },
                ai_explanation=refusal["message"],
            )
            _record_audit(case_obj, request.user.username, "unsupported_refused", refusal["title"], refusal)
            return Response(
                {
                    "case": CitizenServiceCaseSerializer(case_obj).data,
                    "refused": True,
                    "refusal": refusal,
                    "verified_content": {},
                    "ai_explanation": refusal["message"],
                },
                status=status.HTTP_200_OK,
            )

        # 2. Match against PUBLISHED organizer-approved services only
        published = list(ApprovedCitizenService.objects.filter(status="published", enabled=True))
        service = case_obj.service
        if service is None and service_key_hint:
            service = next((s for s in published if s.service_key == service_key_hint), None)
        if service is None:
            service = match_published_service(normalized_text, published)
            if service:
                case_obj.service = service
                case_obj.service_key = service.service_key
                _record_audit(case_obj, request.user.username, "service_matched", f"Matched verified workflow: {service.title}")

        CitizenServiceTurn.objects.create(
            case=case_obj,
            role="user",
            raw_transcript=redacted_input,
            normalized_text=normalized_text,
            language_code=case_obj.language_mode,
            is_noisy_recovered=is_noisy,
            intent_tag=service.service_key if service else "unmatched",
        )

        if service is None:
            prompt_msg = (
                "I could not match a verified citizen service workflow from that input. "
                "Please speak or choose one of our organizer-approved services (Income/Caste/Residence, Ration Card, Pension, Driving Licence/RC, or Birth/Death Certificate), "
                "or tap Human Escalation for direct help."
            )
            case_obj.status = "needs_info"
            case_obj.save()
            CitizenServiceTurn.objects.create(
                case=case_obj,
                role="assistant",
                raw_transcript=prompt_msg,
                language_code=case_obj.language_mode,
                intent_tag="clarification_needed",
                verified_facts_json={"published_services": [s.title for s in published]},
                ai_explanation=prompt_msg,
            )
            _record_audit(case_obj, request.user.username, "noisy_audio_fallback" if is_noisy else "missing_detected", "Requested clarification for service selection.")
            return Response(
                {
                    "case": CitizenServiceCaseSerializer(case_obj).data,
                    "refused": False,
                    "escalate_recommended": True,
                    "verified_content": {"available_services": [s.service_key for s in published]},
                    "ai_explanation": prompt_msg,
                },
                status=status.HTTP_200_OK,
            )

        # 3. Extract minimum necessary slots & compute checklist deterministically
        updated_slots = extract_slots_from_utterance(normalized_text, service.service_key, case_obj.collected_slots_json)
        eval_res = evaluate_checklist_and_missing(service, updated_slots)

        case_obj.collected_slots_json = updated_slots
        case_obj.missing_fields_json = eval_res["missing_fields"]
        case_obj.checklist_json = eval_res["checklist"]
        case_obj.readiness_score = eval_res["readiness_score"]
        case_obj.current_step = eval_res["next_step"]
        case_obj.status = eval_res["case_status"]
        if not eval_res["missing_fields"]:
            case_obj.mock_summary_json = build_mock_summary(case_obj, service)
            _record_audit(case_obj, request.user.username, "summary_generated", "Generated draft mock preparation summary and referral packet.")
        else:
            _record_audit(
                case_obj,
                request.user.username,
                "missing_detected",
                f"Detected {len(eval_res['missing_fields'])} remaining preparation question(s).",
            )
        case_obj.save()

        next_q = eval_res["missing_fields"][0] if eval_res["missing_fields"] else None
        ai_explanation = generate_optional_ai_explanation(service, redacted_input, case_obj.language_mode, next_q)

        verified_facts = {
            "service_key": service.service_key,
            "service_title": service.title,
            "verification_status": service.verification_status,
            "verified_at": service.verified_at.isoformat() if service.verified_at else None,
            "official_sources": service.official_sources_json,
            "safety_disclaimer": service.safety_disclaimer,
            "readiness_score": case_obj.readiness_score,
            "missing_fields_count": len(case_obj.missing_fields_json),
        }

        CitizenServiceTurn.objects.create(
            case=case_obj,
            role="assistant",
            raw_transcript=ai_explanation,
            normalized_text=ai_explanation,
            language_code=case_obj.language_mode,
            intent_tag=service.service_key,
            verified_facts_json=verified_facts,
            ai_explanation=ai_explanation,
        )

        return Response(
            {
                "case": CitizenServiceCaseSerializer(case_obj).data,
                "refused": False,
                "verified_content": verified_facts,
                "ai_explanation": ai_explanation,
                "pii_redacted_count": pii_hits,
            },
            status=status.HTTP_200_OK,
        )


class CaseSummaryView(APIView):
    """Generates or returns the draft mock application summary & referral for the owner's case."""

    permission_classes = [IsAuthenticated]

    def post(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        if not case_obj.service:
            return Response({"error": "Select a citizen service before generating a summary."}, status=status.HTTP_400_BAD_REQUEST)
        summary = build_mock_summary(case_obj, case_obj.service)
        case_obj.mock_summary_json = summary
        case_obj.current_step = "mock_summary"
        if not case_obj.missing_fields_json:
            case_obj.status = "ready_for_review"
        case_obj.save()
        _record_audit(case_obj, request.user.username, "summary_generated", f"Generated mock referral {summary['referral_code']}")
        return Response({"summary": summary, "case": CitizenServiceCaseSerializer(case_obj).data}, status=status.HTTP_200_OK)


class CaseEscalateView(APIView):
    """Escalates a citizen case to human support / official helpline."""

    permission_classes = [IsAuthenticated]

    def post(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        reason = (request.data.get("reason") or "Citizen requested human support escalation").strip()
        redacted_reason, _ = redact_sensitive_identifiers(reason)
        case_obj.escalated_to_human = True
        case_obj.escalation_reason = redacted_reason
        case_obj.status = "escalated"
        case_obj.save()
        _record_audit(case_obj, request.user.username, "human_escalated", redacted_reason)
        contacts = case_obj.service.escalation_contacts_json if case_obj.service else [
            {"label": "NALSA Free Legal Aid Helpline", "number": "15100", "portal_url": "https://nalsa.gov.in/", "reason": "Free citizen legal assistance"}
        ]
        return Response(
            {
                "escalated": True,
                "escalation_contacts": contacts,
                "case": CitizenServiceCaseSerializer(case_obj).data,
            },
            status=status.HTTP_200_OK,
        )


class CaseAuditTrailView(APIView):
    """Returns workflow audit trail strictly scoped to request.user."""

    permission_classes = [IsAuthenticated]

    def get(self, request, case_id):
        case_obj = get_object_or_404(CitizenServiceCase, case_id=case_id, user=request.user)
        entries = case_obj.audit_entries.all()
        return Response(
            {"case_id": case_obj.case_id, "audit_entries": ServiceWorkflowAuditSerializer(entries, many=True).data},
            status=status.HTTP_200_OK,
        )


# ─────────────────────────────────────────────────────────────────────────────
# Admin Workflow Management (Pending -> Approved -> Published / Rejected)
# ─────────────────────────────────────────────────────────────────────────────
class AdminServiceListCreateView(APIView):
    permission_classes = [IsLegalAdministrator]

    def get(self, request):
        qs = ApprovedCitizenService.objects.all().order_by("display_order", "id")
        return Response({"services": ApprovedCitizenServiceAdminSerializer(qs, many=True).data}, status=status.HTTP_200_OK)

    def post(self, request):
        data = dict(request.data)
        data["status"] = "pending_review"
        data["submitted_by"] = request.user.username
        serializer = ApprovedCitizenServiceAdminSerializer(data=data)
        serializer.is_valid(raise_exception=True)
        svc = serializer.save(
            status="pending_review",
            submitted_by=request.user.username,
            audit_log=[{
                "action": "submitted_pending",
                "by": request.user.username,
                "timestamp": timezone.now().isoformat(),
            }],
        )
        return Response(ApprovedCitizenServiceAdminSerializer(svc).data, status=status.HTTP_201_CREATED)


class AdminApproveServiceView(APIView):
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        svc = get_object_or_404(ApprovedCitizenService, pk=pk)
        if svc.status == "rejected":
            return Response({"error": "Rejected service cannot be approved directly."}, status=status.HTTP_400_BAD_REQUEST)
        svc.status = "approved"
        svc.verification_status = "verified"
        svc.verified_at = svc.verified_at or timezone.localdate()
        svc.reviewed_by = request.user.username
        log = list(svc.audit_log or [])
        log.append({"action": "approved", "by": request.user.username, "timestamp": timezone.now().isoformat()})
        svc.audit_log = log
        svc.save()
        return Response(ApprovedCitizenServiceAdminSerializer(svc).data, status=status.HTTP_200_OK)


class AdminPublishServiceView(APIView):
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        with transaction.atomic():
            svc = get_object_or_404(ApprovedCitizenService, pk=pk)
            if svc.status != "approved":
                return Response(
                    {"error": "Service must be approved after official-source verification before publishing."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
            svc.status = "published"
            svc.published_by = request.user.username
            svc.published_at = timezone.now()
            log = list(svc.audit_log or [])
            log.append({"action": "published", "by": request.user.username, "timestamp": timezone.now().isoformat()})
            svc.audit_log = log
            svc.save()
        return Response(ApprovedCitizenServiceAdminSerializer(svc).data, status=status.HTTP_200_OK)


class AdminRejectServiceView(APIView):
    permission_classes = [IsLegalAdministrator]

    def post(self, request, pk):
        svc = get_object_or_404(ApprovedCitizenService, pk=pk)
        reason = (request.data.get("reason") or "Failed organizer verification").strip()
        svc.status = "rejected"
        svc.verification_status = "failed"
        svc.reviewed_by = request.user.username
        svc.rejection_reason = reason
        log = list(svc.audit_log or [])
        log.append({"action": "rejected", "by": request.user.username, "reason": reason, "timestamp": timezone.now().isoformat()})
        svc.audit_log = log
        svc.save()
        return Response(ApprovedCitizenServiceAdminSerializer(svc).data, status=status.HTTP_200_OK)
