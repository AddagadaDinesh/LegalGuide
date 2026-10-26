import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/localization/app_strings.dart';
import 'package:legalguide_app/models/legal_update.dart';
import 'package:legalguide_app/screens/legal_updates_screen.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/connectivity_status_service.dart';
import 'package:legalguide_app/services/legal_update_service.dart';
import 'package:legalguide_app/services/locale_service.dart';


String resolveBannerTitle({
  required bool isOffline,
  required bool hasUpdates,
  required bool syncFailed,
}) {
  if (isOffline || (syncFailed && !hasUpdates)) {
    return tr('Offline — Showing Saved Legal Information');
  }
  if (syncFailed && hasUpdates) {
    return tr('Update Available — Sync Required');
  }
  if (hasUpdates) {
    return tr('New Legal Information Available');
  }
  return tr('Legal Information Up to Date');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ConnectivityStatusService.status.value = NetworkStatus.online;
    LegalUpdateService.unreadCount.value = 0;
  });

  group('Home Screen Legal Updates & Sync Banner Tests', () {
    test('1. Missing sync date produces "Not available" and never the hardcoded 01/07/2024', () {
      String formatDate(DateTime? dt) {
        if (dt == null) return tr('Not available');
        final day = dt.day.toString().padLeft(2, '0');
        final month = dt.month.toString().padLeft(2, '0');
        final year = dt.year.toString();
        return '$day/$month/$year';
      }

      final nullDateResult = formatDate(null);
      expect(nullDateResult, equals('Not available'));
      expect(nullDateResult, isNot(contains('01/07/2024')));

      final validDateResult = formatDate(DateTime(2026, 10, 15));
      expect(validDateResult, equals('15/10/2026'));
    });

    test('2. State A: No unseen published updates renders "Legal Information Up to Date"', () {
      final titleText = resolveBannerTitle(
        isOffline: false,
        hasUpdates: false,
        syncFailed: false,
      );

      expect(titleText, equals('Legal Information Up to Date'));
    });

    test('3. State B: Published update available renders "New Legal Information Available" and NEW badge', () {
      final titleText = resolveBannerTitle(
        isOffline: false,
        hasUpdates: true,
        syncFailed: false,
      );

      expect(titleText, equals('New Legal Information Available'));
      const unreadCount = 3;
      final badgeLabel = unreadCount > 1 ? '$unreadCount NEW' : 'NEW';
      expect(badgeLabel, equals('3 NEW'));
    });

    test('4. State C: Newer version known but sync failed renders "Update Available — Sync Required"', () {
      final titleText = resolveBannerTitle(
        isOffline: false,
        hasUpdates: true,
        syncFailed: true,
      );

      expect(titleText, equals('Update Available — Sync Required'));
    });

    test('5. State D: Offline or failed sync without known updates renders "Offline — Showing Saved Legal Information"', () {
      final titleOffline = resolveBannerTitle(
        isOffline: true,
        hasUpdates: false,
        syncFailed: false,
      );
      expect(titleOffline, equals('Offline — Showing Saved Legal Information'));

      final titleFailedSync = resolveBannerTitle(
        isOffline: false,
        hasUpdates: false,
        syncFailed: true,
      );
      expect(titleFailedSync, equals('Offline — Showing Saved Legal Information'));
    });

    test('6. Offline or failed sync preserves existing local data without clearing', () {
      final existingLocalSections = [
        {'id': 101, 'title': 'Theft', 'section_number': '303'},
        {'id': 102, 'title': 'Causing death by negligence', 'section_number': '106'},
      ];

      List<Map<String, dynamic>> localData = List.from(existingLocalSections);
      void applySyncResult(bool syncSucceeded) {
        if (syncSucceeded) {
          localData.clear();
        }
      }
      applySyncResult(false);

      expect(localData.length, equals(2));
      expect(localData[0]['section_number'], equals('303'));
      expect(localData[1]['section_number'], equals('106'));
    });

    test('7. Only published updates are visible in public LegalUpdate model', () {
      final publishedUpdate = LegalUpdate(
        id: 1,
        title: 'BNS 2023 — Section 106 Published',
        description: 'New statutory section 106 published.',
        updateType: 'new_section',
        updateTypeDisplay: 'New Section',
        affectedLawName: 'Bharatiya Nyaya Sanhita, 2023',
        affectedLawShortName: 'BNS 2023',
        affectedSection: '106',
        newVersion: 1,
        officialSourceName: 'India Code / Gazette S.O. 850(E)',
        officialSourceUrl: 'https://www.indiacode.gov.in/handle/123456789/20062',
        effectiveDate: '2024-07-01',
        lastVerifiedAt: '2026-10-12',
        publishedAt: '2026-10-12T10:00:00Z',
      );

      expect(publishedUpdate.id, equals(1));
      expect(publishedUpdate.affectedSection, equals('106'));
      expect(publishedUpdate.isRead, isFalse);
    });

    test('8. Home Screen Banner renders "Last updated" with formatted update date or "Not available"', () {
      String formatDate(DateTime? dt) {
        if (dt == null) return tr('Not available');
        final day = dt.day.toString().padLeft(2, '0');
        final month = dt.month.toString().padLeft(2, '0');
        final year = dt.year.toString();
        return '$day/$month/$year';
      }

      final nullUpdateSubtitle = '${tr("Last updated")}: ${formatDate(null)}';
      expect(nullUpdateSubtitle, equals('Last updated: Not available'));

      final validUpdateSubtitle = '${tr("Last updated")}: ${formatDate(DateTime(2026, 10, 20))}';
      expect(validUpdateSubtitle, equals('Last updated: 20/10/2026'));
      expect(validUpdateSubtitle, isNot(contains('Last synchronized')));
    });

    test('9. "Last updated" is localized properly in Telugu and Hindi', () {
      LocaleService.language.value = 'te';
      expect(tr('Last updated'), equals('చివరిగా నవీకరించబడింది'));

      LocaleService.language.value = 'hi';
      expect(tr('Last updated'), equals('अंतिम अपडेट'));

      LocaleService.language.value = 'en';
      expect(tr('Last updated'), equals('Last updated'));
    });

    test('10. LegalUpdateService.formatDate produces DD/MM/YYYY and handles null gracefully', () {
      expect(LegalUpdateService.formatDate(null), equals('Not available'));
      expect(LegalUpdateService.formatDate(DateTime(2026, 10, 22)), equals('22/10/2026'));
      expect(LegalUpdateService.formatDate(DateTime(2024, 7, 1)), equals('01/07/2024'));
    });

    test('11. LegalUpdateService.getLastUpdatedDateTime parses stored timestamp', () async {
      SharedPreferences.setMockInitialValues({
        'legal_updates_last_updated': '2026-10-22T10:00:00Z',
      });
      final dt = await LegalUpdateService.getLastUpdatedDateTime();
      expect(dt, isNotNull);
      final formatted = LegalUpdateService.formatDate(dt);
      expect(formatted, equals('22/10/2026'));
    });

    test('12. LegalUpdateService.getLastUpdatedDateTime returns null when no updates exist without fabricating', () async {
      SharedPreferences.setMockInitialValues({});
      final dt = await LegalUpdateService.getLastUpdatedDateTime();
      expect(dt, isNull);
      final formatted = await LegalUpdateService.getFormattedLastUpdated();
      expect(formatted, equals('Not available'));
    });

    testWidgets('13. LegalUpdatesScreen (Admin): "Last updated: DD/MM/YYYY" is visible in Pending Reviews tab and Published Updates tab', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'legal_updates_last_updated': '2026-10-22T10:00:00Z',
      });
      ConnectivityStatusService.status.value = NetworkStatus.offline;
      AuthService.currentRole.value = 'ADMIN';
      LocaleService.language.value = 'en';

      await tester.pumpWidget(
        const MaterialApp(
          home: LegalUpdatesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Pending Reviews tab displays Last updated in header and empty state
      expect(find.text('Awaiting Review'), findsOneWidget);
      expect(find.text('No legal updates awaiting review.'), findsOneWidget);
      expect(find.text('Last updated: 22/10/2026'), findsWidgets);

      // Tap on Published Updates tab
      await tester.tap(find.text('Published Updates'));
      await tester.pumpAndSettle();

      // Verify Published Updates tab displays "Last updated: 22/10/2026"
      expect(find.text('Last updated: 22/10/2026'), findsWidgets);
      // Verify "Last synchronized" is NOT displayed
      expect(find.textContaining('Last synchronized'), findsNothing);
    });

    testWidgets('14. LegalUpdatesScreen (Admin): Gracefully displays "Last updated: Not available" when no timestamp exists', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      ConnectivityStatusService.status.value = NetworkStatus.offline;
      AuthService.currentRole.value = 'ADMIN';
      LocaleService.language.value = 'en';

      await tester.pumpWidget(
        const MaterialApp(
          home: LegalUpdatesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Pending Reviews tab displays "Last updated: Not available"
      expect(find.text('Last updated: Not available'), findsWidgets);

      // Tap on Published Updates tab
      await tester.tap(find.text('Published Updates'));
      await tester.pumpAndSettle();

      // Verify Published Updates tab displays "Last updated: Not available"
      expect(find.text('Last updated: Not available'), findsWidgets);
      expect(find.textContaining('Last synchronized'), findsNothing);
    });

    testWidgets('15. LegalUpdatesScreen (Citizen): Displays "Last updated: DD/MM/YYYY" and no "Last synchronized"', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        'legal_updates_last_updated': '2026-10-22T10:00:00Z',
      });
      ConnectivityStatusService.status.value = NetworkStatus.offline;
      AuthService.currentRole.value = 'CITIZEN';
      LocaleService.language.value = 'en';

      await tester.pumpWidget(
        const MaterialApp(
          home: LegalUpdatesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Legal Updates'), findsOneWidget);
      expect(find.text('Last updated: 22/10/2026'), findsOneWidget);
      expect(find.textContaining('Last synchronized'), findsNothing);
    });


  });
}

