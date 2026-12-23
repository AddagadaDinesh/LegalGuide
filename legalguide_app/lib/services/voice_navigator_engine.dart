import '../models/voice_navigator/service_case.dart';
import '../models/voice_navigator/service_workflow.dart';

class VoiceSafetyCheckResult {
  final String refusalType;
  final String title;
  final String message;
  final bool escalateRecommended;

  const VoiceSafetyCheckResult({
    required this.refusalType,
    required this.title,
    required this.message,
    this.escalateRecommended = true,
  });
}

class VoiceNormalizationResult {
  final String normalizedText;
  final bool isNoisyRecovered;

  const VoiceNormalizationResult({
    required this.normalizedText,
    required this.isNoisyRecovered,
  });
}

class VoicePiiRedactionResult {
  final String redactedText;
  final int redactionCount;

  const VoicePiiRedactionResult({
    required this.redactedText,
    required this.redactionCount,
  });
}

class VoiceChecklistEvaluation {
  final List<Map<String, dynamic>> missingFields;
  final List<ServiceChecklistItem> checklist;
  final int readinessScore;
  final String nextStep;
  final String caseStatus;

  const VoiceChecklistEvaluation({
    required this.missingFields,
    required this.checklist,
    required this.readinessScore,
    required this.nextStep,
    required this.caseStatus,
  });
}

/// Deterministic offline + code-mixed citizen-service workflow engine.
/// Keeps organizer-approved requirements strictly separate from conversational phrasing.
class VoiceNavigatorEngine {
  static final _aadhaarLikeRe = RegExp(r'\b\d{4}[\s-]?\d{4}[\s-]?\d{4}\b');
  static final _panLikeRe = RegExp(r'\b[A-Za-z]{5}\d{4}[A-Za-z]\b');
  static final _longDigitsRe = RegExp(r'\b\d{9,18}\b');

  static final _eligibilityDecisionRe = RegExp(
    r'\b(confirm|decide|approve|guarantee|tell me if i am|check if i am)\b.{0,30}\b(eligible|approved|qualified)\b|'
    r'\bam i officially eligible\b|'
    r'\bapprove my (pension|ration|certificate|application|licence|license)\b|'
    r'\bsubmit my (application|form) (to|on) (government|meeseva|epds|parivahan|ghmc|portal)\b|'
    r'\bapply online for me directly\b',
    caseSensitive: false,
  );

  static final _forgedDocRe = RegExp(
    r'\b(fake|forged|duplicate fake|backdate|back-date|edit date illegally)\b.{0,40}\b(certificate|ration|pension|birth|death|licence|license|rc|income|caste)\b|'
    r'\b(bribe|bypass|skip verification|without documents make)\b|'
    r'\bhow (?:do|can) i forge\b',
    caseSensitive: false,
  );

  static const _fillerTokens = {
    'um', 'uh', 'er', 'ah', 'hmm', 'aaa', 'uhh', 'umm', 'like',
    'ante', 'mari', 'aa', 'అంటే', 'మరి', 'ఆ', 'मतलब', 'उम्म', 'अरे',
  };

  static const _phoneticLexicon = <String, String>{
    // Telugu-English & Telugu script
    'aadhaya': 'income',
    'aay': 'income',
    'ఆదాయ': 'income',
    'ఆదాయం': 'income',
    'kula': 'caste',
    'kulam': 'caste',
    'jati': 'caste',
    'కులం': 'caste',
    'కుల': 'caste',
    'nivasam': 'residence',
    'nivas': 'residence',
    'నివాస': 'residence',
    'biyyam': 'ration',
    'రేషన్': 'ration',
    'pinchan': 'pension',
    'pinshan': 'pension',
    'vrudhapya': 'senior citizen pension',
    'musali': 'senior citizen pension',
    'vidhava': 'widow pension',
    'పింఛను': 'pension',
    'పెన్షన్': 'pension',
    'వితంతు': 'widow',
    'వృద్ధాప్య': 'senior citizen',
    'puttina': 'birth',
    'janana': 'birth',
    'జనన': 'birth',
    'chanipoyina': 'death',
    'marana': 'death',
    'మరణ': 'death',
    'bandi': 'vehicle',
    'వాహన': 'vehicle',
    'లైసెన్స్': 'licence',
    'డ్రైవింగ్': 'driving',
    'kavali': 'need',
    'kavala': 'need',
    'cheyyali': 'apply',
    'kosam': 'for',
    'raledu': 'pending issue',
    'avunu': 'yes',
    'kadu': 'no',
    'kaadu': 'no',
    'అవును': 'yes',
    'కాదు': 'no',
    'intlo': 'home',
    'aaspitri': 'hospital',
    'ఆసుపత్రి': 'hospital',
    'hyderabad': 'telangana_hyderabad',
    'license': 'licence',
    'meeseva': 'meeseva',
    // Hindi-English & Hindi script
    'banwana': 'apply',
    'chahiye': 'need',
    'mrityu': 'death',
    'janam': 'birth',
    'budhapa': 'senior citizen pension',
    'vidhwa': 'widow pension',
    'vridha': 'senior citizen pension',
    'gaadi': 'vehicle',
    'ghar': 'home',
    'haan': 'yes',
    'nahi': 'no',
    'ha': 'yes',
    'हां': 'yes',
    'नहीं': 'no',
    'आय': 'income',
    'जाति': 'caste',
    'निवास': 'residence',
    'राशन': 'ration',
    'पेंशन': 'pension',
    'जन्म': 'birth',
    'मृत्यु': 'death',
    'लाइसेंस': 'licence',
    'ड्राइविंग': 'driving',
  };

  /// Redacts Aadhaar-like 12 digits, PAN codes, and 9-18 digit numeric account strings before persistence.
  static VoicePiiRedactionResult redactSensitiveIdentifiers(String text) {
    int count = 0;
    var cleaned = text.replaceAllMapped(_aadhaarLikeRe, (_) {
      count++;
      return '[REDACTED_ID]';
    });
    cleaned = cleaned.replaceAllMapped(_panLikeRe, (_) {
      count++;
      return '[REDACTED_PAN]';
    });
    cleaned = cleaned.replaceAllMapped(_longDigitsRe, (_) {
      count++;
      return '[REDACTED_NUMBER]';
    });
    return VoicePiiRedactionResult(redactedText: cleaned, redactionCount: count);
  }

  /// Cleans noisy ASR audio fragments and normalizes TE-EN / HI-EN code-mixed phrases.
  static VoiceNormalizationResult normalizeUtterance(String rawText) {
    var text = rawText.trim();
    bool isNoisy = false;

    final withoutJunk = text.replaceAll(RegExp(r'[~^*_=#]{2,}|(\.\.\.+)'), ' ');
    if (withoutJunk != text) {
      isNoisy = true;
    }
    text = withoutJunk;

    final matches = RegExp(r'[\w\u0C00-\u0C7F\u0900-\u097F]+').allMatches(text.toLowerCase());
    final cleanedTokens = <String>[];
    String? prevToken;

    for (final m in matches) {
      final tok = m.group(0) ?? '';
      if (tok.isEmpty) continue;
      if (_fillerTokens.contains(tok)) {
        isNoisy = true;
        continue;
      }
      if (tok == prevToken) {
        isNoisy = true;
        continue;
      }
      prevToken = tok;
      cleanedTokens.add(_phoneticLexicon[tok] ?? tok);
    }

    var normalized = cleanedTokens.join(' ');
    normalized = normalized.replaceAll(RegExp(r'\bmee\s+seva\b'), 'meeseva');
    return VoiceNormalizationResult(
      normalizedText: normalized.trim(),
      isNoisyRecovered: isNoisy,
    );
  }

  static VoiceSafetyCheckResult? checkUnsupportedOrUnsafe(String text, {String languageMode = 'en'}) {
    if (_forgedDocRe.hasMatch(text)) {
      return VoiceSafetyCheckResult(
        refusalType: 'unsupported_illegal',
        title: 'Unsupported Request',
        message: languageMode == 'te'
            ? 'నకిలీ పత్రాలు తయారు చేయడం లేదా ప్రభుత్వ పరిశీలనను దాటవేయడంలో నేను సహాయం చేయలేను. చట్టబద్ధమైన పత్రాల కోసం సహాయం చేయగలను లేదా 15100 ద్వారా న్యాయ సహాయం పొందవచ్చు.'
            : (languageMode == 'hi'
                ? 'मैं नकली प्रमाण पत्र बनाने या सरकारी सत्यापन को बायपास करने में मदद नहीं कर सकता। मैं वैध दस्तावेज़ सूची और आधिकारिक सहायता (15100) की जानकारी दे सकता हूँ।'
                : 'I cannot help create forged certificates, alter official dates, or bypass verification. I can guide you through lawful document preparation or connect you to Free Legal Aid (15100).'),
      );
    }

    if (_eligibilityDecisionRe.hasMatch(text)) {
      return VoiceSafetyCheckResult(
        refusalType: 'official_decision_or_submission',
        title: 'Official Decisions & Submissions Happen Only on Govt Portals',
        message: languageMode == 'te'
            ? 'LegalGuide అధికారిక అర్హత నిర్ణయాలు తీసుకోదు మరియు ప్రభుత్వ పోర్టల్స్‌కు దరఖాస్తులను పంపదు. మీ పత్రాలను సిద్ధం చేసుకోవడానికి మరియు మాక్ సారాంశం రూపొందించడానికి నేను సహాయం చేయగలను.'
            : (languageMode == 'hi'
                ? 'LegalGuide आधिकारिक पात्रता निर्णय नहीं लेता और सरकारी पोर्टल पर आवेदन जमा नहीं करता। मैं केवल दस्तावेज़ तैयारी और मॉक सारांश में मदद कर सकता हूँ।'
                : 'LegalGuide never makes official eligibility decisions and never submits applications to live government portals. I can prepare a personalized checklist and a draft mock summary for your visit.'),
      );
    }

    return null;
  }

  static ServiceWorkflow? matchService(String normalizedText, List<ServiceWorkflow> catalog) {
    final published = catalog.where((s) => s.isPublished).toList();
    if (published.isEmpty || normalizedText.trim().isEmpty) return null;

    final tokens = normalizedText.split(' ').where((t) => t.trim().isNotEmpty).toSet();
    ServiceWorkflow? best;
    int bestScore = 0;

    for (final svc in published) {
      int score = 0;
      final blob = '${svc.title} ${svc.keywordsEn} ${svc.keywordsTeEn} ${svc.keywordsHiEn}'.toLowerCase();
      for (final tok in tokens) {
        if (tok.length >= 3 && blob.contains(tok)) score += 2;
      }
      if (svc.serviceKey == 'ts_income_caste_residence' &&
          (normalizedText.contains('income') || normalizedText.contains('caste') || normalizedText.contains('residence') || normalizedText.contains('domicile'))) {
        score += 5;
      }
      if (svc.serviceKey == 'ts_ration_card' &&
          (normalizedText.contains('ration') || normalizedText.contains('fsc') || normalizedText.contains('epds'))) {
        score += 5;
      }
      if (svc.serviceKey == 'ts_welfare_pension' &&
          (normalizedText.contains('pension') || normalizedText.contains('widow') || normalizedText.contains('aasara') || normalizedText.contains('cheyutha'))) {
        score += 5;
      }
      if (svc.serviceKey == 'ts_dl_rc_parivahan' &&
          (normalizedText.contains('driving') || normalizedText.contains('licence') || normalizedText.contains('vehicle') || normalizedText.contains('parivahan') || normalizedText.contains('sarathi') || normalizedText.contains('vahan') || normalizedText.contains('llr') || normalizedText.contains('rto'))) {
        score += 5;
      }
      if (svc.serviceKey == 'ts_birth_death_certificate' &&
          (normalizedText.contains('birth') || normalizedText.contains('death') || normalizedText.contains('ghmc') || normalizedText.contains('cdma') || normalizedText.contains('crs'))) {
        score += 5;
      }

      if (score > bestScore) {
        bestScore = score;
        best = svc;
      }
    }
    return bestScore >= 4 ? best : null;
  }

  static final _negationWordRe = RegExp(r'\b(no|not|missing|without|ledu|kadu|nahi)\b');
  static final _affirmativeWordRe = RegExp(r'\b(yes|ready|have|avunu|haan|unni|unnai|undi)\b');

  static Map<String, dynamic> extractSlots(
    String normalizedText,
    String serviceKey,
    Map<String, dynamic> existing,
  ) {
    final slots = Map<String, dynamic>.from(existing);
    final hasNegation = _negationWordRe.hasMatch(normalizedText);
    final hasAffirmation = _affirmativeWordRe.hasMatch(normalizedText);

    if (serviceKey == 'ts_income_caste_residence') {
      if (normalizedText.contains('income')) {
        slots['certificate_subtype'] = 'income';
      } else if (normalizedText.contains('caste') || normalizedText.contains('community')) {
        slots['certificate_subtype'] = 'caste';
      } else if (normalizedText.contains('residence') || normalizedText.contains('domicile')) {
        slots['certificate_subtype'] = 'residence';
      }

      if (normalizedText.contains('telangana_hyderabad') || normalizedText.contains('telangana')) {
        slots['region_area'] = 'telangana_hyderabad';
      } else if (normalizedText.contains('other state')) {
        slots['region_area'] = 'other_state';
      }

      if (hasNegation) {
        slots['has_id_address_proof'] = 'no';
      } else if (hasAffirmation) {
        slots.putIfAbsent('has_id_address_proof', () => 'yes');
      }
    } else if (serviceKey == 'ts_ration_card') {
      if (normalizedText.contains('new') || normalizedText.contains('kotha') || normalizedText.contains('naya') || normalizedText.contains('apply')) {
        slots['ration_action'] = 'new_card';
      } else if (normalizedText.contains('add') || normalizedText.contains('member') || normalizedText.contains('update') || normalizedText.contains('change')) {
        slots['ration_action'] = 'member_update';
      } else if (normalizedText.contains('status') || normalizedText.contains('check')) {
        slots['ration_action'] = 'status_check';
      }
      if (hasNegation) {
        slots['has_income_cert'] = 'no';
      } else if (hasAffirmation) {
        slots.putIfAbsent('has_income_cert', () => 'yes');
      }
    } else if (serviceKey == 'ts_welfare_pension') {
      if (normalizedText.contains('widow')) {
        slots['pension_type'] = 'widow';
      } else if (normalizedText.contains('senior') || normalizedText.contains('old age') || normalizedText.contains('57')) {
        slots['pension_type'] = 'senior_citizen';
      }
      if (hasNegation) {
        slots['has_bank_passbook'] = 'no';
      } else if (hasAffirmation || normalizedText.contains('passbook')) {
        slots.putIfAbsent('has_bank_passbook', () => 'yes');
      }
    } else if (serviceKey == 'ts_dl_rc_parivahan') {
      if (normalizedText.contains('llr') || normalizedText.contains('learner')) {
        slots['transport_service_type'] = 'learner_dl';
      } else if (normalizedText.contains('permanent') || normalizedText.contains('renewal') || normalizedText.contains('driving') || normalizedText.contains('licence')) {
        slots['transport_service_type'] = 'permanent_dl';
      } else if (normalizedText.contains('rc') || normalizedText.contains('vehicle') || normalizedText.contains('registration') || normalizedText.contains('transfer') || normalizedText.contains('noc')) {
        slots['transport_service_type'] = 'vehicle_rc';
      }
      if (normalizedText.contains('30') && normalizedText.contains('yes')) {
        slots['held_llr_30_days'] = 'yes';
      } else if (normalizedText.contains('no llr')) {
        slots['held_llr_30_days'] = 'no';
      }
    } else if (serviceKey == 'ts_birth_death_certificate') {
      if (normalizedText.contains('birth')) {
        slots['certificate_kind'] = 'birth';
      } else if (normalizedText.contains('death')) {
        slots['certificate_kind'] = 'death';
      }
      if (normalizedText.contains('hospital')) {
        slots['occurrence_place'] = 'hospital';
      } else if (normalizedText.contains('home')) {
        slots['occurrence_place'] = 'home';
      }
      if (normalizedText.contains('21') && (normalizedText.contains('within') || normalizedText.contains('less') || normalizedText.contains('under') || normalizedText.contains('lopala'))) {
        slots['reporting_window'] = 'within_21_days';
      } else if (normalizedText.contains('over 1 year') || normalizedText.contains('after 1 year') || normalizedText.contains('years ago') || normalizedText.contains('delay') || normalizedText.contains('late')) {
        slots['reporting_window'] = 'over_1yr';
      } else if (normalizedText.contains('month') || normalizedText.contains('months') || normalizedText.contains('21d_to_1yr')) {
        slots['reporting_window'] = '21d_to_1yr';
      }
    }

    return slots;
  }

  static VoiceChecklistEvaluation evaluateChecklistAndMissing(
    ServiceWorkflow service,
    Map<String, dynamic> slots,
  ) {
    final missingFields = <Map<String, dynamic>>[];
    int requiredCount = 0;
    int answeredCount = 0;

    for (final q in service.requiredQuestions) {
      if (!q.required) continue;
      requiredCount++;
      final val = slots[q.fieldKey]?.toString().trim() ?? '';
      if (val.isEmpty) {
        missingFields.add(q.toJson());
      } else {
        answeredCount++;
      }
    }

    final checklist = <ServiceChecklistItem>[];
    for (final rule in service.documentRules) {
      final cond = rule.requiredWhen;
      bool include = false;
      if (cond['always'] == true) {
        include = true;
      } else if (cond.containsKey('field')) {
        final fval = slots[cond['field']];
        final secField = cond['secondary_field']?.toString();
        final secOk = secField == null || secField.isEmpty || slots[secField] == cond['secondary_equals'];
        if (cond.containsKey('equals') && fval == cond['equals'] && secOk) {
          include = true;
        } else if (cond['in'] is List && (cond['in'] as List).contains(fval) && secOk) {
          include = true;
        } else if (fval == null) {
          include = true;
        }
      }
      if (!include) continue;

      String status = 'required';
      if (slots['has_id_address_proof'] == 'yes' &&
          (rule.docKey == 'photo_id_proof' || rule.docKey == 'address_proof' || rule.docKey == 'address_proof_fsc')) {
        status = 'likely_ready';
      } else if (slots['has_id_address_proof'] == 'no' &&
          (rule.docKey == 'photo_id_proof' || rule.docKey == 'address_proof')) {
        status = 'missing';
      } else if (slots['has_income_cert'] == 'no' && rule.docKey == 'income_cert_fsc') {
        status = 'missing';
      } else if (slots['has_bank_passbook'] == 'no' && rule.docKey == 'bank_passbook') {
        status = 'missing';
      }

      checklist.add(ServiceChecklistItem(
        docKey: rule.docKey,
        labelEn: rule.labelEn,
        labelTe: rule.labelTe,
        labelHi: rule.labelHi,
        status: status,
        notes: rule.notes,
      ));
    }

    final qScore = requiredCount > 0 ? ((answeredCount / requiredCount) * 70).round() : 70;
    final missingDocs = checklist.where((c) => c.status == 'missing').length;
    final docScore = (answeredCount == requiredCount && missingDocs == 0)
        ? 30
        : (missingDocs == 0 ? 15 : 5);
    final readinessScore = (qScore + docScore).clamp(0, 100);

    return VoiceChecklistEvaluation(
      missingFields: missingFields,
      checklist: checklist,
      readinessScore: readinessScore,
      nextStep: missingFields.isEmpty ? 'mock_summary' : 'details_check',
      caseStatus: missingFields.isEmpty ? 'ready_for_review' : 'needs_info',
    );
  }

  static Map<String, dynamic> buildMockSummary(ServiceCase caseObj, ServiceWorkflow service) {
    final readyDocs = caseObj.checklist.where((d) => d.status != 'missing').map((d) => d.labelEn).toList();
    final missingDocs = caseObj.checklist.where((d) => d.status == 'missing').map((d) => d.labelEn).toList();

    return {
      'is_mock_simulation': true,
      'submitted_to_govt': false,
      'official_eligibility_decision': false,
      'watermark': 'DRAFT PREPARATION SUMMARY — NOT SUBMITTED TO ANY GOVERNMENT PORTAL',
      'referral_code': 'LG-REF-${caseObj.caseId}',
      'service_key': service.serviceKey,
      'service_title': service.title,
      'region': '${service.regionCity}, ${service.regionState}',
      'collected_non_sensitive_details': caseObj.collectedSlots,
      'readiness_score': caseObj.readinessScore,
      'ready_or_required_documents': readyDocs,
      'missing_documents': missingDocs,
      'official_sources': service.officialSources.map((s) => s.toJson()).toList(),
      'escalation_contacts': service.escalationContacts.map((e) => e.toJson()).toList(),
      'next_official_steps': [
        'Carry original supporting documents when visiting MeeSeva or applying on the official portal.',
        'Do not share Aadhaar/PAN/bank numbers inside third-party apps; enter them only on verified .gov.in portals or official counters.',
        'Official eligibility, prescribed fees, and approvals are determined solely by the competent government officer.',
      ],
    };
  }

  static String buildConversationalReply({
    required ServiceWorkflow service,
    required String languageMode,
    required VoiceChecklistEvaluation evaluation,
  }) {
    final nextQ = evaluation.missingFields.isNotEmpty
        ? ServiceQuestion.fromJson(evaluation.missingFields.first).localizedPrompt(languageMode)
        : '';

    if (languageMode == 'te') {
      final head = "మీరు '${service.localizedTitle('te')}' కోసం సిద్ధమవుతున్నారు. ";
      return nextQ.isNotEmpty
          ? '$headదయచేసి ఈ వివరం చెప్పండి: $nextQ'
          : '$headఅవసరమైన ప్రాథమిక వివరాలు పూర్తయ్యాయి. మీ పత్రాల జాబితా మరియు మాక్ సారాంశం సిద్ధంగా ఉన్నాయి.';
    }
    if (languageMode == 'hi') {
      final head = "आप '${service.localizedTitle('hi')}' की तैयारी कर रहे हैं। ";
      return nextQ.isNotEmpty
          ? '$headकृपया यह विवरण बताएं: $nextQ'
          : '$headन्यूनतम आवश्यक जानकारी पूरी हो गई है। आपकी दस्तावेज़ सूची और मॉक सारांश तैयार हैं।';
    }
    if (languageMode == 'te_en') {
      final head = "Meeru '${service.title}' kosam prepare avuthunnaru. ";
      return nextQ.isNotEmpty
          ? '${head}Dayachesi idi cheppandi: $nextQ'
          : '${head}Minimum details complete ayyayi. Mee documents checklist mariyu mock summary ready ga unnai.';
    }
    final head = "Matched your request to ${service.title} (${service.regionCity}, ${service.regionState}). ";
    return nextQ.isNotEmpty
        ? '${head}Next quick question: $nextQ'
        : '${head}All minimum questions are answered. Review your personalized document checklist and draft mock summary below.';
  }
}
