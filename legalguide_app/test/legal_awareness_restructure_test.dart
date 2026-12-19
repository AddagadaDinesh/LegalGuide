import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legalguide_app/data/legal_awareness_data.dart';
import 'package:legalguide_app/localization/app_strings.dart';
import 'package:legalguide_app/models/legal_awareness_item.dart';
import 'package:legalguide_app/screens/awareness_topic_screen.dart';
import 'package:legalguide_app/screens/emergency_guide_screen.dart';
import 'package:legalguide_app/screens/legal_awareness_screen.dart';
import 'package:legalguide_app/screens/railway_rules_screen.dart';
import 'package:legalguide_app/screens/traffic_rules_screen.dart';
import 'package:legalguide_app/services/analytics_service.dart';
import 'package:legalguide_app/services/locale_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LocaleService.init();
    await LocaleService.setLanguage('en');
    LegalAwarenessData.resetToDefaults();
    AnalyticsService.cancelTimersForTesting();
  });

  tearDown(() {
    LegalAwarenessData.resetToDefaults();
    AnalyticsService.cancelTimersForTesting();
  });

  group('Legal Awareness Data Registry & Architecture Tests', () {
    test('Initial items contain exactly 7 categories in expected order', () {
      final active = LegalAwarenessData.activeItems;
      expect(active.length, 7);
      expect(active[0].id, 'emergency_rights');
      expect(active[0].order, 1);
      expect(active[1].id, 'railway_rules');
      expect(active[1].order, 2);
      expect(active[2].id, 'traffic_rules');
      expect(active[2].order, 3);
      expect(active[3].id, 'consumer_rights');
      expect(active[3].order, 4);
      expect(active[4].id, 'cyber_safety');
      expect(active[4].order, 5);
      expect(active[5].id, 'womens_rights');
      expect(active[5].order, 6);
      expect(active[6].id, 'employee_rights');
      expect(active[6].order, 7);
    });

    test('Disabling a category hides it from activeItems', () {
      expect(LegalAwarenessData.activeItems.length, 7);
      LegalAwarenessData.setItemEnabled('consumer_rights', false);

      final active = LegalAwarenessData.activeItems;
      expect(active.length, 6);
      expect(active.any((item) => item.id == 'consumer_rights'), isFalse);

      // Re-enable
      LegalAwarenessData.setItemEnabled('consumer_rights', true);
      expect(LegalAwarenessData.activeItems.length, 7);
    });

    test('Future dynamic category can be registered cleanly', () {
      final customItem = LegalAwarenessItem(
        id: 'tenant_rights',
        title: 'Tenant & Rental Rules',
        subtitle: 'Security deposits, eviction notices, and rent agreement protections',
        icon: Icons.home_work_rounded,
        screenBuilder: (_) => const Scaffold(body: Text('Tenant Rights Screen')),
        order: 8,
        enabled: true,
      );

      LegalAwarenessData.registerItem(customItem);

      final active = LegalAwarenessData.activeItems;
      expect(active.length, 8);
      expect(active.last.id, 'tenant_rights');
      expect(active.last.title, 'Tenant & Rental Rules');
      expect(active.last.order, 8);
    });

    test('findById returns item when exists and null when not found', () {
      expect(LegalAwarenessData.findById('emergency_rights'), isNotNull);
      expect(LegalAwarenessData.findById('consumer_rights'), isNotNull);
      expect(LegalAwarenessData.findById('cyber_safety'), isNotNull);
      expect(LegalAwarenessData.findById('womens_rights'), isNotNull);
      expect(LegalAwarenessData.findById('employee_rights'), isNotNull);
      expect(LegalAwarenessData.findById('non_existent'), isNull);
    });
  });

  group('Legal Awareness Localization Tests', () {
    test('Translates parent title and subtitle across English, Telugu, and Hindi', () async {
      await LocaleService.setLanguage('en');
      expect(tr('Legal Awareness'), 'Legal Awareness');
      expect(tr('Rights, rules & citizen protections'), 'Rights, rules & citizen protections');

      await LocaleService.setLanguage('te');
      expect(tr('Legal Awareness'), 'చట్టపరమైన అవగాహన');
      expect(tr('Rights, rules & citizen protections'), 'హక్కులు, నిబంధనలు & పౌరుల రక్షణలు');

      await LocaleService.setLanguage('hi');
      expect(tr('Legal Awareness'), 'कानूनी जागरूकता');
      expect(tr('Rights, rules & citizen protections'), 'अधिकार, नियम और नागरिक सुरक्षा');
    });

    test('Translates all 7 category titles across English, Telugu, and Hindi', () async {
      await LocaleService.setLanguage('en');
      expect(tr('Emergency Rights Guide'), 'Emergency Rights Guide');
      expect(tr('Indian Railway Rules & Fines'), 'Indian Railway Rules & Fines');
      expect(tr('Traffic Rules & Driver Rights'), 'Traffic Rules & Driver Rights');
      expect(tr('Consumer Rights & Protection'), 'Consumer Rights & Protection');
      expect(tr('Cyber Safety & Digital Rights'), 'Cyber Safety & Digital Rights');
      expect(tr("Women's Rights & Safety"), "Women's Rights & Safety");
      expect(tr('Employee & Workplace Rights'), 'Employee & Workplace Rights');

      await LocaleService.setLanguage('te');
      expect(tr('Emergency Rights Guide'), 'అత్యవసర హక్కుల మార్గదర్శి');
      expect(tr('Indian Railway Rules & Fines'), 'రైల్వే నిబంధనలు & జరిమానాలు');
      expect(tr('Traffic Rules & Driver Rights'), 'ట్రాఫిక్ నిబంధనలు & డ్రైవర్ హక్కులు');
      expect(tr('Consumer Rights & Protection'), 'వినియోగదారుల హక్కులు & రక్షణ');
      expect(tr('Cyber Safety & Digital Rights'), 'సైబర్ భద్రత & డిజిటల్ హక్కులు');
      expect(tr("Women's Rights & Safety"), 'మహిళల హక్కులు & భద్రత');
      expect(tr('Employee & Workplace Rights'), 'ఉద్యోగుల & కార్యాలయ హక్కులు');

      await LocaleService.setLanguage('hi');
      expect(tr('Emergency Rights Guide'), 'आपातकालीन अधिकार गाइड');
      expect(tr('Indian Railway Rules & Fines'), 'भारतीय रेलवे नियम और जुर्माने');
      expect(tr('Traffic Rules & Driver Rights'), 'ट्रैफिक नियम एवं नागरिक अधिकार');
      expect(tr('Consumer Rights & Protection'), 'उपभोक्ता अधिकार और संरक्षण');
      expect(tr('Cyber Safety & Digital Rights'), 'साइबर सुरक्षा और डिजिटल अधिकार');
      expect(tr("Women's Rights & Safety"), 'महिला अधिकार और सुरक्षा');
      expect(tr('Employee & Workplace Rights'), 'कर्मचारी एवं कार्यस्थल अधिकार');
    });
  });

  group('LegalAwarenessScreen Widget & Navigation Tests', () {
    testWidgets('Renders AppBar, header, and all 7 categories cleanly in scrollable view', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: LegalAwarenessScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify AppBar title
      expect(find.text('Legal Awareness'), findsOneWidget);

      // Verify Header description
      expect(
        find.text('Explore important rights, rules and legal protections for everyday situations.'),
        findsOneWidget,
      );

      // Verify first 3 categories are visible on initial viewport
      expect(find.text('Emergency Rights Guide'), findsOneWidget);
      expect(find.text('Indian Railway Rules & Fines'), findsOneWidget);
      expect(find.text('Traffic Rules & Driver Rights'), findsOneWidget);

      // Scroll down to verify remaining 4 categories
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();

      expect(find.text('Consumer Rights & Protection'), findsOneWidget);
      expect(find.text('Cyber Safety & Digital Rights'), findsOneWidget);
      expect(find.text("Women's Rights & Safety"), findsOneWidget);
      expect(find.text('Employee & Workplace Rights'), findsOneWidget);

      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Emergency Rights Guide navigates to EmergencyGuideScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Emergency Rights Guide'));
      await tester.pumpAndSettle();

      expect(find.byType(EmergencyGuideScreen), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Indian Railway Rules & Fines navigates to RailwayRulesScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Indian Railway Rules & Fines'));
      await tester.pumpAndSettle();

      expect(find.byType(RailwayRulesScreen), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Traffic Rules & Driver Rights navigates to TrafficRulesScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Traffic Rules & Driver Rights'));
      await tester.pumpAndSettle();

      expect(find.byType(TrafficRulesScreen), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Consumer Rights & Protection navigates to ConsumerRightsScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Consumer Rights & Protection'), 300);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Consumer Rights & Protection'));
      await tester.pumpAndSettle();

      expect(find.byType(ConsumerRightsScreen), findsOneWidget);
      expect(find.text('Key Rights'), findsOneWidget);
      expect(find.text('Bare Acts & Laws'), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Cyber Safety & Digital Rights navigates to CyberSafetyScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Cyber Safety & Digital Rights'), 300);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cyber Safety & Digital Rights'));
      await tester.pumpAndSettle();

      expect(find.byType(CyberSafetyScreen), findsOneWidget);
      expect(find.text('Real Scenarios'), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Women\'s Rights & Safety navigates to WomensRightsScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text("Women's Rights & Safety"), 300);
      await tester.pumpAndSettle();

      await tester.tap(find.text("Women's Rights & Safety"));
      await tester.pumpAndSettle();

      expect(find.byType(WomensRightsScreen), findsOneWidget);
      expect(find.text('Helplines & Portals'), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Tapping Employee & Workplace Rights navigates to EmployeeRightsScreen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Employee & Workplace Rights'), 300);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Employee & Workplace Rights'));
      await tester.pumpAndSettle();

      expect(find.byType(EmployeeRightsScreen), findsOneWidget);
      expect(find.text('Key Rights'), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('Disabled categories do not appear on screen', (tester) async {
      LegalAwarenessData.setItemEnabled('employee_rights', false);

      await tester.pumpWidget(const MaterialApp(home: LegalAwarenessScreen()));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('Consumer Rights & Protection'), findsOneWidget);
      expect(find.text('Employee & Workplace Rights'), findsNothing);
      AnalyticsService.cancelTimersForTesting();
    });
  });
}
