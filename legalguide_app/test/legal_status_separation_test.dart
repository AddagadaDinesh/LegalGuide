import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/models/law.dart';
import 'package:legalguide_app/models/legal_section.dart';
import 'package:legalguide_app/screens/admin_act_detail_screen.dart';
import 'package:legalguide_app/screens/explore_laws_screen.dart';
import 'package:legalguide_app/screens/section_detail_screen.dart';
import 'package:legalguide_app/services/analytics_service.dart';
import 'package:legalguide_app/services/cache_service.dart';
import 'package:legalguide_app/theme/app_theme.dart';
import 'package:legalguide_app/widgets/legal_section_card.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
    AnalyticsService.cancelTimersForTesting();
  });
  group('Approved Legal Status Names & Explanations', () {
    test('legalSectionStatuses exposes exact approved titles and explanations in order', () {
      expect(legalSectionStatuses.length, 4);

      expect(legalSectionStatuses[0].statusKey, 'current');
      expect(legalSectionStatuses[0].title, 'Current Sections');
      expect(
        legalSectionStatuses[0].explanation,
        'Legal provisions that are currently in force.',
      );

      expect(legalSectionStatuses[1].statusKey, 'amended');
      expect(legalSectionStatuses[1].title, 'Changed Law Sections');
      expect(
        legalSectionStatuses[1].explanation,
        'Legal provisions whose wording or rules have been changed. They may still be in force.',
      );

      expect(legalSectionStatuses[2].statusKey, 'historical');
      expect(legalSectionStatuses[2].title, 'Previous Law Sections');
      expect(
        legalSectionStatuses[2].explanation,
        'Earlier legal provisions retained for historical reference or cases relating to the past.',
      );

      expect(legalSectionStatuses[3].statusKey, 'repealed');
      expect(legalSectionStatuses[3].title, 'No Longer in Force');
      expect(
        legalSectionStatuses[3].explanation,
        'Legal provisions that are no longer legally operative.',
      );
    });

    test('LegalSection.fromJson preserves raw law_name & law_short_name for lawId > 17', () {
      final sec = LegalSection.fromJson({
        'id': 70,
        'law': 37,
        'law_name': 'Indian Penal Code, 1860',
        'law_short_name': 'IPC 1860',
        'section_number': 'Section 420',
        'title': 'Cheating and dishonestly inducing delivery of property',
        'legal_text': 'Whoever cheats...',
        'simple_explanation': 'Replaced by BNS Section 318.',
        'purpose': '',
        'punishment': '',
        'relevant_documents': '',
        'source': 'https://www.indiacode.gov.in/',
        'status': 'repealed',
        'amendment_info': 'Repealed by Bharatiya Nyaya Sanhita, 2023 s. 358.',
        'previous_version_ref': 'Now Bharatiya Nyaya Sanhita, 2023 (Section 318)',
      });

      expect(sec.lawName, 'Indian Penal Code, 1860');
      expect(sec.lawShortName, 'IPC 1860');
      expect(sec.statusDisplayLabel, 'No Longer in Force');
      expect(
        sec.statusExplanation,
        'Legal provisions that are no longer legally operative.',
      );
    });
  });

  group('LegalSectionCard & SectionDetailScreen Status Separation', () {
    LegalSection buildSection({
      required int id,
      required int lawId,
      required String status,
      String rawLawName = '',
      String rawLawShortName = '',
      String amendmentInfo = '',
      String? previousVersionRef,
    }) {
      return LegalSection(
        id: id,
        lawId: lawId,
        sectionNumber: 'Section $id',
        title: 'Title for $status $id',
        legalText: 'Statutory text $id',
        simpleExplanation: 'Simple explanation for $status $id',
        purpose: 'Purpose',
        punishment: 'Punishment',
        relevantDocuments: '',
        source: 'https://www.indiacode.gov.in/',
        status: status,
        rawLawName: rawLawName,
        rawLawShortName: rawLawShortName,
        amendmentInfo: amendmentInfo,
        previousVersionRef: previousVersionRef,
      );
    }

    testWidgets('LegalSectionCard displays Act name, status label, and amendment/repeal info',
        (tester) async {
      final amendedSec = buildSection(
        id: 22,
        lawId: 6,
        status: 'amended',
        amendmentInfo: 'Amended by Motor Vehicles (Amendment) Act, 2019',
      );
      final repealedSec = buildSection(
        id: 70,
        lawId: 37,
        status: 'repealed',
        rawLawName: 'Indian Penal Code, 1860',
        rawLawShortName: 'IPC 1860',
        amendmentInfo: 'Repealed by BNS 2023 s. 358 w.e.f. 01-07-2024.',
        previousVersionRef: 'Now Bharatiya Nyaya Sanhita, 2023 (Section 318)',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                LegalSectionCard(
                  section: amendedSec,
                  lawShortName: 'MV Act',
                  breadcrumb: 'Motor Vehicle Law · Motor Vehicles Act, 1988',
                  isBookmarked: false,
                  isFrequentlyViewed: false,
                  onBookmarkToggle: () {},
                  onTap: () {},
                ),
                LegalSectionCard(
                  section: repealedSec,
                  lawShortName: '',
                  breadcrumb: '',
                  isBookmarked: false,
                  isFrequentlyViewed: false,
                  onBookmarkToggle: () {},
                  onTap: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Changed Law Sections'), findsOneWidget);
      expect(find.text('Amended by Motor Vehicles (Amendment) Act, 2019'), findsOneWidget);
      expect(find.text('No Longer in Force'), findsOneWidget);
      expect(find.text('Indian Penal Code, 1860'), findsOneWidget);
      expect(find.text('Now Bharatiya Nyaya Sanhita, 2023 (Section 318)'), findsOneWidget);
    });

    testWidgets('SectionDetailScreen shows exact approved title & explanation for Changed Law Sections',
        (tester) async {
      final changedSec = buildSection(
        id: 56,
        lawId: 26,
        status: 'amended',
        rawLawName: 'Child and Adolescent Labour Act, 1986',
        amendmentInfo: 'Amended by Amendment Act, 2016.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SectionDetailScreen(section: changedSec),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Changed Law Sections'), findsOneWidget);
      expect(
        find.text(
          'Legal provisions whose wording or rules have been changed. They may still be in force.',
        ),
        findsOneWidget,
      );
      expect(find.text('Child and Adolescent Labour Act, 1986'), findsOneWidget);
      expect(find.text('Amended by Amendment Act, 2016.'), findsOneWidget);
      AnalyticsService.cancelTimersForTesting();
    });

    testWidgets('AdminActDetailScreen shows approved status labels in filters and isolates sections',
        (tester) async {
      final act = Law(
        id: 6,
        name: 'Motor Vehicles Act, 1988',
        shortName: 'MV Act',
        categoryId: 7,
        description: 'Road transport laws',
        status: 'current',
      );
      await CacheService.saveSections([
        buildSection(
          id: 1,
          lawId: 6,
          status: 'current',
        ).toJson(),
        buildSection(
          id: 22,
          lawId: 6,
          status: 'amended',
          amendmentInfo: 'Amended in 2019',
        ).toJson(),
      ]);

      await tester.pumpWidget(
        MaterialApp(
          home: AdminActDetailScreen(
            act: act,
            initialStatusFilter: 'amended',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(find.text('MV Act'), findsWidgets);
      await tester.ensureVisible(find.text('Current Sections (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Current Sections (1)'), findsOneWidget);
      expect(find.text('Changed Law Sections (1)'), findsOneWidget);
      expect(find.text('Previous Law Sections (0)'), findsOneWidget);
      expect(find.text('No Longer in Force (0)'), findsOneWidget);
      // Filtered to Changed Law Sections initially:
      await tester.ensureVisible(find.text('Title for amended 22'));
      await tester.pumpAndSettle();
      expect(find.text('Title for amended 22'), findsOneWidget);
      expect(find.text('Title for current 1'), findsNothing);

      // Tap Current Sections filter
      await tester.ensureVisible(find.text('Current Sections (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Current Sections (1)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Title for current 1'));
      await tester.pumpAndSettle();
      expect(find.text('Title for current 1'), findsOneWidget);
      expect(find.text('Title for amended 22'), findsNothing);
    });

    testWidgets('ExploreLawsScreen separates all 4 status groups and filters search by status',
        (tester) async {
      await CacheService.saveCategories([
        {'id': 1, 'name': 'Criminal Law', 'description': 'Criminal offences and procedure'},
      ]);
      await CacheService.saveLaws([
        {'id': 2, 'category': 1, 'name': 'Bharatiya Nyaya Sanhita, 2023', 'short_name': 'BNS 2023', 'status': 'current'},
        {'id': 6, 'category': 1, 'name': 'Motor Vehicles Act, 1988', 'short_name': 'MV Act', 'status': 'current'},
        {'id': 37, 'category': 1, 'name': 'Indian Penal Code, 1860', 'short_name': 'IPC 1860', 'status': 'repealed'},
      ]);
      await CacheService.saveMatters([]);
      await CacheService.saveSections([
        buildSection(id: 2, lawId: 2, status: 'current').toJson(),
        buildSection(id: 22, lawId: 6, status: 'amended', amendmentInfo: 'Amended in 2019').toJson(),
        buildSection(
          id: 72,
          lawId: 37,
          status: 'historical',
          rawLawName: 'Indian Penal Code, 1860',
          rawLawShortName: 'IPC 1860',
          previousVersionRef: 'Now BNS Sections 85 & 86',
        ).toJson(),
        buildSection(
          id: 70,
          lawId: 37,
          status: 'repealed',
          rawLawName: 'Indian Penal Code, 1860',
          rawLawShortName: 'IPC 1860',
          previousVersionRef: 'Now BNS Section 318',
        ).toJson(),
      ]);

      await tester.pumpWidget(
        const MaterialApp(
          home: ExploreLawsScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      // Overview shows all 4 separate status group cards & exact explanations
      expect(find.text('Browse by Legal Status'), findsOneWidget);
      expect(find.text('Current Sections'), findsWidgets);
      expect(find.text('Changed Law Sections'), findsWidgets);
      expect(find.text('Previous Law Sections'), findsWidgets);
      expect(find.text('No Longer in Force'), findsWidgets);
      expect(find.text('Legal provisions that are currently in force.'), findsOneWidget);
      expect(
        find.text('Legal provisions whose wording or rules have been changed. They may still be in force.'),
        findsOneWidget,
      );
      expect(
        find.text('Earlier legal provisions retained for historical reference or cases relating to the past.'),
        findsOneWidget,
      );
      expect(find.text('Legal provisions that are no longer legally operative.'), findsOneWidget);

      // Select "Changed Law Sections" chip
      await tester.tap(find.widgetWithText(ChoiceChip, 'Changed Law Sections'));
      await tester.pumpAndSettle();

      expect(find.text('Title for amended 22'), findsOneWidget);
      expect(find.text('Title for current 2'), findsNothing);
      expect(find.text('Title for historical 72'), findsNothing);
      expect(find.text('Title for repealed 70'), findsNothing);

      // Select "No Longer in Force" chip (scroll horizontal chip bar if needed)
      await tester.ensureVisible(find.text('Previous Law Sections').first);
      await tester.drag(find.byType(ListView).first, const Offset(-300, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'No Longer in Force'));
      await tester.pumpAndSettle();

      expect(find.text('Title for repealed 70'), findsOneWidget);
      expect(find.text('Title for current 2'), findsNothing);
      expect(find.text('Title for amended 22'), findsNothing);
    });
  });
}

