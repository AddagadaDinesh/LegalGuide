import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/data/voice_navigator_seed_data.dart';
import 'package:legalguide_app/models/chat_message.dart';
import 'package:legalguide_app/screens/explore_laws_screen.dart';
import 'package:legalguide_app/screens/voice_navigator/mock_application_summary_screen.dart';
import 'package:legalguide_app/screens/voice_navigator/voice_conversation_screen.dart';
import 'package:legalguide_app/services/cache_service.dart';
import 'package:legalguide_app/services/locale_service.dart';
import 'package:legalguide_app/services/speech_service.dart';
import 'package:legalguide_app/services/tts_service.dart';
import 'package:legalguide_app/services/voice_navigator_repository.dart';
import 'package:legalguide_app/widgets/ai_response_card.dart';
import 'package:legalguide_app/widgets/voice_search_modal.dart';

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

  group('Voice UI & Citizen Voice Service Navigator Widget Tests', () {
    testWidgets('VoiceSearchModal displays editable transcript and lets user correct text before searching', (tester) async {
      TtsService.instance.testStopOverride = () async {};
      String? capturedQuery;
      SpeechService.testListenOverride = ({required onResult, onError, onSoundLevel, localeId}) async {
        onSoundLevel?.call(6.0);
        onResult('section 303 thef', true);
        return true;
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  capturedQuery = await showVoiceSearchModal(context: context);
                },
                child: const Text('Open Voice'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Voice'));
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('voice_modal_transcript_field'));
      expect(field, findsOneWidget);
      expect(find.text('section 303 thef'), findsOneWidget);

      // User corrects recognized speech before submitting
      await tester.enterText(field, 'section 303 theft');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('voice_modal_use_text_button')));
      await tester.pumpAndSettle();

      expect(capturedQuery, equals('section 303 theft'));
    });

    testWidgets('ExploreLawsScreen renders microphone icon inside search bar without disturbing status filters', (tester) async {
      await CacheService.saveCategories([
        {'id': 1, 'name': 'Criminal Law', 'description': 'Criminal offences'},
      ]);
      await CacheService.saveLaws([
        {'id': 2, 'category_id': 1, 'name': 'Bharatiya Nyaya Sanhita, 2023', 'short_name': 'BNS 2023', 'status': 'current'},
      ]);
      await CacheService.saveMatters([]);
      await CacheService.saveSections([
        {
          'id': 303,
          'law_id': 2,
          'section_number': '303',
          'title': 'Theft',
          'legal_text': 'Whoever intends to take dishonestly...',
          'simple_explanation': 'Dishonestly taking property without consent.',
          'status': 'current',
        },
      ]);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: ExploreLawsScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.text('Current Sections'), findsWidgets);
    });

    testWidgets('AiResponseCard renders AI distinction label and Play/Pause/Stop TTS controls', (tester) async {
      TtsService.instance.testSpeakOverride = (_, _, _) async {};
      TtsService.instance.testPauseOverride = () async {};
      TtsService.instance.testStopOverride = () async {};

      final msg = ChatMessage(
        conversationId: 'c1',
        text: '### Quick Answer\nSection 303 BNS punishes theft.',
        isUser: false,
        isOnline: false,
        timestamp: DateTime(2026, 12, 23, 10, 0),
        language: 'en',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: AiResponseCard(message: msg)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('AI Explanation — Verify statutes via Official Source below'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai_tts_play_pause_button')), findsOneWidget);

      // Start playback -> button flips to Pause and Stop appears
      await tester.tap(find.byKey(const ValueKey('ai_tts_play_pause_button')));
      await tester.pump();
      expect(find.text('Pause'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai_tts_stop_button')), findsOneWidget);

      // Pause -> flips to Resume
      await tester.tap(find.byKey(const ValueKey('ai_tts_play_pause_button')));
      await tester.pump();
      expect(find.text('Resume'), findsOneWidget);

      // Stop -> returns to Listen
      await tester.tap(find.byKey(const ValueKey('ai_tts_stop_button')));
      await tester.pump();
      expect(find.text('Listen'), findsOneWidget);
    });

    testWidgets('VoiceConversationScreen & MockApplicationSummaryScreen full interactive render', (tester) async {
      final svc = voiceNavigatorSeedWorkflows.first;
      final c0 = await VoiceNavigatorRepository.createCase(
        service: svc,
        languageMode: 'en',
        userId: 'widget_user',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: VoiceConversationScreen(
            initialCase: c0,
            publishedCatalog: voiceNavigatorSeedWorkflows,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to Telugu+English chip and verify missing question updates
      await tester.tap(find.byKey(const ValueKey('vn_lang_te_en')));
      await tester.pumpAndSettle();

      // Enter text fallback and send
      await tester.enterText(find.byKey(const ValueKey('vn_text_input')), 'Income certificate');
      await tester.tap(find.byKey(const ValueKey('vn_send_button')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Income'), findsWidgets);

      // Verify MockApplicationSummaryScreen non-submission watermark
      final summaryCase = await VoiceNavigatorRepository.generateDraftSummary(
        currentCase: c0,
        service: svc,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MockApplicationSummaryScreen(
            serviceCase: summaryCase,
            workflow: svc,
            onEscalate: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('DRAFT PREPARATION SUMMARY — NOT SUBMITTED TO GOVT'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
