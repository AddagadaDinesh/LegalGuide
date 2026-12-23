from rest_framework import serializers
from .models import (
    ApprovedCitizenService,
    CitizenServiceCase,
    CitizenServiceTurn,
    ServiceWorkflowAudit,
)


class ApprovedCitizenServicePublicSerializer(serializers.ModelSerializer):
    """Public read-only serializer for published organizer-approved services."""

    class Meta:
        model = ApprovedCitizenService
        fields = [
            "id",
            "service_key",
            "title",
            "title_te",
            "title_hi",
            "subtitle",
            "subtitle_te",
            "subtitle_hi",
            "category",
            "region_state",
            "region_city",
            "icon_name",
            "accent_color",
            "keywords_en",
            "keywords_te_en",
            "keywords_hi_en",
            "workflow_steps_json",
            "required_questions_json",
            "document_rules_json",
            "official_sources_json",
            "escalation_contacts_json",
            "safety_disclaimer",
            "verification_status",
            "verified_at",
            "version",
            "display_order",
            "published_at",
        ]


class ApprovedCitizenServiceAdminSerializer(serializers.ModelSerializer):
    """Full governance serializer exposed ONLY to Legal Administrators."""

    class Meta:
        model = ApprovedCitizenService
        fields = "__all__"


class CitizenServiceTurnSerializer(serializers.ModelSerializer):
    class Meta:
        model = CitizenServiceTurn
        fields = [
            "id",
            "role",
            "raw_transcript",
            "normalized_text",
            "language_code",
            "is_noisy_recovered",
            "intent_tag",
            "verified_facts_json",
            "ai_explanation",
            "created_at",
        ]


class ServiceWorkflowAuditSerializer(serializers.ModelSerializer):
    class Meta:
        model = ServiceWorkflowAudit
        fields = [
            "id",
            "actor_username",
            "event_type",
            "detail",
            "metadata_json",
            "created_at",
        ]


class CitizenServiceCaseSerializer(serializers.ModelSerializer):
    service_title = serializers.CharField(source="service.title", read_only=True, default="")
    turns = CitizenServiceTurnSerializer(many=True, read_only=True)
    audit_entries = ServiceWorkflowAuditSerializer(many=True, read_only=True)

    class Meta:
        model = CitizenServiceCase
        fields = [
            "id",
            "case_id",
            "service",
            "service_key",
            "service_title",
            "language_mode",
            "current_step",
            "status",
            "collected_slots_json",
            "missing_fields_json",
            "checklist_json",
            "readiness_score",
            "mock_summary_json",
            "redacted_pii_count",
            "escalated_to_human",
            "escalation_reason",
            "created_at",
            "updated_at",
            "turns",
            "audit_entries",
        ]
