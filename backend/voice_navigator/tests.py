from django.contrib.auth import get_user_model
from django.core.management import call_command
from django.test import TestCase
from rest_framework import status
from rest_framework.test import APIClient

from .engine import normalize_utterance, redact_sensitive_identifiers
from .models import (
    ApprovedCitizenService,
    CitizenServiceCase,
    CitizenServiceTurn,
    ServiceWorkflowAudit,
)

User = get_user_model()


class VoiceNavigatorTests(TestCase):
    def setUp(self):
        call_command("seed_voice_services")
        self.user_a = User.objects.create_user(
            username="citizen_a",
            email="citizena@example.com",
            password="StrongPassword123!",
        )
        self.user_b = User.objects.create_user(
            username="citizen_b",
            email="citizenb@example.com",
            password="StrongPassword123!",
        )
        self.admin = User.objects.create_user(
            username="legal_admin_vn",
            email="adminvn@example.com",
            password="StrongPassword123!",
            is_staff=True,
        )
        self.client_a = APIClient()
        self.client_a.force_authenticate(user=self.user_a)
        self.client_b = APIClient()
        self.client_b.force_authenticate(user=self.user_b)
        self.client_admin = APIClient()
        self.client_admin.force_authenticate(user=self.admin)
        self.client_anon = APIClient()

    def test_1_published_only_visibility_isolation(self):
        # Create pending, approved-unpublished, and rejected workflows
        ApprovedCitizenService.objects.create(
            service_key="draft_pending_svc",
            title="Draft Pending Housing Benefit",
            subtitle="Should stay hidden",
            status="pending_review",
        )
        ApprovedCitizenService.objects.create(
            service_key="draft_approved_unpublished_svc",
            title="Approved But Unpublished Benefit",
            subtitle="Should stay hidden until publish",
            status="approved",
        )
        ApprovedCitizenService.objects.create(
            service_key="draft_rejected_svc",
            title="Rejected Unverified Scheme",
            subtitle="Never shown",
            status="rejected",
        )

        res = self.client_anon.get("/api/voice-navigator/services/")
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        keys = {s["service_key"] for s in res.data["services"]}
        self.assertIn("ts_income_caste_residence", keys)
        self.assertIn("ts_ration_card", keys)
        self.assertIn("ts_welfare_pension", keys)
        self.assertIn("ts_dl_rc_parivahan", keys)
        self.assertIn("ts_birth_death_certificate", keys)
        self.assertNotIn("draft_pending_svc", keys)
        self.assertNotIn("draft_approved_unpublished_svc", keys)
        self.assertNotIn("draft_rejected_svc", keys)

        # Direct detail lookup also hides non-published services
        res_detail = self.client_anon.get("/api/voice-navigator/services/draft_approved_unpublished_svc/")
        self.assertEqual(res_detail.status_code, status.HTTP_404_NOT_FOUND)

    def test_2_admin_governance_workflow_and_rbac(self):
        payload = {
            "service_key": "ts_disability_pension_test",
            "title": "Disability Pension Guidance",
            "subtitle": "SADEREM assessment checklist",
            "category": "Social Welfare",
        }
        # Citizen & anonymous forbidden
        self.assertEqual(self.client_a.post("/api/voice-navigator/admin/services/", payload, format="json").status_code, 403)
        self.assertEqual(self.client_anon.post("/api/voice-navigator/admin/services/", payload, format="json").status_code, 401)

        # Admin submits -> always staged pending_review
        create_res = self.client_admin.post("/api/voice-navigator/admin/services/", payload, format="json")
        self.assertEqual(create_res.status_code, 201)
        pk = create_res.data["id"]
        self.assertEqual(create_res.data["status"], "pending_review")

        # Cannot publish directly without approval
        pub_early = self.client_admin.post(f"/api/voice-navigator/admin/services/{pk}/publish/")
        self.assertEqual(pub_early.status_code, 400)

        # Approve -> stays hidden from public
        app_res = self.client_admin.post(f"/api/voice-navigator/admin/services/{pk}/approve/")
        self.assertEqual(app_res.status_code, 200)
        self.assertEqual(self.client_anon.get(f"/api/voice-navigator/services/ts_disability_pension_test/").status_code, 404)

        # Explicit publish -> visible
        pub_res = self.client_admin.post(f"/api/voice-navigator/admin/services/{pk}/publish/")
        self.assertEqual(pub_res.status_code, 200)
        self.assertEqual(self.client_anon.get(f"/api/voice-navigator/services/ts_disability_pension_test/").status_code, 200)

    def test_3_code_mixed_telugu_english_and_noisy_audio_normalization(self):
        norm, noisy = normalize_utterance("um uh... income income certificate kavali meeseva kosam~~")
        self.assertTrue(noisy)
        self.assertIn("income", norm)
        self.assertIn("meeseva", norm)

        res = self.client_a.post(
            "/api/voice-navigator/converse/",
            {
                "message": "um... aadhaya income certificate kavali Hyderabad lo, ID address proof ready ga undi",
                "language_mode": "te_en",
            },
            format="json",
        )
        self.assertEqual(res.status_code, status.HTTP_200_OK)
        self.assertFalse(res.data["refused"])
        case = res.data["case"]
        self.assertEqual(case["service_key"], "ts_income_caste_residence")
        self.assertEqual(case["language_mode"], "te_en")
        self.assertEqual(case["collected_slots_json"].get("certificate_subtype"), "income")
        self.assertGreater(case["readiness_score"], 50)
        self.assertTrue(res.data["verified_content"]["official_sources"])

    def test_4_context_retention_missing_info_and_mock_summary(self):
        # Turn 1: Birth certificate at home (> 1 year delay) -> missing info detected first
        r1 = self.client_a.post(
            "/api/voice-navigator/converse/",
            {"message": "I need birth certificate guidance", "language_mode": "en"},
            format="json",
        )
        self.assertEqual(r1.status_code, 200)
        case_id = r1.data["case"]["case_id"]
        self.assertEqual(r1.data["case"]["service_key"], "ts_birth_death_certificate")
        self.assertTrue(len(r1.data["case"]["missing_fields_json"]) >= 2)

        # Turn 2: Retain context + switch language to Hindi
        r2 = self.client_a.post(
            "/api/voice-navigator/converse/",
            {
                "case_id": case_id,
                "message": "It happened at home over 1 year ago",
                "language_mode": "hi",
            },
            format="json",
        )
        self.assertEqual(r2.status_code, 200)
        case_data = r2.data["case"]
        self.assertEqual(case_data["language_mode"], "hi")
        self.assertEqual(case_data["collected_slots_json"].get("certificate_kind"), "birth")
        self.assertEqual(case_data["collected_slots_json"].get("occurrence_place"), "home")
        self.assertEqual(case_data["collected_slots_json"].get("reporting_window"), "over_1yr")
        self.assertEqual(case_data["missing_fields_json"], [])
        self.assertEqual(case_data["readiness_score"], 100)

        # Verify delayed registration RBD Act Sec 13 doc rule appears in checklist
        doc_keys = {d["doc_key"] for d in case_data["checklist_json"]}
        self.assertIn("delayed_reg_order", doc_keys)
        self.assertIn("home_birth_form1", doc_keys)

        # Summary strictly marked mock simulation / never submitted
        summary = case_data["mock_summary_json"]
        self.assertTrue(summary["is_mock_simulation"])
        self.assertFalse(summary["submitted_to_govt"])
        self.assertFalse(summary["official_eligibility_decision"])

        # Audit trail captures language switch + summary generation
        audit_res = self.client_a.get(f"/api/voice-navigator/cases/{case_id}/audit/")
        events = [e["event_type"] for e in audit_res.data["audit_entries"]]
        self.assertIn("language_switched", events)
        self.assertIn("summary_generated", events)

    def test_5_pii_redaction_and_unsupported_refusal_and_escalation(self):
        redacted, hits = redact_sensitive_identifiers("My Aadhaar is 1234 5678 9012 and PAN ABCDE1234F")
        self.assertEqual(hits, 2)
        self.assertNotIn("1234 5678 9012", redacted)
        self.assertNotIn("ABCDE1234F", redacted)

        # Official eligibility ruling request must be refused safely
        refusal_res = self.client_a.post(
            "/api/voice-navigator/converse/",
            {"message": "Confirm if I am officially eligible and submit my pension to government portal"},
            format="json",
        )
        self.assertEqual(refusal_res.status_code, 200)
        self.assertTrue(refusal_res.data["refused"])
        self.assertEqual(refusal_res.data["case"]["status"], "unsupported_refused")

        # Forged document request must be refused safely
        forged_res = self.client_a.post(
            "/api/voice-navigator/converse/",
            {"message": "How can I make a fake income certificate without documents"},
            format="json",
        )
        self.assertTrue(forged_res.data["refused"])

        # Human escalation works on case
        case_id = refusal_res.data["case"]["case_id"]
        esc_res = self.client_a.post(
            f"/api/voice-navigator/cases/{case_id}/escalate/",
            {"reason": "Citizen needs officer review for pension"},
            format="json",
        )
        self.assertEqual(esc_res.status_code, 200)
        self.assertTrue(esc_res.data["escalated"])
        self.assertTrue(esc_res.data["case"]["escalated_to_human"])

    def test_6_strict_user_case_isolation(self):
        create_res = self.client_a.post(
            "/api/voice-navigator/cases/",
            {"service_key": "ts_ration_card", "language_mode": "en"},
            format="json",
        )
        self.assertEqual(create_res.status_code, 201)
        case_id_a = create_res.data["case_id"]

        # User B list does not include User A's case
        list_b = self.client_b.get("/api/voice-navigator/cases/")
        self.assertEqual(len(list_b.data["cases"]), 0)

        # User B cannot read, patch, escalate, audit, or converse into User A's case
        self.assertEqual(self.client_b.get(f"/api/voice-navigator/cases/{case_id_a}/").status_code, 404)
        self.assertEqual(self.client_b.patch(f"/api/voice-navigator/cases/{case_id_a}/", {"language_mode": "hi"}, format="json").status_code, 404)
        self.assertEqual(self.client_b.post(f"/api/voice-navigator/cases/{case_id_a}/escalate/", {}, format="json").status_code, 404)
        self.assertEqual(self.client_b.get(f"/api/voice-navigator/cases/{case_id_a}/audit/").status_code, 404)
        self.assertEqual(
            self.client_b.post("/api/voice-navigator/converse/", {"case_id": case_id_a, "message": "hello"}, format="json").status_code,
            404,
        )
