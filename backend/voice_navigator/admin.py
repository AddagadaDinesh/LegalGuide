from django.contrib import admin
from .models import (
    ApprovedCitizenService,
    CitizenServiceCase,
    CitizenServiceTurn,
    ServiceWorkflowAudit,
)


@admin.register(ApprovedCitizenService)
class ApprovedCitizenServiceAdmin(admin.ModelAdmin):
    list_display = ("title", "service_key", "category", "region_state", "status", "verification_status", "version", "enabled")
    list_filter = ("status", "verification_status", "region_state", "enabled")
    search_fields = ("title", "service_key", "keywords_en", "keywords_te_en")
    readonly_fields = ("created_at", "updated_at", "published_at")


@admin.register(CitizenServiceCase)
class CitizenServiceCaseAdmin(admin.ModelAdmin):
    list_display = ("case_id", "user", "service_key", "language_mode", "status", "readiness_score", "escalated_to_human", "updated_at")
    list_filter = ("status", "language_mode", "escalated_to_human")
    search_fields = ("case_id", "user__username", "service_key")
    readonly_fields = ("created_at", "updated_at")


@admin.register(CitizenServiceTurn)
class CitizenServiceTurnAdmin(admin.ModelAdmin):
    list_display = ("case", "role", "language_code", "is_noisy_recovered", "intent_tag", "created_at")
    list_filter = ("role", "language_code", "is_noisy_recovered")


@admin.register(ServiceWorkflowAudit)
class ServiceWorkflowAuditAdmin(admin.ModelAdmin):
    list_display = ("case", "actor_username", "event_type", "created_at")
    list_filter = ("event_type",)
