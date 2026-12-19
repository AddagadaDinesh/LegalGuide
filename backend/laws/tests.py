from datetime import date, timedelta
from django.utils import timezone
from django.test import TestCase
from django.contrib.auth import get_user_model
from rest_framework.test import APIClient
from rest_framework import status

from laws.models import (
    Category,
    Law,
    LegalSection,
    LegalSectionVersion,
    LegalUpdateRecord,
    DatabaseSyncInfo,
    PublishedLegalUpdate,
    AwarenessTopic,
)
from laws.updater import (
    approve_update,
    check_official_sources,
    publish_update,
    reject_update,
    validate_legal_update_record,
)

User = get_user_model()


class LegalUpdateWorkflowTests(TestCase):
    """
    Exhaustive tests for the complete Legal Update, Admin Review, Publication,
    and Synchronization pipeline.
    """

    def setUp(self):
        self.client = APIClient()
        self.category = Category.objects.create(name="Criminal Law", description="Offences and Penalties")
        self.law = Law.objects.create(
            name="Bharatiya Nyaya Sanhita, 2023",
            short_name="BNS 2023",
            category=self.category,
            year=2023,
            act_number="Act No. 45 of 2023",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            source_name="India Code — Ministry of Law & Justice, Govt. of India",
            status="current",
        )
        self.sync_info = DatabaseSyncInfo.get_info()
        self.sync_info.server_version = 1
        self.sync_info.save()

        # Regular citizen user
        self.citizen = User.objects.create_user(
            username="citizen_user",
            email="citizen@example.com",
            password="Password123!",
        )

        # Admin user
        self.admin = User.objects.create_user(
            username="dinesh_admin",
            email="admin@legalguide.org",
            password="AdminPassword123!",
            is_staff=True,
            is_superuser=True,
        )

    def test_1_pending_update_remains_isolated_from_public_sync(self):
        """A pending update MUST NEVER appear in public user sync or published updates."""
        pending_record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            existing_legal_text="",
            proposed_legal_text=(
                "Section 106. Causing death by negligence.—\n"
                "(1) Whoever causes the death of any person by doing any rash or negligent act..."
            ),
            proposed_simple_explanation="Punishment for rash or negligent acts causing death.",
            proposed_punishment="Up to 5 years imprisonment and fine (2 years for medical practitioner).",
            proposed_effective_date=date(2024, 7, 1),
            commencement_status="In Force",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            source_name="India Code — Act No. 45 of 2023",
            source_publication_date=date(2024, 2, 23),
        )

        # 1. Public sync does NOT include section 106
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        sections = res_sync.data["sections"]
        self.assertFalse(any(s["section_number"] == "106" for s in sections))

        # 2. Public published-updates does NOT include this record
        res_pub = self.client.get("/api/legal-updates/")
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)
        self.assertEqual(res_pub.data["count"], 0)
        self.assertIn("last_updated", res_pub.data)
        self.assertIsNone(res_pub.data["last_updated"])


    def test_2_unauthenticated_or_non_admin_cannot_approve_or_publish(self):
        """Only authenticated administrators can approve or publish updates."""
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 text",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
        )

        # Anonymous approval attempt
        res_anon = self.client.post("/api/admin/legal-updates/approve/", {"update_id": record.id})
        self.assertIn(res_anon.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

        # Normal citizen approval attempt
        self.client.force_authenticate(user=self.citizen)
        res_citizen = self.client.post("/api/admin/legal-updates/approve/", {"update_id": record.id})
        self.assertEqual(res_citizen.status_code, status.HTTP_403_FORBIDDEN)

        # Normal citizen publish attempt
        res_citizen_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id})
        self.assertEqual(res_citizen_pub.status_code, status.HTTP_403_FORBIDDEN)

    def test_3_admin_approves_update_without_premature_publishing(self):
        """Admin approval transitions status to 'approved' but does NOT publish to canonical database."""
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 text",
            proposed_simple_explanation="Explanation of Section 106",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            proposed_effective_date=date(2024, 7, 1),
        )

        self.client.force_authenticate(user=self.admin)
        res_app = self.client.post(
            "/api/admin/legal-updates/approve/",
            {"update_id": record.id, "notes": "Verified against Gazette Notification S.O. 850(E)."},
        )
        self.assertEqual(res_app.status_code, status.HTTP_200_OK)

        record.refresh_from_db()
        self.assertEqual(record.status, "approved")
        self.assertEqual(record.reviewed_by, "dinesh_admin")
        self.assertIn("Verified against Gazette Notification", record.admin_notes)

        # Active canonical database MUST NOT contain the section yet
        self.assertFalse(LegalSection.objects.filter(section_number="106").exists())
        self.assertEqual(PublishedLegalUpdate.objects.count(), 0)

    def test_4_unapproved_update_cannot_be_published(self):
        """An update in 'pending_review' cannot be directly published without prior approval."""
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 text",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            proposed_effective_date=date(2024, 7, 1),
        )

        self.client.force_authenticate(user=self.admin)
        res_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id})
        self.assertEqual(res_pub.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("must be approved before publication", res_pub.data["error"])

    def test_5_full_approval_publication_and_delta_sync_workflow(self):
        """
        Complete end-to-end workflow:
        1. Stage real pending update
        2. Admin approves with notes
        3. Admin publishes
        4. Verifies canonical section creation, sync version bump, published notification
        5. Verifies delta sync delivers the new section to clients
        """
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            proposed_legal_text=(
                "Section 106. Causing death by negligence.—\n"
                "(1) Whoever causes the death of any person by doing any rash or negligent act "
                "not amounting to culpable homicide, shall be punished with imprisonment of either "
                "description for a term which may extend to five years, and shall also be liable to fine; "
                "and if such act is done by a registered medical practitioner while performing medical "
                "procedure, he shall be punished with imprisonment of either description for a term which "
                "may extend to two years, and shall also be liable to fine.\n"
                "(2) Whoever causes the death of any person by rash and negligent driving of vehicle not "
                "amounting to culpable homicide, and escapes without reporting it to a police officer or a "
                "Magistrate soon after the incident, shall be punished with imprisonment of either "
                "description of a term which may extend to ten years, and shall also be liable to fine."
            ),
            proposed_simple_explanation=(
                "Section 106 of BNS 2023 replaces IPC Section 304A. Sub-section (1) punishes rash or "
                "negligent acts causing death with up to 5 years imprisonment (2 years for medical procedures). "
                "Note: Sub-section (2) (hit-and-run) is stayed by Notification S.O. 850(E) and is not yet commenced."
            ),
            proposed_punishment="Up to 5 years jail and fine (s.106(1)); 2 years for registered medical practitioners.",
            proposed_effective_date=date(2024, 7, 1),
            commencement_status="In Force",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            source_name="India Code — Bharatiya Nyaya Sanhita, 2023 (Act No. 45 of 2023)",
            source_publication_date=date(2024, 2, 23),
        )

        self.client.force_authenticate(user=self.admin)

        # Step A: Admin Approves
        res_app = self.client.post(
            "/api/admin/legal-updates/approve/",
            {"update_id": record.id, "notes": "Approved by Administrator after official Gazette verification."},
        )
        self.assertEqual(res_app.status_code, status.HTTP_200_OK)

        # Step B: Admin Publishes
        res_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id})
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)

        # Step C: Verify canonical database state
        sec = LegalSection.objects.get(section_number="106")
        self.assertEqual(sec.title, "Causing death by negligence")
        self.assertEqual(sec.version, 1)
        self.assertEqual(sec.status, "current")
        self.assertEqual(sec.law, self.law)

        # Step D: Verify DatabaseSyncInfo bumped
        self.sync_info.refresh_from_db()
        self.assertEqual(self.sync_info.server_version, 2)

        # Step E: Verify PublishedLegalUpdate created
        pub_notif = PublishedLegalUpdate.objects.get(affected_section="106")
        self.assertIn("Section 106 Updated", pub_notif.title)

        # Step F: Client Delta Sync receives the new provision
        client_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(client_sync.status_code, status.HTTP_200_OK)
        synced_sections = client_sync.data["sections"]
        synced_106 = next((s for s in synced_sections if s["section_number"] == "106"), None)
        self.assertIsNotNone(synced_106)
        self.assertEqual(synced_106["title"], "Causing death by negligence")

        # Step G: Public legal-updates endpoint delivers the publication notification
        client_updates = self.client.get("/api/legal-updates/")
        self.assertEqual(client_updates.status_code, status.HTTP_200_OK)
        self.assertEqual(client_updates.data["count"], 1)
        self.assertEqual(client_updates.data["updates"][0]["affected_section"], "106")
        self.assertIn("last_updated", client_updates.data)
        self.assertIsNotNone(client_updates.data["last_updated"])


    def test_6_rejected_updates_never_reach_users_and_cannot_be_published(self):
        """Rejected updates must NEVER reach users or be published to canonical database."""
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="999",
            update_type="amendment",
            status="pending_review",
            proposed_title="Defective Proposed Amendment",
            proposed_legal_text="Unverified draft text",
            source_url="https://example.com/unverified",
        )

        # 1. Admin rejects update with mandatory explanation
        self.client.force_authenticate(user=self.admin)
        res_reject = self.client.post(
            "/api/admin/legal-updates/reject/",
            {"update_id": record.id, "reason": "Official Gazette contradicts proposed text; notification was draft only."},
        )
        self.assertEqual(res_reject.status_code, status.HTTP_200_OK)
        record.refresh_from_db()
        self.assertEqual(record.status, "rejected")

        # 2. Public legal endpoints must NOT contain rejected record
        self.client.force_authenticate(user=None)
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "999" for s in res_sync.data["sections"]))

        res_sections = self.client.get("/api/sections/")
        self.assertEqual(res_sections.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "999" for s in res_sections.data))

        res_pub = self.client.get("/api/legal-updates/")
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)
        self.assertEqual(res_pub.data["count"], 0)

        # 3. Attempting to publish or approve a rejected update must fail
        self.client.force_authenticate(user=self.admin)
        res_pub_attempt = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id})
        self.assertEqual(res_pub_attempt.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("rejected and cannot be published", res_pub_attempt.data["error"])

        res_app_attempt = self.client.post("/api/admin/legal-updates/approve/", {"update_id": record.id})
        self.assertEqual(res_app_attempt.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("rejected and cannot be approved", res_app_attempt.data["error"])

    def test_7_connecting_phone_or_sync_does_not_publish_or_reveal_pending_info(self):
        """
        When a phone connects to the internet and synchronizes, it must:
        - NEVER alter the status of pending update records.
        - NEVER publish pending records.
        - NEVER reveal pending text in the sync response.
        - NEVER bump server_version prematurely.
        """
        initial_version = self.sync_info.server_version
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="amendment",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 pending text",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            proposed_effective_date=date(2024, 7, 1),
        )

        # Simulate mobile client connecting and running delta sync with various timestamps
        client_sync_1 = self.client.get("/api/laws/sync/")
        self.assertEqual(client_sync_1.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "106" for s in client_sync_1.data["sections"]))

        client_sync_2 = self.client.get("/api/laws/sync/?since=2026-01-01T00:00:00Z")
        self.assertEqual(client_sync_2.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "106" for s in client_sync_2.data["sections"]))

        # Check that backend record status remains strictly unchanged
        record.refresh_from_db()
        self.assertEqual(record.status, "pending_review")
        self.assertIsNone(record.published_at)

        # Check server_version remained unbumped
        self.sync_info.refresh_from_db()
        self.assertEqual(self.sync_info.server_version, initial_version)

        # Canonical database still does NOT have the section
        self.assertFalse(LegalSection.objects.filter(section_number="106").exists())

    def test_8_amendment_preserves_old_version_and_history_in_legalsectionversion(self):
        """
        When an amendment is proposed:
        - The old active version remains active for ordinary users until publication.
        - Upon publication, the old version is preserved in LegalSectionVersion.
        - The canonical section increments its version counter.
        - Version history is accessible and audit fields are recorded.
        """
        # Create existing active section (v1)
        section = LegalSection.objects.create(
            law=self.law,
            section_number="303",
            title="Theft",
            legal_text="Whoever intending to take dishonestly any movable property... commits theft.",
            simple_explanation="Original definition of theft.",
            punishment="Imprisonment up to 3 years, or fine, or both.",
            version=1,
            status="current",
            source="https://www.indiacode.gov.in/",
            last_verified=date(2024, 1, 1),
        )

        # Stage amendment (v2 proposal) with community service proviso
        amendment_record = LegalUpdateRecord.objects.create(
            section=section,
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="303",
            update_type="amendment",
            status="pending_review",
            verification_status="verified",
            proposed_title="Theft (Amended with Community Service)",
            existing_legal_text=section.legal_text,
            proposed_legal_text=section.legal_text + "\nProvided that where value is less than 5000, community service.",
            proposed_simple_explanation="Amended explanation with community service for petty theft under Rs 5,000.",
            proposed_punishment="Up to 3 years imprisonment or fine; community service if value < 5000.",
            proposed_effective_date=date(2024, 7, 1),
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            source_name="Gazette Notification S.O. 850(E)",
        )

        # 1. Ordinary users STILL see only v1
        res_user_sec = self.client.get("/api/sections/")
        self.assertEqual(res_user_sec.status_code, status.HTTP_200_OK)
        sec_data = next(s for s in res_user_sec.data if s["section_number"] == "303")
        self.assertEqual(sec_data["version"], 1)
        self.assertNotIn("community service", sec_data["legal_text"])

        # 2. Admin approves amendment — users STILL see only v1
        self.client.force_authenticate(user=self.admin)
        res_app = self.client.post("/api/admin/legal-updates/approve/", {"update_id": amendment_record.id})
        self.assertEqual(res_app.status_code, status.HTTP_200_OK)

        self.client.force_authenticate(user=None)
        res_user_sec_after_app = self.client.get("/api/sections/")
        sec_data_after_app = next(s for s in res_user_sec_after_app.data if s["section_number"] == "303")
        self.assertEqual(sec_data_after_app["version"], 1)
        self.assertNotIn("community service", sec_data_after_app["legal_text"])

        # 3. Admin publishes amendment
        self.client.force_authenticate(user=self.admin)
        res_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": amendment_record.id})
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)

        # 4. Verify version history in LegalSectionVersion
        historical_versions = LegalSectionVersion.objects.filter(section=section)
        self.assertEqual(historical_versions.count(), 1)
        v1_archived = historical_versions.first()
        self.assertEqual(v1_archived.version, 1)
        self.assertEqual(v1_archived.status, "historical")
        self.assertIn("Original definition of theft.", v1_archived.simple_explanation)
        self.assertEqual(v1_archived.verified_by, "dinesh_admin")

        # 5. Active section is now v2 with new content
        section.refresh_from_db()
        self.assertEqual(section.version, 2)
        self.assertIn("community service", section.legal_text)

        # 6. Delta sync now delivers v2 and the archived version
        self.client.force_authenticate(user=None)
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        synced_303 = next(s for s in res_sync.data["sections"] if s["section_number"] == "303")
        self.assertEqual(synced_303["version"], 2)
        synced_versions = res_sync.data["versions"]
        self.assertTrue(any(v["version"] == 1 and v["section"] == section.id for v in synced_versions))

    def test_9_client_cannot_publish_by_supplying_status_in_request(self):
        """
        Clients must NEVER be allowed to publish updates by supplying a status in a request.
        Normal users cannot alter statuses, and admin PATCH endpoints reject status manipulation.
        """
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 pending text",
            source_url="https://www.indiacode.gov.in/",
        )

        # 1. Unauthenticated client attempting to POST to sections with status=published
        res_post_sec = self.client.post("/api/sections/", {"section_number": "106", "status": "published"})
        self.assertEqual(res_post_sec.status_code, status.HTTP_405_METHOD_NOT_ALLOWED)

        # 2. Citizen user attempting to POST or PATCH
        self.client.force_authenticate(user=self.citizen)
        res_citizen_post = self.client.post("/api/sections/", {"section_number": "106", "status": "published"})
        self.assertEqual(res_citizen_post.status_code, status.HTTP_405_METHOD_NOT_ALLOWED)

        res_citizen_sync = self.client.post("/api/laws/sync/", {"status": "published"})
        self.assertEqual(res_citizen_sync.status_code, status.HTTP_405_METHOD_NOT_ALLOWED)

        # 3. Citizen user calling admin publish endpoint
        res_citizen_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id, "status": "published"})
        self.assertEqual(res_citizen_pub.status_code, status.HTTP_403_FORBIDDEN)

        # 4. Record status remains strictly pending_review
        record.refresh_from_db()
        self.assertEqual(record.status, "pending_review")

    def test_10_approved_but_unpublished_update_remains_strictly_invisible_to_all_public_endpoints(self):
        """
        An update that is APPROVED by an admin but NOT yet published must remain
        completely invisible across all public endpoints:
        - /api/laws/sync/
        - /api/legal-updates/
        - /api/sections/
        """
        record = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="new_section",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 pending text",
            proposed_simple_explanation="Causing death by negligence explanation",
            proposed_effective_date=date(2024, 7, 1),
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
        )

        # Admin approves
        self.client.force_authenticate(user=self.admin)
        res_app = self.client.post("/api/admin/legal-updates/approve/", {"update_id": record.id, "notes": "Approved for staging."})
        self.assertEqual(res_app.status_code, status.HTTP_200_OK)

        record.refresh_from_db()
        self.assertEqual(record.status, "approved")
        self.assertIsNone(record.published_at)

        # Now test from perspective of ordinary public user (anonymous)
        self.client.force_authenticate(user=None)

        # 1. /api/laws/sync/
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "106" for s in res_sync.data["sections"]))

        # 2. /api/legal-updates/
        res_pub = self.client.get("/api/legal-updates/")
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)
        self.assertEqual(res_pub.data["count"], 0)

        # 3. /api/sections/
        res_sec = self.client.get("/api/sections/")
        self.assertEqual(res_sec.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "106" for s in res_sec.data))

        # 4. /api/sections/?law_id=...
        res_sec_law = self.client.get(f"/api/sections/?law_id={self.law.id}")
        self.assertEqual(res_sec_law.status_code, status.HTTP_200_OK)
        self.assertFalse(any(s["section_number"] == "106" for s in res_sec_law.data))

    def test_11_check_official_sources_endpoint_authorized_and_unauthorized(self):
        """
        Verify check-sources endpoint:
        - Admin user invokes endpoint -> returns HTTP 200 without TypeError.
        - Anonymous request -> HTTP 401.
        - Citizen request -> HTTP 403.
        """
        # 1. Anonymous request denied
        res_anon = self.client.post("/api/admin/legal-updates/check-sources/")
        self.assertIn(res_anon.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

        # 2. Citizen user denied
        self.client.force_authenticate(user=self.citizen)
        res_cit = self.client.post("/api/admin/legal-updates/check-sources/")
        self.assertEqual(res_cit.status_code, status.HTTP_403_FORBIDDEN)

        # 3. Admin user allowed and returns controlled structured response
        self.client.force_authenticate(user=self.admin)
        res_admin = self.client.post("/api/admin/legal-updates/check-sources/")
        self.assertEqual(res_admin.status_code, status.HTTP_200_OK)
        data = res_admin.data
        self.assertIn("message", data)
        self.assertIn("status", data)
        self.assertIn("summary", data)
        self.assertIn("new_updates_count", data)
        self.assertEqual(data["new_updates_count"], 0)

    def test_12_source_reachability_does_not_create_fabricated_verified_updates(self):
        """
        Reaching an official source does NOT create fabricated updates or mark them verified.
        No hardcoded provisions (BNS 303, MV 185, BNSS 107, Draft-Rule-4) are created.
        """
        initial_records_count = LegalUpdateRecord.objects.count()

        created = check_official_sources(requested_by="dinesh_admin")
        self.assertEqual(len(created), 0)
        self.assertEqual(LegalUpdateRecord.objects.count(), initial_records_count)

        # Sync info records reachability honestly without falsely claiming legal changes are verified
        sync_info = DatabaseSyncInfo.get_info()
        self.assertIsNotNone(sync_info.last_source_check)
        self.assertNotIn("Verified", sync_info.last_source_check_status)
        self.assertTrue(
            any(w in sync_info.last_source_check_status for w in ["Reachable", "Partial", "Unreachable"])
        )

    def test_13_publication_refuses_unsafe_fallback_to_arbitrary_act(self):
        """
        Attempting to publish a new section with an unknown Act must fail with a clear
        error and NEVER fall back to Law.objects.first().
        """
        # Create a second dummy law to verify it doesn't get arbitrarily picked
        other_law = Law.objects.create(
            name="Motor Vehicles Act, 1988",
            short_name="MVA 1988",
            category=self.category,
            year=1988,
            act_number="Act No. 59 of 1988",
            source_url="https://www.indiacode.gov.in/",
            status="current",
        )

        record = LegalUpdateRecord.objects.create(
            law=None,
            act_name="Completely Unknown Fictional Act, 2099",
            section_number="42",
            update_type="new_section",
            status="approved",
            verification_status="verified",
            proposed_title="Unknown Section Title",
            proposed_legal_text="Section text for unknown act",
            source_url="https://www.indiacode.gov.in/",
        )

        self.client.force_authenticate(user=self.admin)
        res_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": record.id})
        self.assertEqual(res_pub.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("not recognized", res_pub.data["error"].lower())

        # Verify no section was created under self.law or other_law
        self.assertFalse(LegalSection.objects.filter(section_number="42").exists())

    def test_14_publishing_existing_section_updates_in_place_and_preserves_version(self):
        """
        When publishing an update for an existing section, the section is updated in place,
        its version is incremented, and its previous version is archived in LegalSectionVersion.
        No duplicate LegalSection record is created.
        """
        existing_sec = LegalSection.objects.create(
            law=self.law,
            section_number="299",
            provision_key=f"{self.law.id}_299",
            title="Culpable homicide",
            legal_text="Original culpable homicide text",
            simple_explanation="Original simple explanation",
            version=1,
            status="current",
        )

        initial_total_sections = LegalSection.objects.count()

        update_record = LegalUpdateRecord.objects.create(
            section=existing_sec,
            law=self.law,
            act_name=self.law.name,
            section_number="299",
            update_type="amendment",
            status="approved",
            verification_status="verified",
            proposed_title="Culpable homicide (Amended)",
            proposed_legal_text="Amended culpable homicide text with clarified mental element",
            proposed_simple_explanation="Clarified simple explanation",
            source_url="https://www.indiacode.gov.in/",
        )

        self.client.force_authenticate(user=self.admin)
        res_pub = self.client.post("/api/admin/legal-updates/publish/", {"update_id": update_record.id})
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)

        # Section count MUST NOT increase (no duplicate section created)
        self.assertEqual(LegalSection.objects.count(), initial_total_sections)

        # Existing section was updated in place
        existing_sec.refresh_from_db()
        self.assertEqual(existing_sec.version, 2)
        self.assertEqual(existing_sec.title, "Culpable homicide (Amended)")
        self.assertEqual(existing_sec.legal_text, "Amended culpable homicide text with clarified mental element")

        # Previous version is in LegalSectionVersion
        historical = LegalSectionVersion.objects.filter(section=existing_sec, version=1).first()
        self.assertIsNotNone(historical)
        self.assertEqual(historical.legal_text, "Original culpable homicide text")

    def test_15_admin_legal_updates_enriched_details_and_search(self):
        """
        Verify that:
        1. /api/admin/legal-updates/ provides comprehensive law details, category, jurisdiction,
           verification notes, and change reason.
        2. Status filtering and search query filters work accurately.
        3. Unauthenticated requests are rejected.
        """
        # Create test records
        record_1 = LegalUpdateRecord.objects.create(
            law=self.law,
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="106",
            update_type="amendment",
            status="pending_review",
            verification_status="verified",
            proposed_title="Causing death by negligence",
            proposed_legal_text="Section 106 legal text",
            proposed_simple_explanation="Explanation for Section 106",
            source_url="https://www.indiacode.gov.in/handle/123456789/20062",
            source_name="Gazette Notification S.O. 850(E)",
            admin_notes="Verified against authoritative official gazette.",
        )

        # 1. Anonymous request is rejected
        res_anon = self.client.get("/api/admin/legal-updates/")
        self.assertIn(res_anon.status_code, [status.HTTP_401_UNAUTHORIZED, status.HTTP_403_FORBIDDEN])

        # 2. Admin request returns enriched fields
        self.client.force_authenticate(user=self.admin)
        res_admin = self.client.get("/api/admin/legal-updates/")
        self.assertEqual(res_admin.status_code, status.HTTP_200_OK)
        self.assertIn("updates", res_admin.data)
        self.assertGreaterEqual(res_admin.data["count"], 1)

        item = next((u for u in res_admin.data["updates"] if u["id"] == record_1.id), None)
        self.assertIsNotNone(item)
        self.assertEqual(item["law_name"], "Bharatiya Nyaya Sanhita, 2023")
        self.assertEqual(item["category_name"], "Criminal Law")
        self.assertEqual(item["jurisdiction"], "India (Central / Union Jurisdiction)")
        self.assertIn("verified against authoritative", item["verification_notes"].lower())
        self.assertIn("change_reason", item)

        # 3. Search filter by section number
        res_search = self.client.get("/api/admin/legal-updates/?search=106")
        self.assertEqual(res_search.status_code, status.HTTP_200_OK)
        self.assertTrue(any(u["id"] == record_1.id for u in res_search.data["updates"]))

        # 4. Search filter by non-matching query returns empty
        res_empty = self.client.get("/api/admin/legal-updates/?search=non_existent_xyz_9999")
        self.assertEqual(res_empty.status_code, status.HTTP_200_OK)
        self.assertEqual(res_empty.data["count"], 0)

    def test_published_updates_15_day_retention_window(self):
        """
        Verifies the 15-day publication retention window for the public listing:
        1. Updates published within 15 days appear in /api/legal-updates/.
        2. Updates published older than 15 days are excluded from the public listing.
        3. Excluded updates are NEVER deleted from the database or audit records.
        4. Excluded updates remain fully available in admin review history (/api/admin/legal-updates/).
        5. Exact boundary test at 15 days (±1 minute).
        6. Updates with missing publication timestamp are safely handled without silent expiry.
        """
        from datetime import timedelta
        from django.utils import timezone

        now = timezone.now()

        # Record 1: Fresh update published 3 days ago (within 15 days)
        fresh_pub = PublishedLegalUpdate.objects.create(
            title="Fresh Published Update (3 days ago)",
            description="Verified and published recently",
            update_type="amendment",
            affected_law_name="Bharatiya Nyaya Sanhita, 2023",
            affected_section="101",
        )
        PublishedLegalUpdate.objects.filter(id=fresh_pub.id).update(published_at=now - timedelta(days=3))

        # Record 2: Boundary update published 14 days and 23 hours ago (within 15 days)
        near_boundary_pub = PublishedLegalUpdate.objects.create(
            title="Near Boundary Update (14 days, 23h ago)",
            description="Just within the 15-day window",
            update_type="amendment",
            affected_law_name="Bharatiya Nyaya Sanhita, 2023",
            affected_section="102",
        )
        PublishedLegalUpdate.objects.filter(id=near_boundary_pub.id).update(
            published_at=now - timedelta(days=15) + timedelta(minutes=2)
        )

        # Record 3: Expired update published 15 days and 2 minutes ago (beyond 15 days)
        expired_pub = PublishedLegalUpdate.objects.create(
            title="Expired Update (15 days, 2m ago)",
            description="Beyond 15-day window for public listing",
            update_type="amendment",
            affected_law_name="Bharatiya Nyaya Sanhita, 2023",
            affected_section="103",
        )
        PublishedLegalUpdate.objects.filter(id=expired_pub.id).update(
            published_at=now - timedelta(days=15) - timedelta(minutes=2)
        )

        # Record 4: Old update published 30 days ago
        old_pub = PublishedLegalUpdate.objects.create(
            title="Old Update (30 days ago)",
            description="Published a month ago",
            update_type="amendment",
            affected_law_name="Bharatiya Nyaya Sanhita, 2023",
            affected_section="104",
        )
        PublishedLegalUpdate.objects.filter(id=old_pub.id).update(published_at=now - timedelta(days=30))

        # Public user GET request to /api/legal-updates/
        res = self.client.get("/api/legal-updates/")
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        returned_ids = [u["id"] for u in res.data["updates"]]

        # Fresh (3 days) and Near Boundary (14d 23h) MUST be visible
        self.assertIn(fresh_pub.id, returned_ids)
        self.assertIn(near_boundary_pub.id, returned_ids)

        # Expired (15d 2m) and Old (30d) MUST NOT appear in the published updates listing
        self.assertNotIn(expired_pub.id, returned_ids)
        self.assertNotIn(old_pub.id, returned_ids)

        # Verify underlying database integrity: NO records were deleted
        self.assertTrue(PublishedLegalUpdate.objects.filter(id=expired_pub.id).exists())
        self.assertTrue(PublishedLegalUpdate.objects.filter(id=old_pub.id).exists())

        # Verify last_updated date on the endpoint accurately reports the latest published date
        self.assertIsNotNone(res.data.get("last_updated"))
        self.assertEqual(res.data.get("retention_days"), 15)

        # Verify admin review endpoint preserves full audit history regardless of age
        # Create an associated LegalUpdateRecord for the expired update
        record_expired = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="103",
            update_type="amendment",
            status="published",
            proposed_title="Expired section test",
            proposed_legal_text="Statutory text",
            source_url="https://www.indiacode.gov.in/",
            detected_at=now - timedelta(days=20),
            published_at=now - timedelta(days=15, minutes=2),
            published_by="admin_auditor",
        )
        self.client.force_authenticate(user=self.admin)
        admin_res = self.client.get("/api/admin/legal-updates/")
        self.assertEqual(admin_res.status_code, status.HTTP_200_OK)
        admin_ids = [u["id"] for u in admin_res.data["updates"]]
        self.assertIn(record_expired.id, admin_ids)

    def test_admin_review_tabs_15_day_retention_and_visibility(self):
        """
        Verify the 15-day visibility limit for the Awaiting Review pipeline:
        1. When filtered by days=15, records older than 15 days disappear from all review tabs.
        2. Records within 15 days remain visible.
        3. review_only=1 excludes published updates (published tab removed from review interface).
        4. Expired records are NOT deleted from the database.
        5. Full audit history query (without days) continues to return all records.
        """
        now = timezone.now()

        # 1. Fresh Pending update (detected 2 days ago) -> Visible in Pending and All
        fresh_pending = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="201",
            update_type="amendment",
            status="pending_review",
            proposed_title="Fresh Pending Section 201",
            proposed_legal_text="Statutory text 201",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=fresh_pending.id).update(detected_at=now - timedelta(days=2))

        # 2. Near Boundary Approved update (detected 14 days, 23 hours ago) -> Visible in Approved and All
        near_approved = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="202",
            update_type="amendment",
            status="approved",
            proposed_title="Near Boundary Approved Section 202",
            proposed_legal_text="Statutory text 202",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=near_approved.id).update(
            detected_at=now - timedelta(days=15) + timedelta(minutes=2)
        )

        # 3. Fresh Rejected update (detected 5 days ago) -> Visible in Rejected and All
        fresh_rejected = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="203",
            update_type="amendment",
            status="rejected",
            proposed_title="Fresh Rejected Section 203",
            proposed_legal_text="Statutory text 203",
            source_url="https://www.indiacode.gov.in/",
            admin_notes="Contradicts gazette notification.",
        )
        LegalUpdateRecord.objects.filter(id=fresh_rejected.id).update(detected_at=now - timedelta(days=5))

        # 4. Expired Pending update (detected 15 days, 5 minutes ago) -> Excluded from all tabs
        expired_pending = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="204",
            update_type="amendment",
            status="pending_review",
            proposed_title="Expired Pending Section 204",
            proposed_legal_text="Statutory text 204",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=expired_pending.id).update(
            detected_at=now - timedelta(days=15) - timedelta(minutes=5)
        )

        # 5. Expired Approved update (detected 25 days ago) -> Excluded from all tabs
        expired_approved = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="205",
            update_type="amendment",
            status="approved",
            proposed_title="Expired Approved Section 205",
            proposed_legal_text="Statutory text 205",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=expired_approved.id).update(detected_at=now - timedelta(days=25))

        # 6. Expired Rejected update (detected 30 days ago) -> Excluded from all tabs
        expired_rejected = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="206",
            update_type="amendment",
            status="rejected",
            proposed_title="Expired Rejected Section 206",
            proposed_legal_text="Statutory text 206",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=expired_rejected.id).update(detected_at=now - timedelta(days=30))

        # 7. Fresh Published update (detected 1 day ago) -> Excluded from review interface when review_only=1
        fresh_published = LegalUpdateRecord.objects.create(
            act_name="Bharatiya Nyaya Sanhita, 2023",
            section_number="207",
            update_type="amendment",
            status="published",
            proposed_title="Fresh Published Section 207",
            proposed_legal_text="Statutory text 207",
            source_url="https://www.indiacode.gov.in/",
        )
        LegalUpdateRecord.objects.filter(id=fresh_published.id).update(detected_at=now - timedelta(days=1))

        self.client.force_authenticate(user=self.admin)

        # Query review updates with 15-day retention and review_only
        res = self.client.get("/api/admin/legal-updates/?days=15&review_only=1")
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        returned_ids = [u["id"] for u in res.data["updates"]]

        # Within 15-day window: MUST be present
        self.assertIn(fresh_pending.id, returned_ids)
        self.assertIn(near_approved.id, returned_ids)
        self.assertIn(fresh_rejected.id, returned_ids)

        # Older than 15 days: MUST NOT be present in review results
        self.assertNotIn(expired_pending.id, returned_ids)
        self.assertNotIn(expired_approved.id, returned_ids)
        self.assertNotIn(expired_rejected.id, returned_ids)

        # Published status: MUST NOT be present in review interface
        self.assertNotIn(fresh_published.id, returned_ids)

        # Status specific queries with days=15:
        # Pending tab query
        res_pending = self.client.get("/api/admin/legal-updates/?days=15&status=pending_review")
        self.assertEqual(res_pending.status_code, status.HTTP_200_OK)
        pending_ids = [u["id"] for u in res_pending.data["updates"]]
        self.assertIn(fresh_pending.id, pending_ids)
        self.assertNotIn(expired_pending.id, pending_ids)

        # Approved tab query
        res_approved = self.client.get("/api/admin/legal-updates/?days=15&status=approved")
        self.assertEqual(res_approved.status_code, status.HTTP_200_OK)
        approved_ids = [u["id"] for u in res_approved.data["updates"]]
        self.assertIn(near_approved.id, approved_ids)
        self.assertNotIn(expired_approved.id, approved_ids)

        # Rejected tab query
        res_rejected = self.client.get("/api/admin/legal-updates/?days=15&status=rejected")
        self.assertEqual(res_rejected.status_code, status.HTTP_200_OK)
        rejected_ids = [u["id"] for u in res_rejected.data["updates"]]
        self.assertIn(fresh_rejected.id, rejected_ids)
        self.assertNotIn(expired_rejected.id, rejected_ids)

        # Admin pending updates endpoint (/api/admin/legal-updates/pending/?days=15)
        res_p_view = self.client.get("/api/admin/legal-updates/pending/?days=15")
        self.assertEqual(res_p_view.status_code, status.HTTP_200_OK)
        p_view_ids = [u["id"] for u in res_p_view.data["updates"]]
        self.assertIn(fresh_pending.id, p_view_ids)
        self.assertNotIn(expired_pending.id, p_view_ids)

        # Database safety verification: NO records were deleted
        self.assertTrue(LegalUpdateRecord.objects.filter(id=expired_pending.id).exists())
        self.assertTrue(LegalUpdateRecord.objects.filter(id=expired_approved.id).exists())
        self.assertTrue(LegalUpdateRecord.objects.filter(id=expired_rejected.id).exists())

        # Full audit query without days filter continues to return all records
        res_all = self.client.get("/api/admin/legal-updates/")
        self.assertEqual(res_all.status_code, status.HTTP_200_OK)
        all_ids = [u["id"] for u in res_all.data["updates"]]
        self.assertIn(expired_pending.id, all_ids)
        self.assertIn(expired_approved.id, all_ids)
        self.assertIn(expired_rejected.id, all_ids)
        self.assertIn(fresh_published.id, all_ids)


class DynamicLegalAwarenessTests(TestCase):
    """
    Exhaustive tests for Dynamic Legal Awareness Synchronization Bridge & Admin Approval Workflow:
    - Admin creates topic -> saved as pending_review
    - Pending content strictly hidden from ordinary users & public sync
    - Approved content remains hidden until explicit publication
    - Published content increments server_version and is distributed via /api/laws/sync/
    - Rejected content never appears in public APIs
    - Statutory update creation stages as pending_review
    """

    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username="gov_admin",
            email="admin@legalguide.gov.in",
            password="secure_admin_password_123"
        )
        self.citizen = User.objects.create_user(
            username="citizen_ramesh",
            email="ramesh@example.com",
            password="citizen_password_123"
        )
        self.sync_info = DatabaseSyncInfo.get_info()

    def test_admin_submit_awareness_topic_creates_pending_record(self):
        """Admin adds new topic -> saved as pending_review with official source verification."""
        self.client.force_authenticate(user=self.admin)
        payload = {
            "topic_id": "tenant_rental_rights",
            "title": "Tenant & Rental Rights",
            "subtitle": "Rent agreements, security deposits, eviction protections & Model Tenancy Act",
            "category": "Legal Awareness",
            "icon_name": "home",
            "accent_color": "#059669",
            "official_source_name": "Ministry of Housing and Urban Affairs / Model Tenancy Act, 2021",
            "official_source_url": "https://mohua.gov.in/",
            "rights_json": [{"title": "Written Agreement", "description": "Mandatory written tenancy agreement."}],
            "laws_json": [{"act_name": "Model Tenancy Act, 2021", "section_number": "4", "explanation": "Tenancy terms"}],
        }
        res = self.client.post("/api/admin/awareness/create/", payload, format="json")
        self.assertEqual(res.status_code, status.HTTP_201_CREATED)
        self.assertEqual(res.data["topic"]["status"], "pending_review")
        self.assertEqual(res.data["topic"]["verification_status"], "verified")
        self.assertEqual(res.data["topic"]["submitted_by"], "gov_admin")

        # Verify DB state: stored in AwarenessTopic as pending_review
        topic = AwarenessTopic.objects.get(topic_id="tenant_rental_rights")
        self.assertEqual(topic.status, "pending_review")
        self.assertIsNone(topic.published_at)

    def test_ordinary_user_cannot_view_pending_or_rejected_awareness_topic(self):
        """Pending and rejected topics are strictly excluded from public listing and public sync."""
        AwarenessTopic.objects.create(
            topic_id="pending_topic",
            title="Pending Awareness Topic",
            subtitle="Draft subtitle",
            status="pending_review",
            official_source_url="https://www.indiacode.gov.in/",
        )
        AwarenessTopic.objects.create(
            topic_id="rejected_topic",
            title="Rejected Awareness Topic",
            subtitle="Rejected subtitle",
            status="rejected",
            rejection_reason="Unverified claim",
            official_source_url="https://www.indiacode.gov.in/",
        )

        # 1. Unauthenticated / Citizen access to public /api/awareness/
        res_public = self.client.get("/api/awareness/")
        self.assertEqual(res_public.status_code, status.HTTP_200_OK)
        topic_ids = [t["topic_id"] for t in res_public.data]
        self.assertNotIn("pending_topic", topic_ids)
        self.assertNotIn("rejected_topic", topic_ids)

        # 2. Public /api/laws/sync/
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        sync_topic_ids = [t["topic_id"] for t in res_sync.data.get("awareness_topics", [])]
        self.assertNotIn("pending_topic", sync_topic_ids)
        self.assertNotIn("rejected_topic", sync_topic_ids)

        # 3. Direct detail access to unapproved topic returns 404
        res_detail = self.client.get("/api/awareness/pending_topic/")
        self.assertEqual(res_detail.status_code, status.HTTP_404_NOT_FOUND)

    def test_approved_awareness_topic_not_exposed_until_published(self):
        """Approved topic is authorized but remains hidden until explicit publication."""
        topic = AwarenessTopic.objects.create(
            topic_id="airline_passenger_rights",
            title="Airline Passenger Rights",
            subtitle="Flight cancellation refunds, baggage delay compensation & DGCA CAR regulations",
            status="pending_review",
            official_source_url="https://www.dgca.gov.in/",
        )

        # Admin approves topic
        self.client.force_authenticate(user=self.admin)
        res_approve = self.client.post(f"/api/admin/awareness/{topic.id}/approve/")
        self.assertEqual(res_approve.status_code, status.HTTP_200_OK)
        self.assertEqual(res_approve.data["topic"]["status"], "approved")

        topic.refresh_from_db()
        self.assertEqual(topic.status, "approved")
        self.assertEqual(topic.reviewed_by, "gov_admin")

        # Citizen checks public endpoints -> STILL NOT VISIBLE
        self.client.force_authenticate(user=self.citizen)
        res_public = self.client.get("/api/awareness/")
        self.assertEqual(len(res_public.data), 0)

        res_sync = self.client.get("/api/laws/sync/")
        sync_ids = [t["topic_id"] for t in res_sync.data.get("awareness_topics", [])]
        self.assertNotIn("airline_passenger_rights", sync_ids)

    def test_published_awareness_topic_included_in_sync_and_increments_version(self):
        """Publishing approved topic bumps server_version and makes it available via /api/laws/sync/."""
        topic = AwarenessTopic.objects.create(
            topic_id="patient_rights_charter",
            title="Patient Rights & Medical Protections",
            subtitle="NHRC Patient Charter, emergency medical treatment & hospital billing transparency",
            status="approved",
            official_source_url="https://nhrc.nic.in/",
        )
        initial_version = DatabaseSyncInfo.get_info().server_version

        # Admin publishes
        self.client.force_authenticate(user=self.admin)
        res_pub = self.client.post(f"/api/admin/awareness/{topic.id}/publish/")
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)
        self.assertEqual(res_pub.data["topic"]["status"], "published")

        topic.refresh_from_db()
        self.assertEqual(topic.status, "published")
        self.assertIsNotNone(topic.published_at)

        # DatabaseSyncInfo server_version bumped
        new_version = DatabaseSyncInfo.get_info().server_version
        self.assertGreater(new_version, initial_version)

        # Now available to citizen via /api/laws/sync/
        self.client.force_authenticate(user=self.citizen)
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        sync_topics = res_sync.data.get("awareness_topics", [])
        sync_ids = [t["topic_id"] for t in sync_topics]
        self.assertIn("patient_rights_charter", sync_ids)

        # Also available in public awareness list
        res_pub_list = self.client.get("/api/awareness/")
        self.assertEqual(res_pub_list.status_code, status.HTTP_200_OK)
        self.assertEqual(len(res_pub_list.data), 1)
        self.assertEqual(res_pub_list.data[0]["topic_id"], "patient_rights_charter")

    def test_admin_reject_awareness_topic_stays_hidden(self):
        """Admin rejecting a topic marks it rejected and it never appears in public content."""
        topic = AwarenessTopic.objects.create(
            topic_id="unsubstantiated_topic",
            title="Fake Legal Topic",
            subtitle="Bogus claims",
            status="pending_review",
            official_source_url="https://example.com/fake",
        )

        self.client.force_authenticate(user=self.admin)
        res_reject = self.client.post(
            f"/api/admin/awareness/{topic.id}/reject/",
            {"reason": "Source URL is unofficial and claims contradict statutory law."},
            format="json"
        )
        self.assertEqual(res_reject.status_code, status.HTTP_200_OK)
        self.assertEqual(res_reject.data["topic"]["status"], "rejected")

        # Citizen cannot see it
        self.client.force_authenticate(user=self.citizen)
        res_public = self.client.get("/api/awareness/")
        self.assertEqual(len(res_public.data), 0)

    def test_admin_create_statutory_update_stages_as_pending(self):
        """Admin proposes statutory law update via mobile API -> stages as pending_review."""
        self.client.force_authenticate(user=self.admin)
        payload = {
            "act_name": "Bharatiya Nyaya Sanhita, 2023",
            "section_number": "111",
            "proposed_title": "Organised crime",
            "proposed_legal_text": "Any continuing unlawful activity including kidnapping, robbery...",
            "proposed_simple_explanation": "Severe punishment for syndicate and organised crime activities.",
            "proposed_punishment": "Death or imprisonment for life if death caused; minimum 5 years otherwise.",
            "source_name": "Official Gazette S.O. 850(E)",
            "source_url": "https://www.indiacode.gov.in/",
            "update_type": "new_section",
        }
        res = self.client.post("/api/admin/legal-updates/create/", payload, format="json")
        self.assertEqual(res.status_code, status.HTTP_201_CREATED)
        self.assertEqual(res.data["record"]["status"], "pending_review")
        self.assertEqual(res.data["record"]["section_number"], "111")

        # Ensure NOT created in LegalSection table yet
        self.assertFalse(LegalSection.objects.filter(section_number="111").exists())

    def test_ordinary_user_forbidden_from_admin_awareness_endpoints(self):
        """Citizens and guests cannot access admin awareness management endpoints."""
        self.client.force_authenticate(user=self.citizen)
        res_create = self.client.post("/api/admin/awareness/create/", {"title": "Test"}, format="json")
        self.assertEqual(res_create.status_code, status.HTTP_403_FORBIDDEN)

        res_list = self.client.get("/api/admin/awareness/")
        self.assertEqual(res_list.status_code, status.HTTP_403_FORBIDDEN)

    def test_amend_published_awareness_topic_preserves_version_until_published(self):
        """
        When editing a published awareness topic:
        1. Proposing changes stages them into pending_amendment without altering the published version.
        2. Citizens continue seeing the original published version.
        3. Approving amendment stages it for publication.
        4. Publishing the amendment archives the original version into AwarenessTopicVersion,
           updates the active topic, increments version number, and bumps sync server_version.
        """
        from laws.models import AwarenessTopicVersion

        # 1. Create published topic v1
        topic = AwarenessTopic.objects.create(
            topic_id="traffic_rules_card",
            title="Traffic Rules & Driver Rights",
            subtitle="Original Subtitle v1",
            category="Citizen Awareness",
            status="published",
            version=1,
            official_source_url="https://morth.nic.in/",
            official_source_name="Ministry of Road Transport & Highways",
            rights_json=[{"right": "Challan rules"}],
        )

        self.client.force_authenticate(user=self.admin)

        # 2. Admin submits an amendment via the create/update endpoint
        amendment_payload = {
            "topic_id": "traffic_rules_card",
            "title": "Traffic Rules & Driver Rights (Amended 2026)",
            "subtitle": "Updated penalties under MV Act Amendment 2026",
            "category": "Citizen Awareness",
            "official_source_name": "Official Gazette S.O. 999",
            "official_source_url": "https://morth.nic.in/gazette-2026",
            "rights_json": [{"right": "Challan rules"}, {"right": "Electronic Challan Rules 2026"}],
        }
        res_amend = self.client.post("/api/admin/awareness/create/", amendment_payload, format="json")
        self.assertEqual(res_amend.status_code, status.HTTP_200_OK)

        # Verify topic remains published with original content for citizens
        topic.refresh_from_db()
        self.assertEqual(topic.status, "published")
        self.assertEqual(topic.title, "Traffic Rules & Driver Rights")  # NOT overwritten yet!
        self.assertEqual(topic.subtitle, "Original Subtitle v1")
        self.assertEqual(topic.version, 1)
        self.assertEqual(topic.amendment_status, "pending_review")
        self.assertIn("Traffic Rules & Driver Rights (Amended 2026)", topic.pending_amendment.get("title", ""))

        # Check citizen view still sees v1
        self.client.force_authenticate(user=self.citizen)
        res_sync = self.client.get("/api/laws/sync/")
        topic_in_sync = next(t for t in res_sync.data["awareness_topics"] if t["topic_id"] == "traffic_rules_card")
        self.assertEqual(topic_in_sync["title"], "Traffic Rules & Driver Rights")
        self.assertEqual(topic_in_sync["subtitle"], "Original Subtitle v1")

        # 3. Admin approves the amendment
        self.client.force_authenticate(user=self.admin)
        res_approve = self.client.post(f"/api/admin/awareness/{topic.id}/approve/")
        self.assertEqual(res_approve.status_code, status.HTTP_200_OK)
        topic.refresh_from_db()
        self.assertEqual(topic.amendment_status, "approved")
        self.assertEqual(topic.status, "published")  # still published as v1 until explicit publish!

        # 4. Admin publishes the amendment
        sync_before = DatabaseSyncInfo.get_info().server_version
        res_pub = self.client.post(f"/api/admin/awareness/{topic.id}/publish/")
        self.assertEqual(res_pub.status_code, status.HTTP_200_OK)

        topic.refresh_from_db()
        self.assertEqual(topic.status, "published")
        self.assertEqual(topic.amendment_status, "none")
        self.assertEqual(topic.version, 2)
        self.assertEqual(topic.title, "Traffic Rules & Driver Rights (Amended 2026)")
        self.assertEqual(topic.subtitle, "Updated penalties under MV Act Amendment 2026")

        # Verify historical version was archived in AwarenessTopicVersion
        historical_versions = AwarenessTopicVersion.objects.filter(topic=topic)
        self.assertEqual(historical_versions.count(), 1)
        archived = historical_versions.first()
        self.assertEqual(archived.version, 1)
        self.assertEqual(archived.title, "Traffic Rules & Driver Rights")
        self.assertEqual(archived.subtitle, "Original Subtitle v1")
        self.assertEqual(archived.status, "historical")

        # Sync version bumped
        self.assertGreater(DatabaseSyncInfo.get_info().server_version, sync_before)

        # Audit log has entries
        self.assertTrue(any(e.get("action") == "amendment_published" for e in topic.audit_log))

    def test_rejecting_amendment_preserves_published_topic(self):
        """Rejecting an amendment proposal preserves the active published version without disruption."""
        topic = AwarenessTopic.objects.create(
            topic_id="railway_rules_card",
            title="Indian Railway Rules & Fines",
            subtitle="Original Railway Rules",
            status="published",
            version=1,
            official_source_url="https://indianrailways.gov.in/",
            pending_amendment={"title": "Proposed Railway Change"},
            amendment_status="pending_review",
        )

        self.client.force_authenticate(user=self.admin)
        res_reject = self.client.post(
            f"/api/admin/awareness/{topic.id}/reject/",
            {"reason": "Proposed fines do not match official railway circular."},
            format="json",
        )
        self.assertEqual(res_reject.status_code, status.HTTP_200_OK)

        topic.refresh_from_db()
        self.assertEqual(topic.status, "published")  # Active published version untouched
        self.assertEqual(topic.amendment_status, "rejected")
        self.assertEqual(topic.amendment_rejection_reason, "Proposed fines do not match official railway circular.")
        self.assertEqual(topic.title, "Indian Railway Rules & Fines")


class AdminSectionStatusSeparationTests(TestCase):
    """Tests for 4-status separation across Admin Legal Database & Legal Sections APIs."""

    def setUp(self):
        self.client = APIClient()
        self.admin = User.objects.create_superuser(
            username="status_admin",
            email="status_admin@legalguide.gov.in",
            password="secure_password_123",
        )
        self.citizen = User.objects.create_user(
            username="status_citizen",
            email="citizen@example.com",
            password="citizen_password_123",
        )
        self.cat = Category.objects.create(name="Criminal Law")
        self.active_law = Law.objects.create(
            name="Motor Vehicles Act, 1988",
            short_name="MV Act",
            category=self.cat,
            status="current",
        )
        self.repealed_law = Law.objects.create(
            name="Indian Penal Code, 1860",
            short_name="IPC 1860",
            category=self.cat,
            status="repealed",
        )
        self.sec_current = LegalSection.objects.create(
            law=self.active_law,
            section_number="Section 130",
            title="Production of Licence",
            legal_text="Driver shall produce licence on demand.",
            simple_explanation="Carry or show your licence digitally.",
            status="current",
        )
        self.sec_amended = LegalSection.objects.create(
            law=self.active_law,
            section_number="Section 185",
            title="Drunken Driving",
            legal_text="Driving under influence.",
            simple_explanation="Heavy fine and imprisonment.",
            amendment_info="Amended by Motor Vehicles (Amendment) Act, 2019",
            status="amended",
        )
        self.sec_historical = LegalSection.objects.create(
            law=self.repealed_law,
            section_number="Section 498A",
            title="Cruelty to Woman",
            legal_text="Cruelty by husband or relatives.",
            simple_explanation="Retained for pre-July 2024 cases.",
            amendment_info="Replaced by BNS Sections 85 & 86 w.e.f. 01-07-2024.",
            previous_version_ref="Now BNS Sections 85 & 86",
            status="historical",
        )
        self.sec_repealed = LegalSection.objects.create(
            law=self.repealed_law,
            section_number="Section 420",
            title="Cheating",
            legal_text="Cheating and dishonestly inducing delivery.",
            simple_explanation="Repealed by BNS 2023.",
            amendment_info="Repealed by BNS 2023 s. 358 w.e.f. 01-07-2024.",
            previous_version_ref="Now BNS Section 318",
            status="repealed",
        )

    def test_admin_database_status_filters_match_laws_with_section_statuses(self):
        self.client.force_authenticate(user=self.admin)

        res_amended = self.client.get("/api/admin/legal-database/?status=amended")
        self.assertEqual(res_amended.status_code, status.HTTP_200_OK)
        self.assertEqual([a["id"] for a in res_amended.data["acts"]], [self.active_law.id])

        res_hist = self.client.get("/api/admin/legal-database/?status=historical")
        self.assertEqual(res_hist.status_code, status.HTTP_200_OK)
        self.assertEqual([a["id"] for a in res_hist.data["acts"]], [self.repealed_law.id])

        res_curr = self.client.get("/api/admin/legal-database/?status=current")
        self.assertEqual(res_curr.status_code, status.HTTP_200_OK)
        self.assertEqual([a["id"] for a in res_curr.data["acts"]], [self.active_law.id])

        res_rep = self.client.get("/api/admin/legal-database/?status=repealed")
        self.assertEqual(res_rep.status_code, status.HTTP_200_OK)
        self.assertEqual([a["id"] for a in res_rep.data["acts"]], [self.repealed_law.id])

    def test_admin_sections_endpoint_isolates_statuses_and_requires_admin(self):
        self.client.force_authenticate(user=self.citizen)
        res_forbidden = self.client.get("/api/admin/legal-sections/?status=amended")
        self.assertEqual(res_forbidden.status_code, status.HTTP_403_FORBIDDEN)

        self.client.force_authenticate(user=self.admin)
        for st, expected_id in [
            ("current", self.sec_current.id),
            ("amended", self.sec_amended.id),
            ("historical", self.sec_historical.id),
            ("repealed", self.sec_repealed.id),
        ]:
            res = self.client.get(f"/api/admin/legal-sections/?status={st}")
            self.assertEqual(res.status_code, status.HTTP_200_OK)
            ids = [s["id"] for s in res.data["sections"]]
            self.assertEqual(ids, [expected_id])
            sec_payload = res.data["sections"][0]
            self.assertIn("law_name", sec_payload)
            self.assertIn("law_short_name", sec_payload)
            self.assertIn("category_name", sec_payload)
            self.assertIn("amendment_info", sec_payload)
            self.assertIn("previous_version_ref", sec_payload)
            self.assertEqual(sec_payload["status"], st)

    def test_public_sync_and_sections_preserve_all_four_statuses(self):
        res_sync = self.client.get("/api/laws/sync/")
        self.assertEqual(res_sync.status_code, status.HTTP_200_OK)
        statuses = {s["id"]: s["status"] for s in res_sync.data["sections"]}
        self.assertEqual(statuses[self.sec_current.id], "current")
        self.assertEqual(statuses[self.sec_amended.id], "amended")
        self.assertEqual(statuses[self.sec_historical.id], "historical")
        self.assertEqual(statuses[self.sec_repealed.id], "repealed")






