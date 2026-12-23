from django.urls import path
from .views import (
    AdminApproveServiceView,
    AdminPublishServiceView,
    AdminRejectServiceView,
    AdminServiceListCreateView,
    CaseAuditTrailView,
    CaseEscalateView,
    CaseSummaryView,
    PublishedServiceDetailView,
    PublishedServicesListView,
    UserCaseDetailView,
    UserCaseListCreateView,
    VoiceConverseView,
)

urlpatterns = [
    # Public organizer-approved catalog (published only)
    path("services/", PublishedServicesListView.as_view(), name="vn-services-list"),
    path("services/<str:service_key>/", PublishedServiceDetailView.as_view(), name="vn-service-detail"),

    # Authenticated citizen voice session & case files
    path("converse/", VoiceConverseView.as_view(), name="vn-converse"),
    path("cases/", UserCaseListCreateView.as_view(), name="vn-cases-list"),
    path("cases/<str:case_id>/", UserCaseDetailView.as_view(), name="vn-case-detail"),
    path("cases/<str:case_id>/summary/", CaseSummaryView.as_view(), name="vn-case-summary"),
    path("cases/<str:case_id>/escalate/", CaseEscalateView.as_view(), name="vn-case-escalate"),
    path("cases/<str:case_id>/audit/", CaseAuditTrailView.as_view(), name="vn-case-audit"),

    # Admin-only organizer approval & publishing pipeline
    path("admin/services/", AdminServiceListCreateView.as_view(), name="vn-admin-services"),
    path("admin/services/<int:pk>/approve/", AdminApproveServiceView.as_view(), name="vn-admin-approve"),
    path("admin/services/<int:pk>/publish/", AdminPublishServiceView.as_view(), name="vn-admin-publish"),
    path("admin/services/<int:pk>/reject/", AdminRejectServiceView.as_view(), name="vn-admin-reject"),
]
