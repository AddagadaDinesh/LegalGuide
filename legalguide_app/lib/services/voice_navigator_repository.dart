import '../data/voice_navigator_seed_data.dart';
import '../models/voice_navigator/service_case.dart';
import '../models/voice_navigator/service_workflow.dart';
import 'auth_service.dart';
import 'connectivity_status_service.dart';
import 'sqlite_legal_db.dart';
import 'voice_navigator_api_service.dart';
import 'voice_navigator_engine.dart';

class VoiceTurnOutcome {
  final ServiceCase updatedCase;
  final ServiceWorkflow? matchedService;
  final bool refused;
  final String? refusalTitle;
  final String replyText;
  final bool isOnlineBacked;
  final int redactedPiiCount;
  final bool isNoisyRecovered;

  const VoiceTurnOutcome({
    required this.updatedCase,
    this.matchedService,
    this.refused = false,
    this.refusalTitle,
    required this.replyText,
    this.isOnlineBacked = false,
    this.redactedPiiCount = 0,
    this.isNoisyRecovered = false,
  });
}

/// Account-isolated repository managing Citizen Voice Service Navigator workflows,
/// local SQLite persistence, and seamless offline/online operation.
class VoiceNavigatorRepository {
  static List<ServiceWorkflow> _inMemoryCatalog = List.from(voiceNavigatorSeedWorkflows);
  static int _caseSequence = 0;

  static Future<List<ServiceWorkflow>> loadPublishedServices({bool syncOnline = false}) async {
    if (syncOnline && ConnectivityStatusService.isBackendAvailable) {
      try {
        final remote = await VoiceNavigatorApiService.fetchPublishedServices();
        if (remote.isNotEmpty) {
          _inMemoryCatalog = remote;
          await SqliteLegalDb.upsertVoiceServices(remote);
          return remote;
        }
      } catch (_) {}
    }

    try {
      final cached = await SqliteLegalDb.getVoiceServices();
      if (cached.isNotEmpty) {
        _inMemoryCatalog = cached;
        return cached;
      }
    } catch (_) {}

    _inMemoryCatalog = List.from(voiceNavigatorSeedWorkflows);
    return _inMemoryCatalog;
  }

  static Future<List<ServiceCase>> loadUserCases({String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value ?? 'guest';
    try {
      final local = await SqliteLegalDb.getVoiceCases(userId: uid);
      if (local.isNotEmpty) return local;
    } catch (_) {}

    if (AuthService.isLoggedIn && ConnectivityStatusService.isBackendAvailable) {
      try {
        final remote = await VoiceNavigatorApiService.fetchUserCases();
        for (final c in remote) {
          await SqliteLegalDb.saveVoiceCase(c, userId: uid);
        }
        return remote;
      } catch (_) {}
    }
    return [];
  }

  static Future<ServiceCase> createCase({
    ServiceWorkflow? service,
    String languageMode = 'en',
    String? userId,
  }) async {
    final uid = userId ?? AuthService.currentUserId.value ?? 'guest';
    final now = DateTime.now();
    _caseSequence++;
    final caseId =
        'CVN-${now.microsecondsSinceEpoch.toRadixString(36).toUpperCase()}-$_caseSequence';

    VoiceChecklistEvaluation? eval;
    if (service != null) {
      eval = VoiceNavigatorEngine.evaluateChecklistAndMissing(service, {});
    }

    final newCase = ServiceCase(
      caseId: caseId,
      userId: uid,
      serviceKey: service?.serviceKey ?? '',
      serviceTitle: service?.title ?? '',
      languageMode: languageMode,
      currentStep: service != null ? 'details_check' : 'intent_discovery',
      status: service != null ? 'needs_info' : 'in_progress',
      missingFields: eval?.missingFields ?? const [],
      checklist: eval?.checklist ?? const [],
      readinessScore: eval?.readinessScore ?? 0,
      createdAt: now,
      updatedAt: now,
      auditEntries: [
        ServiceAuditEntry(
          id: 'aud_${now.microsecondsSinceEpoch}',
          caseId: caseId,
          actorUsername: AuthService.currentUsername.value ?? uid,
          eventType: 'case_created',
          detail: 'Started Service-Readiness Case (${service?.title ?? 'Voice Discovery'})',
          metadata: {'language_mode': languageMode},
          createdAt: now,
        ),
      ],
    );

    try {
      await SqliteLegalDb.saveVoiceCase(newCase, userId: uid);
    } catch (_) {}
    return newCase;
  }

  static Future<VoiceTurnOutcome> processTurn({
    required ServiceCase currentCase,
    required String rawInput,
    required String languageMode,
    List<ServiceWorkflow>? catalogOverride,
  }) async {
    final uid = currentCase.userId;
    final actor = AuthService.currentUsername.value ?? uid;
    final now = DateTime.now();
    final catalog = (catalogOverride ?? await loadPublishedServices()).where((s) => s.isPublished).toList();

    // 1. PII Redaction & Normalization
    final piiRes = VoiceNavigatorEngine.redactSensitiveIdentifiers(rawInput.trim());
    final normRes = VoiceNavigatorEngine.normalizeUtterance(piiRes.redactedText);

    final turns = List<ServiceTurn>.from(currentCase.turns);
    final audits = List<ServiceAuditEntry>.from(currentCase.auditEntries);

    var activeLanguage = currentCase.languageMode;
    if (languageMode != activeLanguage) {
      audits.add(ServiceAuditEntry(
        id: 'aud_lang_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'language_switched',
        detail: 'Language switched from $activeLanguage to $languageMode',
        metadata: {'from': activeLanguage, 'to': languageMode},
        createdAt: now,
      ));
      activeLanguage = languageMode;
    }

    if (piiRes.redactionCount > 0) {
      audits.add(ServiceAuditEntry(
        id: 'aud_pii_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'pii_redacted',
        detail: 'Automatically redacted ${piiRes.redactionCount} sensitive ID/account number(s).',
        createdAt: now,
      ));
    }

    // 2. Unsupported-Request / Official Eligibility Refusal
    final refusal = VoiceNavigatorEngine.checkUnsupportedOrUnsafe(
      piiRes.redactedText,
      languageMode: activeLanguage,
    );
    if (refusal != null) {
      turns.add(ServiceTurn(
        id: 'u_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        role: 'user',
        rawTranscript: piiRes.redactedText,
        normalizedText: normRes.normalizedText,
        languageCode: activeLanguage,
        isNoisyRecovered: normRes.isNoisyRecovered,
        intentTag: refusal.refusalType,
        createdAt: now,
      ));
      turns.add(ServiceTurn(
        id: 'a_${now.microsecondsSinceEpoch + 1}',
        caseId: currentCase.caseId,
        role: 'assistant',
        rawTranscript: refusal.message,
        languageCode: activeLanguage,
        intentTag: refusal.refusalType,
        verifiedFacts: const {
          'policy': 'No official eligibility decisions, forged docs, or live government submissions.',
          'helpline': '15100',
        },
        aiExplanation: refusal.message,
        createdAt: now.add(const Duration(milliseconds: 10)),
      ));
      audits.add(ServiceAuditEntry(
        id: 'aud_ref_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'unsupported_refused',
        detail: refusal.title,
        createdAt: now,
      ));

      final refusedCase = ServiceCase(
        caseId: currentCase.caseId,
        userId: uid,
        serviceKey: currentCase.serviceKey,
        serviceTitle: currentCase.serviceTitle,
        languageMode: activeLanguage,
        currentStep: currentCase.currentStep,
        status: 'unsupported_refused',
        collectedSlots: currentCase.collectedSlots,
        missingFields: currentCase.missingFields,
        checklist: currentCase.checklist,
        readinessScore: currentCase.readinessScore,
        mockSummary: currentCase.mockSummary,
        redactedPiiCount: currentCase.redactedPiiCount + piiRes.redactionCount,
        escalatedToHuman: currentCase.escalatedToHuman,
        escalationReason: currentCase.escalationReason,
        createdAt: currentCase.createdAt,
        updatedAt: now,
        turns: turns,
        auditEntries: audits,
      );
      try {
        await SqliteLegalDb.saveVoiceCase(refusedCase, userId: uid);
      } catch (_) {}

      return VoiceTurnOutcome(
        updatedCase: refusedCase,
        refused: true,
        refusalTitle: refusal.title,
        replyText: refusal.message,
        redactedPiiCount: piiRes.redactionCount,
        isNoisyRecovered: normRes.isNoisyRecovered,
      );
    }

    // 3. Optionally sync online if authenticated & reachable, else deterministic offline
    ServiceWorkflow? matched;
    if (currentCase.serviceKey.isNotEmpty) {
      matched = catalog.where((s) => s.serviceKey == currentCase.serviceKey).firstOrNull;
    }
    matched ??= VoiceNavigatorEngine.matchService(normRes.normalizedText, catalog);

    if (matched != null && currentCase.serviceKey.isEmpty) {
      audits.add(ServiceAuditEntry(
        id: 'aud_match_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'service_matched',
        detail: 'Matched verified workflow: ${matched.title}',
        createdAt: now,
      ));
    }

    turns.add(ServiceTurn(
      id: 'u_${now.microsecondsSinceEpoch}',
      caseId: currentCase.caseId,
      role: 'user',
      rawTranscript: piiRes.redactedText,
      normalizedText: normRes.normalizedText,
      languageCode: activeLanguage,
      isNoisyRecovered: normRes.isNoisyRecovered,
      intentTag: matched?.serviceKey ?? 'unmatched',
      createdAt: now,
    ));

    if (matched == null) {
      final clarify = activeLanguage == 'te'
          ? 'మీ అభ్యర్థన నుండి సేవను స్పష్టంగా గుర్తించలేకపోయాము. ఆదాయ/కుల/నివాస, రేషన్ కార్డు, పింఛను, డ్రైవింగ్ లైసెన్స్, లేదా జనన/మరణ పత్రంలో ఒకదాన్ని ఎంచుకోండి లేదా మానవ సహాయం కోరండి.'
          : (activeLanguage == 'hi'
              ? 'मैं आपकी बात से सेवा पहचान नहीं सका। कृपया आय/जाति/निवास, राशन कार्ड, पेंशन, ड्राइविंग लाइसेंस या जन्म/मृत्यु प्रमाण पत्र चुनें या मानवीय सहायता लें।'
              : 'I could not match a verified citizen service from that phrase. Please choose a service template or tap Human Support for assistance.');

      turns.add(ServiceTurn(
        id: 'a_${now.microsecondsSinceEpoch + 1}',
        caseId: currentCase.caseId,
        role: 'assistant',
        rawTranscript: clarify,
        languageCode: activeLanguage,
        intentTag: 'clarification_needed',
        verifiedFacts: {'available_services': catalog.map((e) => e.title).toList()},
        aiExplanation: clarify,
        createdAt: now.add(const Duration(milliseconds: 10)),
      ));
      audits.add(ServiceAuditEntry(
        id: 'aud_noise_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: normRes.isNoisyRecovered ? 'noisy_audio_fallback' : 'missing_detected',
        detail: 'Requested clarification to identify service.',
        createdAt: now,
      ));

      final clarifyCase = ServiceCase(
        caseId: currentCase.caseId,
        userId: uid,
        serviceKey: '',
        serviceTitle: '',
        languageMode: activeLanguage,
        currentStep: 'intent_discovery',
        status: 'needs_info',
        collectedSlots: currentCase.collectedSlots,
        missingFields: currentCase.missingFields,
        checklist: currentCase.checklist,
        readinessScore: currentCase.readinessScore,
        mockSummary: currentCase.mockSummary,
        redactedPiiCount: currentCase.redactedPiiCount + piiRes.redactionCount,
        createdAt: currentCase.createdAt,
        updatedAt: now,
        turns: turns,
        auditEntries: audits,
      );
      try {
        await SqliteLegalDb.saveVoiceCase(clarifyCase, userId: uid);
      } catch (_) {}

      return VoiceTurnOutcome(
        updatedCase: clarifyCase,
        replyText: clarify,
        redactedPiiCount: piiRes.redactionCount,
        isNoisyRecovered: normRes.isNoisyRecovered,
      );
    }

    // 4. Extract minimum necessary slots & run deterministic evaluation
    final updatedSlots = VoiceNavigatorEngine.extractSlots(
      normRes.normalizedText,
      matched.serviceKey,
      currentCase.collectedSlots,
    );
    final eval = VoiceNavigatorEngine.evaluateChecklistAndMissing(matched, updatedSlots);

    var provisionalCase = ServiceCase(
      caseId: currentCase.caseId,
      userId: uid,
      serviceKey: matched.serviceKey,
      serviceTitle: matched.title,
      languageMode: activeLanguage,
      currentStep: eval.nextStep,
      status: eval.caseStatus,
      collectedSlots: updatedSlots,
      missingFields: eval.missingFields,
      checklist: eval.checklist,
      readinessScore: eval.readinessScore,
      redactedPiiCount: currentCase.redactedPiiCount + piiRes.redactionCount,
      escalatedToHuman: currentCase.escalatedToHuman,
      escalationReason: currentCase.escalationReason,
      createdAt: currentCase.createdAt,
      updatedAt: now,
    );

    final mockSummary = eval.missingFields.isEmpty
        ? VoiceNavigatorEngine.buildMockSummary(provisionalCase, matched)
        : currentCase.mockSummary;

    final replyText = VoiceNavigatorEngine.buildConversationalReply(
      service: matched,
      languageMode: activeLanguage,
      evaluation: eval,
    );

    turns.add(ServiceTurn(
      id: 'a_${now.microsecondsSinceEpoch + 1}',
      caseId: currentCase.caseId,
      role: 'assistant',
      rawTranscript: replyText,
      languageCode: activeLanguage,
      intentTag: matched.serviceKey,
      verifiedFacts: {
        'service_key': matched.serviceKey,
        'service_title': matched.title,
        'verification_status': matched.verificationStatus,
        'verified_at': matched.verifiedAt,
        'official_sources': matched.officialSources.map((e) => e.toJson()).toList(),
        'safety_disclaimer': matched.safetyDisclaimer,
      },
      aiExplanation: replyText,
      createdAt: now.add(const Duration(milliseconds: 10)),
    ));

    audits.add(ServiceAuditEntry(
      id: 'aud_eval_${now.microsecondsSinceEpoch}',
      caseId: currentCase.caseId,
      actorUsername: actor,
      eventType: eval.missingFields.isEmpty ? 'summary_generated' : 'missing_detected',
      detail: eval.missingFields.isEmpty
          ? 'Generated draft mock summary & referral packet (Readiness: ${eval.readinessScore}%).'
          : 'Collected details; ${eval.missingFields.length} question(s) remaining (Readiness: ${eval.readinessScore}%).',
      createdAt: now,
    ));

    final finalCase = ServiceCase(
      caseId: provisionalCase.caseId,
      userId: uid,
      serviceKey: matched.serviceKey,
      serviceTitle: matched.title,
      languageMode: activeLanguage,
      currentStep: eval.nextStep,
      status: eval.caseStatus,
      collectedSlots: updatedSlots,
      missingFields: eval.missingFields,
      checklist: eval.checklist,
      readinessScore: eval.readinessScore,
      mockSummary: mockSummary,
      redactedPiiCount: provisionalCase.redactedPiiCount,
      escalatedToHuman: currentCase.escalatedToHuman,
      escalationReason: currentCase.escalationReason,
      createdAt: currentCase.createdAt,
      updatedAt: now,
      turns: turns,
      auditEntries: audits,
    );

    try {
      await SqliteLegalDb.saveVoiceCase(finalCase, userId: uid);
    } catch (_) {}

    // Fire-and-forget online mirror if logged in & backend online
    bool onlineMirrored = false;
    if (AuthService.isLoggedIn && ConnectivityStatusService.isBackendAvailable) {
      try {
        final remote = await VoiceNavigatorApiService.converseOnline(
          message: piiRes.redactedText,
          languageMode: activeLanguage,
          serviceKey: matched.serviceKey,
        );
        onlineMirrored = remote != null;
      } catch (_) {}
    }

    return VoiceTurnOutcome(
      updatedCase: finalCase,
      matchedService: matched,
      replyText: replyText,
      isOnlineBacked: onlineMirrored,
      redactedPiiCount: piiRes.redactionCount,
      isNoisyRecovered: normRes.isNoisyRecovered,
    );
  }

  static Future<ServiceCase> escalateCase({
    required ServiceCase currentCase,
    required String reason,
  }) async {
    final now = DateTime.now();
    final piiRes = VoiceNavigatorEngine.redactSensitiveIdentifiers(reason);
    final actor = AuthService.currentUsername.value ?? currentCase.userId;

    final audits = List<ServiceAuditEntry>.from(currentCase.auditEntries)
      ..add(ServiceAuditEntry(
        id: 'aud_esc_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'human_escalated',
        detail: 'Escalated to human helpdesk / official helpline: ${piiRes.redactedText}',
        createdAt: now,
      ));

    final escalated = ServiceCase(
      caseId: currentCase.caseId,
      userId: currentCase.userId,
      serviceKey: currentCase.serviceKey,
      serviceTitle: currentCase.serviceTitle,
      languageMode: currentCase.languageMode,
      currentStep: currentCase.currentStep,
      status: 'escalated',
      collectedSlots: currentCase.collectedSlots,
      missingFields: currentCase.missingFields,
      checklist: currentCase.checklist,
      readinessScore: currentCase.readinessScore,
      mockSummary: currentCase.mockSummary,
      redactedPiiCount: currentCase.redactedPiiCount + piiRes.redactionCount,
      escalatedToHuman: true,
      escalationReason: piiRes.redactedText,
      createdAt: currentCase.createdAt,
      updatedAt: now,
      turns: currentCase.turns,
      auditEntries: audits,
    );

    try {
      await SqliteLegalDb.saveVoiceCase(escalated, userId: currentCase.userId);
    } catch (_) {}

    if (AuthService.isLoggedIn && ConnectivityStatusService.isBackendAvailable) {
      await VoiceNavigatorApiService.escalateOnline(currentCase.caseId, piiRes.redactedText);
    }
    return escalated;
  }

  static Future<ServiceCase> generateDraftSummary({
    required ServiceCase currentCase,
    required ServiceWorkflow service,
  }) async {
    final now = DateTime.now();
    final actor = AuthService.currentUsername.value ?? currentCase.userId;
    final summary = VoiceNavigatorEngine.buildMockSummary(currentCase, service);
    final audits = List<ServiceAuditEntry>.from(currentCase.auditEntries)
      ..add(ServiceAuditEntry(
        id: 'aud_sum_${now.microsecondsSinceEpoch}',
        caseId: currentCase.caseId,
        actorUsername: actor,
        eventType: 'summary_generated',
        detail: 'Generated Mock Application Summary (${summary['referral_code']}).',
        createdAt: now,
      ));

    final updated = ServiceCase(
      caseId: currentCase.caseId,
      userId: currentCase.userId,
      serviceKey: currentCase.serviceKey,
      serviceTitle: service.title,
      languageMode: currentCase.languageMode,
      currentStep: 'mock_summary',
      status: currentCase.missingFields.isEmpty ? 'ready_for_review' : currentCase.status,
      collectedSlots: currentCase.collectedSlots,
      missingFields: currentCase.missingFields,
      checklist: currentCase.checklist,
      readinessScore: currentCase.readinessScore,
      mockSummary: summary,
      redactedPiiCount: currentCase.redactedPiiCount,
      escalatedToHuman: currentCase.escalatedToHuman,
      escalationReason: currentCase.escalationReason,
      createdAt: currentCase.createdAt,
      updatedAt: now,
      turns: currentCase.turns,
      auditEntries: audits,
    );
    try {
      await SqliteLegalDb.saveVoiceCase(updated, userId: currentCase.userId);
    } catch (_) {}
    return updated;
  }
}
