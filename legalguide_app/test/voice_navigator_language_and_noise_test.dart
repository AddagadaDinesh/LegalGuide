import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/data/voice_navigator_seed_data.dart';
import 'package:legalguide_app/models/voice_navigator/service_workflow.dart';
import 'package:legalguide_app/services/locale_service.dart';
import 'package:legalguide_app/services/speech_service.dart';
import 'package:legalguide_app/services/tts_service.dart';
import 'package:legalguide_app/services/voice_navigator_engine.dart';
import 'package:legalguide_app/services/voice_navigator_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SpeechService.resetForTesting();
    TtsService.instance.resetForTesting();
    await LocaleService.setLanguage('en');
  });

  tearDown(() {
    SpeechService.resetForTesting();
    TtsService.instance.resetForTesting();
  });

  group('Common Speech & TTS Infrastructure Upgrades', () {
    test('SpeechService classifies permission, timeout, noisy, and busy errors cleanly', () {
      final perm = SpeechService.classifyError('error_permission_denied');
      expect(perm.isPermissionError, isTrue);

      final timeout = SpeechService.classifyError('error_speech_timeout');
      expect(timeout.isTimeout, isTrue);
      expect(timeout.isNoisyOrNoMatch, isTrue);

      final busy = SpeechService.classifyError('busy');
      expect(busy.code, equals('busy'));
    });

    test('SpeechService resolves locales for EN, TE, HI, TE-EN, and manages session without overlap', () async {
      expect(SpeechService.getLocaleIdForLanguageCode('en'), equals('en_IN'));
      expect(SpeechService.getLocaleIdForLanguageCode('te'), equals('te_IN'));
      expect(SpeechService.getLocaleIdForLanguageCode('te_en'), equals('te_IN'));
      expect(SpeechService.getLocaleIdForLanguageCode('hi'), equals('hi_IN'));

      int startCount = 0;
      int stopCount = 0;
      SpeechService.testListenOverride = ({required onResult, onError, onSoundLevel, localeId}) async {
        startCount++;
        onSoundLevel?.call(8.0);
        onResult('income certificate kavali', false);
        return true;
      };
      SpeechService.testStopOverride = () async {
        stopCount++;
      };

      final ok1 = await SpeechService.startListening(
        localeId: 'te_en',
        onResult: (_, _) {},
      );
      expect(ok1, isTrue);
      expect(startCount, 1);
      expect(SpeechService.isListening, isTrue);
      expect(SpeechService.waveformSamplesNotifier.value.last, greaterThan(0.5));

      // Starting another session must cleanly stop prior session first
      final ok2 = await SpeechService.startListening(
        localeId: 'hi',
        onResult: (_, _) {},
      );
      expect(ok2, isTrue);
      expect(stopCount, 1);
      expect(startCount, 2);

      await SpeechService.disposeResources();
      expect(SpeechService.isListening, isFalse);
      expect(SpeechService.phaseNotifier.value, SpeechPhase.idle);
    });

    test('TtsService supports Play, Pause, Resume, Stop, language tags & long-answer detection', () async {
      final spokenLog = <String>[];
      int stopCalls = 0;
      int pauseCalls = 0;

      TtsService.instance.testSpeakOverride = (text, id, locale) async {
        spokenLog.add('$locale:$id:$text');
      };
      TtsService.instance.testStopOverride = () async {
        stopCalls++;
      };
      TtsService.instance.testPauseOverride = () async {
        pauseCalls++;
      };

      expect(TtsService.resolveLocaleTag('ఆదాయ పత్రం', languageCode: 'te_en'), equals('te-IN'));
      expect(TtsService.resolveLocaleTag('Income certificate', languageCode: 'te_en'), equals('en-IN'));
      expect(TtsService.resolveLocaleTag('आय प्रमाण पत्र', languageCode: 'hi'), equals('hi-IN'));

      await TtsService.instance.speak('Short answer', id: 'msg1', languageCode: 'te');
      expect(TtsService.instance.playbackState.value, TtsPlaybackState.playing);
      expect(spokenLog.last, startsWith('te-IN:msg1:'));

      // Pause
      await TtsService.instance.toggle(text: 'Short answer', id: 'msg1', languageCode: 'te');
      expect(TtsService.instance.playbackState.value, TtsPlaybackState.paused);
      expect(pauseCalls, 1);

      // Resume
      await TtsService.instance.toggle(text: 'Short answer', id: 'msg1', languageCode: 'te');
      expect(TtsService.instance.playbackState.value, TtsPlaybackState.playing);

      // Interrupt with a new utterance stops the old one first
      await TtsService.instance.speak('New answer', id: 'msg2', languageCode: 'en');
      expect(stopCalls, greaterThanOrEqualTo(1));
      expect(TtsService.instance.currentlyPlayingId.value, equals('msg2'));

      // Excessively long check
      final longText = List.filled(200, 'Legal provision details.').join(' ');
      expect(TtsService.isExcessivelyLong(longText), isTrue);

      await TtsService.instance.stop();
      expect(TtsService.instance.playbackState.value, TtsPlaybackState.idle);
      expect(TtsService.instance.currentlyPlayingId.value, isNull);
    });
  });

  group('Noisy Audio, Code-Mixing & Language Switching Tests', () {
    test('Cleans filler tokens, ASR duplicates, punctuation noise, and maps TE-EN / HI-EN phrases', () {
      final resTeEn = VoiceNavigatorEngine.normalizeUtterance(
        'um uh... income income aadhaya certificate kavali meeseva kosam~~',
      );
      expect(resTeEn.isNoisyRecovered, isTrue);
      expect(resTeEn.normalizedText, contains('income'));
      expect(resTeEn.normalizedText, contains('meeseva'));

      final resHiEn = VoiceNavigatorEngine.normalizeUtterance(
        'अरे... ration card banwana hai',
      );
      expect(resHiEn.isNoisyRecovered, isTrue);
      expect(resHiEn.normalizedText, contains('ration'));
      expect(resHiEn.normalizedText, contains('apply'));
    });

    test('Mid-conversation language switching preserves case context and writes audit entry', () async {
      final c0 = await VoiceNavigatorRepository.createCase(
        languageMode: 'en',
        userId: 'user_lang_test',
      );

      // Turn 1 in English
      final t1 = await VoiceNavigatorRepository.processTurn(
        currentCase: c0,
        rawInput: 'I need guidance for a birth certificate',
        languageMode: 'en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(t1.updatedCase.serviceKey, equals('ts_birth_death_certificate'));
      expect(t1.updatedCase.collectedSlots['certificate_kind'], equals('birth'));

      // Turn 2 switches to Telugu+English code-mixed
      final t2 = await VoiceNavigatorRepository.processTurn(
        currentCase: t1.updatedCase,
        rawInput: 'Hospital lo puttindi within 21 days',
        languageMode: 'te_en',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(t2.updatedCase.languageMode, equals('te_en'));
      expect(t2.updatedCase.collectedSlots['certificate_kind'], equals('birth'));
      expect(t2.updatedCase.collectedSlots['occurrence_place'], equals('hospital'));
      expect(t2.updatedCase.collectedSlots['reporting_window'], equals('within_21_days'));
      expect(t2.updatedCase.missingFields, isEmpty);
      expect(t2.updatedCase.readinessScore, greaterThanOrEqualTo(85));

      // Turn 3 switches to Hindi -> prompt localization reflects Hindi without losing slots
      final t3 = await VoiceNavigatorRepository.processTurn(
        currentCase: t2.updatedCase,
        rawInput: 'हाँ सब तैयार है',
        languageMode: 'hi',
        catalogOverride: voiceNavigatorSeedWorkflows,
      );
      expect(t3.updatedCase.languageMode, equals('hi'));
      expect(t3.replyText, contains('जन्म'));
      final events = t3.updatedCase.auditEntries.map((e) => e.eventType).toList();
      expect(events, contains('language_switched'));
    });

    test('Pending or rejected services are NEVER matched for citizens', () {
      final hiddenDraft = ServiceWorkflow.fromJson({
        'service_key': 'secret_pending_scheme',
        'title': 'Secret Housing Subsidy',
        'subtitle': 'Pending review',
        'keywords_en': 'housing subsidy secret pending',
        'status': 'pending_review',
      });
      final rejectedDraft = ServiceWorkflow.fromJson({
        'service_key': 'rejected_scheme',
        'title': 'Rejected Scheme',
        'subtitle': 'Rejected',
        'keywords_en': 'housing subsidy rejected',
        'status': 'rejected',
      });

      final matched = VoiceNavigatorEngine.matchService(
        'housing subsidy secret pending',
        [hiddenDraft, rejectedDraft, ...voiceNavigatorSeedWorkflows],
      );
      expect(matched, isNull);
    });
  });
}
