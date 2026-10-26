import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalguide_app/models/chat_message.dart';
import 'package:legalguide_app/models/legal_section.dart';
import 'package:legalguide_app/services/locale_service.dart';
import 'package:legalguide_app/services/offline_qa_service.dart';
import 'package:legalguide_app/widgets/ai_response_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final List<LegalSection> sampleSections = [
    LegalSection(
      id: 11,
      lawId: 2, // Bharatiya Nyaya Sanhita, 2023
      sectionNumber: '303',
      title: 'Theft',
      legalText:
          'Whoever, intending to take dishonestly any movable property out of the possession of any person without that person\'s consent, moves that property in order to such taking, is said to commit theft.',
      simpleExplanation:
          'Theft means taking someone else\'s movable property dishonestly without their consent.',
      punishment: 'Imprisonment up to 3 years, or fine, or both.',
      purpose: 'Penalize dishonest taking of movable property',
      relevantDocuments: 'FIR copy, proof of ownership',
      source: 'India Code',
      keywords:
          'theft, stole, phone theft, stealing, laptop theft, wallet, property, dishonest, bns 303',
    ),
    LegalSection(
      id: 2,
      lawId: 2,
      sectionNumber: '103',
      title: 'Punishment for Murder',
      legalText: 'Whoever commits murder shall be punished with death...',
      simpleExplanation: 'Prescribes punishment for murder.',
      punishment: 'Death or imprisonment for life, and fine',
      purpose: 'Penalizing intentional killing',
      relevantDocuments: 'FIR copy, post-mortem report',
      source: 'India Code',
      keywords: 'murder, kill, homicide, death penalty, bns 103',
    ),
  ];

  group('BUG 1: Connectivity, Status Banners, and Accurate Labels', () {
    testWidgets(
      'Header online + successful AI response renders "🟢 Online" banner',
      (tester) async {
        LocaleService.language.value = 'en';

        final msg = ChatMessage(
          id: 'msg_online_1',
          conversationId: 'conv_1',
          role: 'assistant',
          text: 'Quick Answer: Yes, consumer protection applies to all digital devices.\n\nExplanation: Under the Consumer Protection Act, consumers have rights against defects.',
          isUser: false,
          isOnline: true,
          responseSource: 'online',
          timestamp: DateTime.now(),
        );

        expect(msg.isOnlineService, isTrue);
        expect(msg.isServiceUnavailableFallback, isFalse);
        expect(msg.isOfflineFallback, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AiResponseCard(message: msg),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('🟢 Online'), findsOneWidget);
        expect(find.textContaining('AI service temporarily unavailable'), findsNothing);
        expect(find.textContaining('Offline – Using LegalGuide Knowledge'), findsNothing);
      },
    );

    testWidgets(
      'Header online + backend unavailable renders "⚠️ AI service temporarily unavailable"',
      (tester) async {
        LocaleService.language.value = 'en';

        final msg = ChatMessage(
          id: 'msg_fallback_1',
          conversationId: 'conv_1',
          role: 'assistant',
          text: 'Quick Answer: Laptop laws in India encompass the IT Act 2000 and DPDP Act 2023.\n\nExplanation: Data protection and cyber regulations govern computer usage.',
          isUser: false,
          isOnline: false,
          responseSource: 'service_unavailable_fallback',
          timestamp: DateTime.now(),
        );

        expect(msg.isServiceUnavailableFallback, isTrue);
        expect(msg.isOfflineFallback, isFalse);
        expect(msg.isOnlineService, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AiResponseCard(message: msg),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('⚠️ AI service temporarily unavailable — showing local legal knowledge'),
          findsOneWidget,
        );
        expect(find.textContaining('Offline – Using LegalGuide Knowledge'), findsNothing);
        expect(find.text('🟢 Online'), findsNothing);
      },
    );

    testWidgets(
      'Device offline renders genuine "🟠 Offline – Using LegalGuide Knowledge" banner',
      (tester) async {
        LocaleService.language.value = 'en';

        final msg = ChatMessage(
          id: 'msg_offline_1',
          conversationId: 'conv_1',
          role: 'assistant',
          text: 'Quick Answer: Local legal knowledge summary.\n\nExplanation: Showing offline content.',
          isUser: false,
          isOnline: false,
          responseSource: 'offline_fallback',
          timestamp: DateTime.now(),
        );

        expect(msg.isOfflineFallback, isTrue);
        expect(msg.isServiceUnavailableFallback, isFalse);
        expect(msg.isOnlineService, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: AiResponseCard(message: msg),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('🟠 Offline – Using LegalGuide Knowledge'),
          findsOneWidget,
        );
        expect(find.textContaining('AI service temporarily unavailable'), findsNothing);
        expect(find.text('🟢 Online'), findsNothing);
      },
    );

    test('ChatMessage responseSource serialization preserves all 3 states', () {
      final msgOnline = ChatMessage(
        id: '1',
        conversationId: 'c1',
        role: 'assistant',
        text: 'hello',
        isUser: false,
        isOnline: true,
        responseSource: 'online',
        timestamp: DateTime(2026, 10, 25),
      );
      final mapOnline = msgOnline.toMap();
      final restoredOnline = ChatMessage.fromMap(mapOnline);
      expect(restoredOnline.responseSource, 'online');
      expect(restoredOnline.isOnlineService, isTrue);

      final msgServiceUnavailable = ChatMessage(
        id: '2',
        conversationId: 'c1',
        role: 'assistant',
        text: 'hello',
        isUser: false,
        isOnline: false,
        responseSource: 'service_unavailable_fallback',
        timestamp: DateTime(2026, 10, 25),
      );
      final mapUnavailable = msgServiceUnavailable.toMap();
      final restoredUnavailable = ChatMessage.fromMap(mapUnavailable);
      expect(restoredUnavailable.responseSource, 'service_unavailable_fallback');
      expect(restoredUnavailable.isServiceUnavailableFallback, isTrue);

      final msgOffline = ChatMessage(
        id: '3',
        conversationId: 'c1',
        role: 'assistant',
        text: 'hello',
        isUser: false,
        isOnline: false,
        responseSource: 'offline_fallback',
        timestamp: DateTime(2026, 10, 25),
      );
      final mapOffline = msgOffline.toMap();
      final restoredOffline = ChatMessage.fromMap(mapOffline);
      expect(restoredOffline.responseSource, 'offline_fallback');
      expect(restoredOffline.isOfflineFallback, isTrue);
    });
  });

  group('BUG 2: Query Relevance, Laptop Laws, and Safe Fallbacks', () {
    test('"laptop laws" query NEVER returns theft or BNS 303 in offline QA', () {
      final reply = OfflineQaService.answer('laptop laws', sampleSections);

      expect(reply.toLowerCase().contains('theft'), isFalse);
      expect(reply.contains('303'), isFalse);
      expect(reply.contains('BNS'), isFalse);
      expect(reply.contains('Information Technology Act'), isTrue);
      expect(reply.contains('Consumer Protection Act'), isTrue);
      expect(reply.contains('Digital Personal Data Protection Act'), isTrue);
      expect(reply.contains('Quick Answer'), isTrue);
      expect(reply.contains('Applicable Law'), isTrue);
      expect(reply.contains('Example'), isTrue);
      expect(reply.contains('Practical Steps'), isTrue);
    });

    test('"stolen laptop" query correctly addresses theft under BNS 303', () {
      final reply = OfflineQaService.answer('my laptop was stolen from cafe', sampleSections);

      expect(reply.toLowerCase().contains('theft'), isTrue);
      expect(reply.contains('303'), isTrue);
    });

    test('Irrelevant query produces honest fallback without inventing unrelated laws', () {
      final reply = OfflineQaService.answer(
        'quantum mechanics astrophysics satellite telemetry frequency',
        sampleSections,
      );

      // Should not return Theft (BNS 303) or Murder (BNS 103)
      expect(reply.toLowerCase().contains('theft'), isFalse);
      expect(reply.toLowerCase().contains('murder'), isFalse);
      expect(reply.contains('303'), isFalse);
      expect(reply.contains('103'), isFalse);
      expect(reply.contains('could not find a sufficiently relevant'), isTrue);
    });

    test('Different questions produce independent responses', () {
      final replyLaptop = OfflineQaService.answer('laptop rules and rights', sampleSections);
      final replyDivorce = OfflineQaService.answer('how to apply for divorce', sampleSections);

      expect(replyLaptop, isNot(equals(replyDivorce)));
      expect(replyLaptop.contains('Information Technology Act'), isTrue);
      expect(replyDivorce.contains('Information Technology Act'), isFalse);
    });
  });

  group('Response Parsing and Full Content Preservation', () {
    testWidgets('Complete structured response is fully rendered without truncation', (tester) async {
      final fullText = '''
Quick Answer: Laptop usage in India is governed by cybersecurity, privacy, and consumer protection laws.

Key Points:
- IT Act 2000 protects against unauthorized access.
- DPDP Act 2023 safeguards personal data.
- Consumer Protection Act 2019 covers hardware warranty defects.

What You Should Do:
1. Always keep purchase invoices.
2. File cyber complaints on cybercrime.gov.in.

Relevant Law:
- Section 43 & 66 of Information Technology Act, 2000
- Section 35 of Consumer Protection Act, 2019

Example:
If an employer or service center accesses private files without consent, remedies lie under Section 43/66 of the IT Act.
''';

      final msg = ChatMessage(
        id: 'msg_full_1',
        conversationId: 'c1',
        role: 'assistant',
        text: fullText,
        isUser: false,
        isOnline: true,
        responseSource: 'online',
        timestamp: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AiResponseCard(message: msg),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify that Quick Answer is displayed
      expect(find.text('QUICK ANSWER'), findsOneWidget);
      expect(
        find.textContaining('Laptop usage in India is governed by cybersecurity'),
        findsOneWidget,
      );

      // Verify Key Points are displayed
      expect(find.textContaining('IT Act 2000 protects against unauthorized access'), findsOneWidget);

      // Verify Action Toolbar (Listen, Copy) is rendered
      expect(find.text('Listen'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });
  });
}
