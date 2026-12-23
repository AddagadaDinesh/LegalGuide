class ServiceWorkflowStep {
  final String stepKey;
  final String title;
  final String titleTe;
  final String titleHi;
  final String description;

  const ServiceWorkflowStep({
    required this.stepKey,
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    this.description = '',
  });

  factory ServiceWorkflowStep.fromJson(Map<String, dynamic> json) => ServiceWorkflowStep(
        stepKey: json['step_key']?.toString() ?? '',
        title: json['title']?.toString() ?? '',
        titleTe: json['title_te']?.toString() ?? '',
        titleHi: json['title_hi']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'step_key': stepKey,
        'title': title,
        'title_te': titleTe,
        'title_hi': titleHi,
        'description': description,
      };
}

class ServiceQuestion {
  final String fieldKey;
  final String promptEn;
  final String promptTe;
  final String promptHi;
  final String promptTeEn;
  final List<String> options;
  final bool required;

  const ServiceQuestion({
    required this.fieldKey,
    required this.promptEn,
    this.promptTe = '',
    this.promptHi = '',
    this.promptTeEn = '',
    this.options = const [],
    this.required = true,
  });

  factory ServiceQuestion.fromJson(Map<String, dynamic> json) => ServiceQuestion(
        fieldKey: json['field_key']?.toString() ?? '',
        promptEn: json['prompt_en']?.toString() ?? '',
        promptTe: json['prompt_te']?.toString() ?? '',
        promptHi: json['prompt_hi']?.toString() ?? '',
        promptTeEn: json['prompt_te_en']?.toString() ?? '',
        options: (json['options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        required: json['required'] != false,
      );

  Map<String, dynamic> toJson() => {
        'field_key': fieldKey,
        'prompt_en': promptEn,
        'prompt_te': promptTe,
        'prompt_hi': promptHi,
        'prompt_te_en': promptTeEn,
        'options': options,
        'required': required,
      };

  String localizedPrompt(String languageMode) {
    switch (languageMode) {
      case 'te':
        return promptTe.isNotEmpty ? promptTe : promptEn;
      case 'hi':
        return promptHi.isNotEmpty ? promptHi : promptEn;
      case 'te_en':
        return promptTeEn.isNotEmpty ? promptTeEn : promptEn;
      default:
        return promptEn;
    }
  }
}

class ServiceDocRule {
  final String docKey;
  final String labelEn;
  final String labelTe;
  final String labelHi;
  final Map<String, dynamic> requiredWhen;
  final String notes;

  const ServiceDocRule({
    required this.docKey,
    required this.labelEn,
    this.labelTe = '',
    this.labelHi = '',
    this.requiredWhen = const {'always': true},
    this.notes = '',
  });

  factory ServiceDocRule.fromJson(Map<String, dynamic> json) => ServiceDocRule(
        docKey: json['doc_key']?.toString() ?? '',
        labelEn: json['label_en']?.toString() ?? '',
        labelTe: json['label_te']?.toString() ?? '',
        labelHi: json['label_hi']?.toString() ?? '',
        requiredWhen: Map<String, dynamic>.from((json['required_when'] as Map?) ?? {'always': true}),
        notes: json['notes']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'doc_key': docKey,
        'label_en': labelEn,
        'label_te': labelTe,
        'label_hi': labelHi,
        'required_when': requiredWhen,
        'notes': notes,
      };
}

class ServiceOfficialSource {
  final String portalName;
  final String url;
  final String department;
  final String verifiedDate;
  final String referenceNote;

  const ServiceOfficialSource({
    required this.portalName,
    required this.url,
    required this.department,
    required this.verifiedDate,
    this.referenceNote = '',
  });

  factory ServiceOfficialSource.fromJson(Map<String, dynamic> json) => ServiceOfficialSource(
        portalName: json['portal_name']?.toString() ?? '',
        url: json['url']?.toString() ?? '',
        department: json['department']?.toString() ?? '',
        verifiedDate: json['verified_date']?.toString() ?? '',
        referenceNote: json['reference_note']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'portal_name': portalName,
        'url': url,
        'department': department,
        'verified_date': verifiedDate,
        'reference_note': referenceNote,
      };
}

class ServiceEscalationContact {
  final String label;
  final String number;
  final String portalUrl;
  final String reason;

  const ServiceEscalationContact({
    required this.label,
    required this.number,
    this.portalUrl = '',
    this.reason = '',
  });

  factory ServiceEscalationContact.fromJson(Map<String, dynamic> json) => ServiceEscalationContact(
        label: json['label']?.toString() ?? '',
        number: json['number']?.toString() ?? '',
        portalUrl: json['portal_url']?.toString() ?? '',
        reason: json['reason']?.toString() ?? '',
      );

  Map<String, dynamic> toJson() => {
        'label': label,
        'number': number,
        'portal_url': portalUrl,
        'reason': reason,
      };
}

class ServiceWorkflow {
  final int id;
  final String serviceKey;
  final String title;
  final String titleTe;
  final String titleHi;
  final String subtitle;
  final String subtitleTe;
  final String subtitleHi;
  final String category;
  final String regionState;
  final String regionCity;
  final String iconName;
  final String accentColor;
  final String keywordsEn;
  final String keywordsTeEn;
  final String keywordsHiEn;
  final List<ServiceWorkflowStep> steps;
  final List<ServiceQuestion> requiredQuestions;
  final List<ServiceDocRule> documentRules;
  final List<ServiceOfficialSource> officialSources;
  final List<ServiceEscalationContact> escalationContacts;
  final String safetyDisclaimer;
  final String status;
  final String verificationStatus;
  final String verifiedAt;
  final int version;
  final int displayOrder;

  const ServiceWorkflow({
    this.id = 0,
    required this.serviceKey,
    required this.title,
    this.titleTe = '',
    this.titleHi = '',
    required this.subtitle,
    this.subtitleTe = '',
    this.subtitleHi = '',
    this.category = 'Citizen Services',
    this.regionState = 'Telangana',
    this.regionCity = 'Hyderabad',
    this.iconName = 'record_voice_over',
    this.accentColor = '#0D9488',
    this.keywordsEn = '',
    this.keywordsTeEn = '',
    this.keywordsHiEn = '',
    this.steps = const [],
    this.requiredQuestions = const [],
    this.documentRules = const [],
    this.officialSources = const [],
    this.escalationContacts = const [],
    this.safetyDisclaimer =
        'LegalGuide provides informational guidance only. Official eligibility decisions and submissions happen solely through official government portals or centres.',
    this.status = 'published',
    this.verificationStatus = 'verified',
    this.verifiedAt = '2026-12-23',
    this.version = 1,
    this.displayOrder = 10,
  });

  bool get isPublished => status == 'published';

  String localizedTitle(String languageMode) {
    if (languageMode == 'te' && titleTe.isNotEmpty) return titleTe;
    if (languageMode == 'hi' && titleHi.isNotEmpty) return titleHi;
    return title;
  }

  String localizedSubtitle(String languageMode) {
    if (languageMode == 'te' && subtitleTe.isNotEmpty) return subtitleTe;
    if (languageMode == 'hi' && subtitleHi.isNotEmpty) return subtitleHi;
    return subtitle;
  }

  factory ServiceWorkflow.fromJson(Map<String, dynamic> json) {
    List<T> parseList<T>(dynamic raw, T Function(Map<String, dynamic>) builder) {
      if (raw is! List) return [];
      return raw.whereType<Map>().map((m) => builder(Map<String, dynamic>.from(m))).toList();
    }

    return ServiceWorkflow(
      id: (json['id'] as num?)?.toInt() ?? 0,
      serviceKey: json['service_key']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      titleTe: json['title_te']?.toString() ?? '',
      titleHi: json['title_hi']?.toString() ?? '',
      subtitle: json['subtitle']?.toString() ?? '',
      subtitleTe: json['subtitle_te']?.toString() ?? '',
      subtitleHi: json['subtitle_hi']?.toString() ?? '',
      category: json['category']?.toString() ?? 'Citizen Services',
      regionState: json['region_state']?.toString() ?? 'Telangana',
      regionCity: json['region_city']?.toString() ?? 'Hyderabad',
      iconName: json['icon_name']?.toString() ?? 'record_voice_over',
      accentColor: json['accent_color']?.toString() ?? '#0D9488',
      keywordsEn: json['keywords_en']?.toString() ?? '',
      keywordsTeEn: json['keywords_te_en']?.toString() ?? '',
      keywordsHiEn: json['keywords_hi_en']?.toString() ?? '',
      steps: parseList(json['workflow_steps_json'], ServiceWorkflowStep.fromJson),
      requiredQuestions: parseList(json['required_questions_json'], ServiceQuestion.fromJson),
      documentRules: parseList(json['document_rules_json'], ServiceDocRule.fromJson),
      officialSources: parseList(json['official_sources_json'], ServiceOfficialSource.fromJson),
      escalationContacts: parseList(json['escalation_contacts_json'], ServiceEscalationContact.fromJson),
      safetyDisclaimer: json['safety_disclaimer']?.toString() ??
          'LegalGuide provides informational guidance only and never submits applications to government systems.',
      status: json['status']?.toString() ?? 'published',
      verificationStatus: json['verification_status']?.toString() ?? 'verified',
      verifiedAt: json['verified_at']?.toString() ?? '2026-12-23',
      version: (json['version'] as num?)?.toInt() ?? 1,
      displayOrder: (json['display_order'] as num?)?.toInt() ?? 10,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'service_key': serviceKey,
        'title': title,
        'title_te': titleTe,
        'title_hi': titleHi,
        'subtitle': subtitle,
        'subtitle_te': subtitleTe,
        'subtitle_hi': subtitleHi,
        'category': category,
        'region_state': regionState,
        'region_city': regionCity,
        'icon_name': iconName,
        'accent_color': accentColor,
        'keywords_en': keywordsEn,
        'keywords_te_en': keywordsTeEn,
        'keywords_hi_en': keywordsHiEn,
        'workflow_steps_json': steps.map((e) => e.toJson()).toList(),
        'required_questions_json': requiredQuestions.map((e) => e.toJson()).toList(),
        'document_rules_json': documentRules.map((e) => e.toJson()).toList(),
        'official_sources_json': officialSources.map((e) => e.toJson()).toList(),
        'escalation_contacts_json': escalationContacts.map((e) => e.toJson()).toList(),
        'safety_disclaimer': safetyDisclaimer,
        'status': status,
        'verification_status': verificationStatus,
        'verified_at': verifiedAt,
        'version': version,
        'display_order': displayOrder,
      };
}
