from rest_framework import serializers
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
)


class CategorySerializer(serializers.ModelSerializer):
    class Meta:
        model = Category
        fields = "__all__"


class LawSerializer(serializers.ModelSerializer):
    category_name = serializers.CharField(
        source="category.name",
        read_only=True
    )

    class Meta:
        model = Law
        fields = "__all__"


class LegalSectionSerializer(serializers.ModelSerializer):
    law_name = serializers.CharField(
        source="law.name",
        read_only=True
    )
    law_short_name = serializers.CharField(
        source="law.short_name",
        read_only=True
    )
    category_name = serializers.CharField(
        source="law.category.name",
        read_only=True
    )

    class Meta:
        model = LegalSection
        fields = "__all__"


class LegalSectionVersionSerializer(serializers.ModelSerializer):
    section_number = serializers.CharField(
        source="section.section_number",
        read_only=True
    )
    law_name = serializers.CharField(
        source="section.law.name",
        read_only=True
    )

    class Meta:
        model = LegalSectionVersion
        fields = "__all__"


class LegalUpdateRecordSerializer(serializers.ModelSerializer):
    law_name = serializers.SerializerMethodField()
    law_description = serializers.SerializerMethodField()
    category_name = serializers.SerializerMethodField()
    jurisdiction = serializers.SerializerMethodField()
    related_provisions = serializers.SerializerMethodField()
    change_reason = serializers.SerializerMethodField()
    verification_notes = serializers.SerializerMethodField()
    update_type_display = serializers.CharField(
        source="get_update_type_display",
        read_only=True
    )
    status_display = serializers.CharField(
        source="get_status_display",
        read_only=True
    )

    class Meta:
        model = LegalUpdateRecord
        fields = "__all__"

    def get_law_name(self, obj):
        if obj.act_name:
            return obj.act_name
        if obj.law:
            return obj.law.name
        if obj.section and obj.section.law:
            return obj.section.law.name
        return "Central Law of India"

    def get_law_description(self, obj):
        if obj.law and obj.law.description:
            return obj.law.description
        if obj.section and obj.section.law and obj.section.law.description:
            return obj.section.law.description
        return ""

    def get_category_name(self, obj):
        if obj.law and obj.law.category:
            return obj.law.category.name
        if obj.section and obj.section.law and obj.section.law.category:
            return obj.section.law.category.name
        return "National Statutory Law"

    def get_jurisdiction(self, obj):
        return "India (Central / Union Jurisdiction)"

    def get_related_provisions(self, obj):
        if obj.section:
            related = list(obj.section.related_sections.values_list("section_number", flat=True)[:5])
            if related:
                return ", ".join(f"Section {s}" for s in related)
        return ""

    def get_change_reason(self, obj):
        return obj.proposed_amendment_info or ""

    def get_verification_notes(self, obj):
        v_status = (obj.verification_status or "").lower()
        if v_status == "verified":
            return f"Verified against authoritative source: {obj.source_name}"
        elif v_status == "source_limited":
            return "Source available but official gazette circular requires manual cross-check."
        elif v_status == "needs_recheck":
            return "Source available but not yet verified — requires manual administrator confirmation."
        elif v_status == "unverified":
            return "Unverified staging record — authoritative source verification pending."
        else:
            return f"Verification status: {obj.verification_status or 'Pending verification'}"


class LegalMatterSerializer(serializers.ModelSerializer):
    category_name = serializers.CharField(
        source="category.name",
        read_only=True
    )

    class Meta:
        model = LegalMatter
        fields = "__all__"


class DatabaseSyncInfoSerializer(serializers.ModelSerializer):
    class Meta:
        model = DatabaseSyncInfo
        fields = "__all__"


class PublishedLegalUpdateSerializer(serializers.ModelSerializer):
    """User-safe serializer: only exposes published, verified legal update info."""
    update_type_display = serializers.CharField(
        source='get_update_type_display',
        read_only=True
    )

    class Meta:
        model = PublishedLegalUpdate
        fields = [
            'id',
            'title',
            'description',
            'update_type',
            'update_type_display',
            'affected_law_name',
            'affected_law_short_name',
            'affected_section',
            'old_version',
            'new_version',
            'official_source_name',
            'official_source_url',
            'effective_date',
            'published_at',
            'last_verified_at',
        ]


class AwarenessTopicSerializer(serializers.ModelSerializer):
    status_display = serializers.CharField(
        source='get_status_display',
        read_only=True
    )
    verification_status_display = serializers.CharField(
        source='get_verification_status_display',
        read_only=True
    )

    class Meta:
        model = AwarenessTopic
        fields = '__all__'
