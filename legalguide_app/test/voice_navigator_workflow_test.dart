import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/data/voice_navigator_seed_data.dart';
import 'package:legalguide_app/services/voice_navigator_engine.dart';
import 'package:legalguide_app/services/voice_navigator_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Citizen Voice Navigator Workflow, PII, Isolation & Offline Recovery', () {
    test('Missing-info detection flags remaining questions and missing documents accurately', () async {
      final c0 = await VoiceNavigatorRepository.createCase(
        languageMode: 'en',
        userId: 'user_101',
      );

      final t1 = await VoiceNavigatorRepository.processTurn(
        currentCase: c0,
        rawInput: 'I need widow pension guidance, no bank passbook right now',
        languageMode: 'en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );

      expect(t1.updatedCase.serviceKey, equals('ts_welfare_pension'));
      expect(t1.updatedCase.collectedSlots['pension_type'], equals('widow'));
      expect(t1.updatedCase.collectedSlots['has_bank_passbook'], equals('no'));
      expect(t1.updatedCase.missingFields, isEmpty);

      final missingDocs = t1.updatedCase.checklist.where((d) => d.status == 'missing').toList();
      expect(missingDocs.any((d) => d.docKey == 'bank_passbook'), isTrue);
      // Conditional Widow doc must be included
      expect(t1.updatedCase.checklist.any((d) => d.docKey == 'husband_death_cert'), isTrue);
    });

    test('PII redaction strips Aadhaar, PAN & account numbers automatically', () async {
      final red = VoiceNavigatorEngine.redactSensitiveIdentifiers(
        'My Aadhaar 1234 5678 9012 PAN ABCDE1234F acct 987654321012',
      );
      expect(red.redactionCount, 3);
      expect(red.redactedText, isNot(contains('1234 5678 9012')));
      expect(red.redactedText, isNot(contains('ABCDE1234F')));
      expect(red.redactedText, isNot(contains('987654321012')));

      final c0 = await VoiceNavigatorRepository.createCase(userId: 'user_102');
      final res = await VoiceNavigatorRepository.processTurn(
        currentCase: c0,
        rawInput: 'Income certificate kavali my Aadhaar is 1234 5678 9012',
        languageMode: 'te_en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(res.redactedPiiCount, 1);
      expect(res.updatedCase.redactedPiiCount, 1);
      expect(res.updatedCase.turns.first.rawTranscript, contains('[REDACTED_ID]'));
      expect(res.updatedCase.auditEntries.any((e) => e.eventType == 'pii_redacted'), isTrue);
    });

    test('Refuses forged documents, official eligibility rulings & live government submission', () async {
      final c0 = await VoiceNavigatorRepository.createCase(userId: 'user_103');

      final r1 = await VoiceNavigatorRepository.processTurn(
        currentCase: c0,
        rawInput: 'Confirm if I am officially eligible and submit my pension to government portal',
        languageMode: 'en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(r1.refused, isTrue);
      expect(r1.updatedCase.status, equals('unsupported_refused'));

      final r2 = await VoiceNavigatorRepository.processTurn(
        currentCase: c0,
        rawInput: 'How can I make a fake income certificate',
        languageMode: 'en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(r2.refused, isTrue);
    });

    test('Mock summary watermark & Human Escalation record clean audit trail', () async {
      final svc = voiceNavigatorSeedWorkflows.firstWhere((s) => s.serviceKey == 'ts_dl_rc_parivahan');
      final c0 = await VoiceNavigatorRepository.createCase(service: svc, userId: 'user_104');

      final withSummary = await VoiceNavigatorRepository.generateDraftSummary(
        currentCase: c0,
        service: svc,
      );
      expect(withSummary.mockSummary['is_mock_simulation'], isTrue);
      expect(withSummary.mockSummary['submitted_to_govt'], isFalse);
      expect(withSummary.mockSummary['official_eligibility_decision'], isFalse);

      final escalated = await VoiceNavigatorRepository.escalateCase(
        currentCase: withSummary,
        reason: 'RTO biometric mismatch needs officer review',
      );
      expect(escalated.escalatedToHuman, isTrue);
      expect(escalated.status, equals('escalated'));
      expect(escalated.auditEntries.any((a) => a.eventType == 'human_escalated'), isTrue);
    });

    test('Offline fallback loads all 5 verified starter workflows safely without network', () async {
      final services = await VoiceNavigatorRepository.loadPublishedServices(syncOnline: false);
      expect(services.length, equals(5));
      expect(
        services.every((s) =>
            s.isPublished &&
            s.verificationStatus == 'verified' &&
            s.officialSources.isNotEmpty &&
            s.officialSources.every((src) => src.url.startsWith('https://'))),
        isTrue,
      );
    });

    test('Offline case creation and account switching preserve distinct per-user case objects', () async {
      final caseA = await VoiceNavigatorRepository.createCase(
        service: voiceNavigatorSeedWorkflows.first,
        userId: 'offline_user_a',
      );
      final caseB = await VoiceNavigatorRepository.createCase(
        service: voiceNavigatorSeedWorkflows.last,
        userId: 'offline_user_b',
      );
      expect(caseA.userId, equals('offline_user_a'));
      expect(caseB.userId, equals('offline_user_b'));
      expect(caseA.caseId, isNot(equals(caseB.caseId)));
      expect(caseA.serviceKey, isNot(equals(caseB.serviceKey)));
    });
  });
}
