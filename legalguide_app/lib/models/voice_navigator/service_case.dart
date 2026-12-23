class ServiceChecklistItem {
  final String docKey;
  final String labelEn;
  final String labelTe;
  final String labelHi;
  final String status; // 'likely_ready', 'required', 'missing'
  final String notes;

  const ServiceChecklistItem({
    required this.docKey,
    required this.labelEn,
    this.labelTe = '',
    this.labelHi = '',
    this.status = 'required',
    this.notes = '',
  });

  String localizedLabel(String languageMode) {
    if (languageMode == 'te' && labelTe.isNotEmpty) return labelTe;
    if (languageMode == 'hi' && labelHi.isNotEmpty) return labelHi;
    return labelEn;
  }

  factory ServiceChecklistItem.fromJson(Map<String, dynamic> json) => ServiceChecklistItem(
        docKey: json['doc_key']?.toString() ?? '',
        labelEn: json['label_en']?.toString() ?? '',
        labelTe: json['label_te']?.toString() ?? '',
        labelHi: json['label_hi']?.toString() ?? '',
        status: json['status']?.toString() ?? 'required',
        notes: json['notes']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'doc_key': docKey,
        'label_en': labelEn,
        'label_te': labelTe,
        'label_hi': labelHi,
        'status': status,
        'notes': notes,
      };
}

class ServiceTurn {
  final String id;
  final String caseId;
  final String role; // 'user' | 'assistant' | 'system'
  final String rawTranscript;
  final String normalizedText;
  final String languageCode;
  final bool isNoisyRecovered;
  final String intentTag;
  final Map<String, dynamic> verifiedFacts;
  final String aiExplanation;
  final DateTime createdAt;

  const ServiceTurn({
    required this.id,
    required this.caseId,
    required this.role,
    required this.rawTranscript,
    this.normalizedText = '',
    this.languageCode = 'en',
    this.isNoisyRecovered = false,
    this.intentTag = '',
    this.verifiedFacts = const {},
    this.aiExplanation = '',
    required this.createdAt,
  });

  factory ServiceTurn.fromJson(Map<String, dynamic> json, {String fallbackCaseId = ''}) => ServiceTurn(
        id: json['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
        caseId: json['case_id']?.toString() ?? fallbackCaseId,
        role: json['role']?.toString() ?? 'assistant',
        rawTranscript: json['raw_transcript']?.toString() ?? '',
        normalizedText: json['normalized_text']?.toString() ?? '',
        languageCode: json['language_code']?.toString() ?? 'en',
        isNoisyRecovered: json['is_noisy_recovered'] == true || json['is_noisy_recovered'] == 1,
        intentTag: json['intent_tag']?.toString() ?? '',
        verifiedFacts: Map<String, dynamic>.from((json['verified_facts_json'] as Map?) ?? {}),
        aiExplanation: json['ai_explanation']?.toString() ?? '',
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'case_id': caseId,
        'role': role,
        'raw_transcript': rawTranscript,
        'normalized_text': normalizedText,
        'language_code': languageCode,
        'is_noisy_recovered': isNoisyRecovered,
        'intent_tag': intentTag,
        'verified_facts_json': verifiedFacts,
        'ai_explanation': aiExplanation,
        'created_at': createdAt.toIso8601String(),
      };
}

class ServiceAuditEntry {
  final String id;
  final String caseId;
  final String actorUsername;
  final String eventType;
  final String detail;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;

  const ServiceAuditEntry({
    required this.id,
    required this.caseId,
    required this.actorUsername,
    required this.eventType,
    required this.detail,
    this.metadata = const {},
    required this.createdAt,
  });

  factory ServiceAuditEntry.fromJson(Map<String, dynamic> json, {String fallbackCaseId = ''}) => ServiceAuditEntry(
        id: json['id']?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
        caseId: json['case_id']?.toString() ?? fallbackCaseId,
        actorUsername: json['actor_username']?.toString() ?? 'citizen',
        eventType: json['event_type']?.toString() ?? 'info',
        detail: json['detail']?.toString() ?? '',
        metadata: Map<String, dynamic>.from((json['metadata_json'] as Map?) ?? {}),
        createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'case_id': caseId,
        'actor_username': actorUsername,
        'event_type': eventType,
        'detail': detail,
        'metadata_json': metadata,
        'created_at': createdAt.toIso8601String(),
      };
}

class ServiceCase {
  final String caseId;
  final String userId;
  final String serviceKey;
  final String serviceTitle;
  final String languageMode; // en | te | hi | te_en | hi_en
  final String currentStep;
  final String status; // in_progress | needs_info | ready_for_review | escalated | unsupported_refused | completed
  final Map<String, dynamic> collectedSlots;
  final List<Map<String, dynamic>> missingFields;
  final List<ServiceChecklistItem> checklist;
  final int readinessScore;
  final Map<String, dynamic> mockSummary;
  final int redactedPiiCount;
  final bool escalatedToHuman;
  final String escalationReason;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<ServiceTurn> turns;
  final List<ServiceAuditEntry> auditEntries;

  const ServiceCase({
    required this.caseId,
    required this.userId,
    this.serviceKey = '',
    this.serviceTitle = '',
    this.languageMode = 'en',
    this.currentStep = 'intent_discovery',
    this.status = 'in_progress',
    this.collectedSlots = const {},
    this.missingFields = const [],
    this.checklist = const [],
    this.readinessScore = 0,
    this.mockSummary = const {},
    this.redactedPiiCount = 0,
    this.escalatedToHuman = false,
    this.escalationReason = '',
    required this.createdAt,
    required this.updatedAt,
    this.turns = const [],
    this.auditEntries = const [],
  });

  factory ServiceCase.fromJson(Map<String, dynamic> json, {String fallbackUserId = 'guest'}) {
    final cid = json['case_id']?.toString() ?? '';
    return ServiceCase(
      caseId: cid,
      userId: json['user_id']?.toString() ?? fallbackUserId,
      serviceKey: json['service_key']?.toString() ?? '',
      serviceTitle: json['service_title']?.toString() ?? '',
      languageMode: json['language_mode']?.toString() ?? 'en',
      currentStep: json['current_step']?.toString() ?? 'intent_discovery',
      status: json['status']?.toString() ?? 'in_progress',
      collectedSlots: Map<String, dynamic>.from((json['collected_slots_json'] as Map?) ?? {}),
      missingFields: (json['missing_fields_json'] as List?)
              ?.whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList() ??
          const [],
      checklist: (json['checklist_json'] as List?)
              ?.whereType<Map>()
              .map((m) => ServiceChecklistItem.fromJson(Map<String, dynamic>.from(m)))
              .toList() ??
          const [],
      readinessScore: (json['readiness_score'] as num?)?.toInt() ?? 0,
      mockSummary: Map<String, dynamic>.from((json['mock_summary_json'] as Map?) ?? {}),
      redactedPiiCount: (json['redacted_pii_count'] as num?)?.toInt() ?? 0,
      escalatedToHuman: json['escalated_to_human'] == true || json['escalated_to_human'] == 1,
      escalationReason: json['escalation_reason']?.toString() ?? '',
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(json['updated_at']?.toString() ?? '') ?? DateTime.now(),
      turns: (json['turns'] as List?)
              ?.whereType<Map>()
              .map((m) => ServiceTurn.fromJson(Map<String, dynamic>.from(m), fallbackCaseId: cid))
              .toList() ??
          const [],
      auditEntries: (json['audit_entries'] as List?)
              ?.whereType<Map>()
              .map((m) => ServiceAuditEntry.fromJson(Map<String, dynamic>.from(m), fallbackCaseId: cid))
              .toList() ??
          const [],
    );
  }
}
