from django.conf import settings
from django.db import models


class ApprovedCitizenService(models.Model):
    """
    Organizer-approved citizen service workflow catalog.
    Only records with status='published' and enabled=True are returned to citizens.
    Pending, approved-unpublished, or rejected workflows stay admin-only.
    """

    STATUS_CHOICES = [
        ("pending_review", "Pending Review"),
        ("approved", "Approved (Not Published)"),
        ("published", "Published"),
        ("rejected", "Rejected"),
    ]

    VERIFICATION_CHOICES = [
        ("unverified", "Unverified"),
        ("verified", "Verified Official Source"),
        ("failed", "Verification Failed"),
    ]

    service_key = models.CharField(max_length=100, unique=True, db_index=True)
    title = models.CharField(max_length=220)
    title_te = models.CharField(max_length=220, blank=True)
    title_hi = models.CharField(max_length=220, blank=True)
    subtitle = models.CharField(max_length=320)
    subtitle_te = models.CharField(max_length=320, blank=True)
    subtitle_hi = models.CharField(max_length=320, blank=True)
    category = models.CharField(max_length=120, default="Citizen Services")
    region_state = models.CharField(max_length=80, default="Telangana")
    region_city = models.CharField(max_length=80, default="Hyderabad")
    icon_name = models.CharField(max_length=60, default="record_voice_over")
    accent_color = models.CharField(max_length=20, default="#0D9488")

    # Multilingual & code-mixed discovery keywords
    keywords_en = models.TextField(blank=True)
    keywords_te_en = models.TextField(blank=True)
    keywords_hi_en = models.TextField(blank=True)

    # Structured organizer-verified workflow data
    workflow_steps_json = models.JSONField(default=list, blank=True)
    required_questions_json = models.JSONField(default=list, blank=True)
    document_rules_json = models.JSONField(default=list, blank=True)
    official_sources_json = models.JSONField(default=list, blank=True)
    escalation_contacts_json = models.JSONField(default=list, blank=True)
    safety_disclaimer = models.TextField(
        default=(
            "LegalGuide provides informational preparation guidance based on "
            "organizer-approved official references. It does not make official "
            "eligibility decisions and never submits applications to government portals."
        )
    )

    # Governance & verification workflow
    status = models.CharField(max_length=30, choices=STATUS_CHOICES, default="pending_review", db_index=True)
    verification_status = models.CharField(max_length=30, choices=VERIFICATION_CHOICES, default="unverified")
    verified_at = models.DateField(null=True, blank=True)
    version = models.PositiveIntegerField(default=1)
    display_order = models.PositiveIntegerField(default=10)
    enabled = models.BooleanField(default=True)

    submitted_by = models.CharField(max_length=150, blank=True)
    reviewed_by = models.CharField(max_length=150, blank=True)
    published_by = models.CharField(max_length=150, blank=True)
    rejection_reason = models.TextField(blank=True)
    admin_notes = models.TextField(blank=True)
    audit_log = models.JSONField(default=list, blank=True)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)
    published_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        ordering = ["display_order", "id"]

    def __str__(self):
        return f"[{self.status.upper()}] {self.title} ({self.service_key})"


class CitizenServiceCase(models.Model):
    """
    User-scoped Service-Readiness Case File.
    Strictly isolated per authenticated user; stores minimum necessary non-PII slots.
    """

    CASE_STATUS_CHOICES = [
        ("in_progress", "In Progress"),
        ("needs_info", "Missing Information Detected"),
        ("ready_for_review", "Mock Summary Ready"),
        ("escalated", "Escalated to Human Support"),
        ("unsupported_refused", "Unsupported Request Refused"),
        ("completed", "Preparation Complete"),
    ]

    case_id = models.CharField(max_length=64, unique=True, db_index=True)
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="voice_service_cases",
    )
    service = models.ForeignKey(
        ApprovedCitizenService,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="cases",
    )
    service_key = models.CharField(max_length=100, blank=True)
    language_mode = models.CharField(max_length=20, default="en")
    current_step = models.CharField(max_length=60, default="intent_discovery")
    status = models.CharField(max_length=30, choices=CASE_STATUS_CHOICES, default="in_progress")

    collected_slots_json = models.JSONField(default=dict, blank=True)
    missing_fields_json = models.JSONField(default=list, blank=True)
    checklist_json = models.JSONField(default=list, blank=True)
    readiness_score = models.PositiveIntegerField(default=0)
    mock_summary_json = models.JSONField(default=dict, blank=True)
    redacted_pii_count = models.PositiveIntegerField(default=0)

    escalated_to_human = models.BooleanField(default=False)
    escalation_reason = models.TextField(blank=True)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-updated_at"]
        indexes = [
            models.Index(fields=["user", "-updated_at"]),
        ]

    def __str__(self):
        return f"{self.case_id} ({self.user.username} - {self.status})"


class CitizenServiceTurn(models.Model):
    """Stores PII-redacted conversational turns inside a Service-Readiness Case File."""

    ROLE_CHOICES = [
        ("user", "Citizen"),
        ("assistant", "Voice Navigator"),
        ("system", "System"),
    ]

    case = models.ForeignKey(
        CitizenServiceCase,
        on_delete=models.CASCADE,
        related_name="turns",
    )
    role = models.CharField(max_length=20, choices=ROLE_CHOICES)
    raw_transcript = models.TextField()
    normalized_text = models.TextField(blank=True)
    language_code = models.CharField(max_length=20, default="en")
    is_noisy_recovered = models.BooleanField(default=False)
    intent_tag = models.CharField(max_length=60, blank=True)
    verified_facts_json = models.JSONField(default=dict, blank=True)
    ai_explanation = models.TextField(blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at", "id"]


class ServiceWorkflowAudit(models.Model):
    """Chronological workflow audit trail per case."""

    case = models.ForeignKey(
        CitizenServiceCase,
        on_delete=models.CASCADE,
        related_name="audit_entries",
    )
    actor_username = models.CharField(max_length=150, default="citizen")
    event_type = models.CharField(max_length=60)
    detail = models.TextField()
    metadata_json = models.JSONField(default=dict, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["created_at", "id"]
