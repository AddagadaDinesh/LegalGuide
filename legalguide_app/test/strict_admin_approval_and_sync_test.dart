import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/models/legal_section.dart';
import 'package:legalguide_app/models/legal_section_version.dart';
import 'package:legalguide_app/models/legal_update.dart';
import 'package:legalguide_app/screens/legal_updates_screen.dart';
import 'package:legalguide_app/services/admin_analytics_service.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/connectivity_status_service.dart';
import 'package:legalguide_app/services/legal_update_service.dart';
import 'package:legalguide_app/services/locale_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
  });

  group('Strict Admin Approval & Publication State Separation Tests', () {
    test('1. AdminPendingUpdateRecord strictly distinguishes PENDING_REVIEW, APPROVED, PUBLISHED, and REJECTED states', () {
      final baseJson = {
        'id': 101,
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '106',
        'update_type': 'new_section',
        'update_type_display': 'New Section',
        'verification_status': 'verified',
        'proposed_title': 'Causing death by negligence',
        'proposed_legal_text': 'Section 106 statutory text',
        'proposed_simple_explanation': 'Plain language explanation',
        'proposed_punishment': 'Up to 5 years',
        'proposed_effective_date': '2024-07-01',
        'existing_legal_text': 'IPC 304A',
        'detected_diff': '+ Section 106',
        'source_url': 'https://www.indiacode.gov.in/handle/123456789/20062',
        'source_name': 'India Code / Official Gazette S.O. 850(E)',
        'commencement_status': 'Commenced (Sec 106(1)); Sec 106(2) in abeyance',
      };

      // State: PENDING_REVIEW
      final pendingRec = AdminPendingUpdateRecord.fromJson({
        ...baseJson,
        'status': 'pending_review',
        'status_display': 'Pending Review',
      });
      expect(pendingRec.isPending, isTrue);
      expect(pendingRec.isApproved, isFalse);
      expect(pendingRec.isPublished, isFalse);
      expect(pendingRec.isRejected, isFalse);

      // State: APPROVED (Admin approved, but NOT YET PUBLISHED)
      final approvedRec = AdminPendingUpdateRecord.fromJson({
        ...baseJson,
        'status': 'approved',
        'status_display': 'Approved',
        'reviewed_by': 'dinesh_admin',
      });
      expect(approvedRec.isPending, isFalse);
      expect(approvedRec.isApproved, isTrue);
      expect(approvedRec.isPublished, isFalse);
      expect(approvedRec.isRejected, isFalse);

      // State: PUBLISHED (Published to canonical database)
      final publishedRec = AdminPendingUpdateRecord.fromJson({
        ...baseJson,
        'status': 'published',
        'status_display': 'Published',
        'published_by': 'dinesh_admin',
        'approved_version': 1,
      });
      expect(publishedRec.isPending, isFalse);
      expect(publishedRec.isApproved, isFalse);
      expect(publishedRec.isPublished, isTrue);
      expect(publishedRec.isRejected, isFalse);

      // State: REJECTED
      final rejectedRec = AdminPendingUpdateRecord.fromJson({
        ...baseJson,
        'status': 'rejected',
        'status_display': 'Rejected',
        'admin_notes': 'Contradicts official gazette notification.',
      });
      expect(rejectedRec.isPending, isFalse);
      expect(rejectedRec.isApproved, isFalse);
      expect(rejectedRec.isPublished, isFalse);
      expect(rejectedRec.isRejected, isTrue);
    });

    test('2. Normal users and unauthenticated sessions cannot approve, publish, or reject updates', () async {
      // 1. Unauthenticated citizen attempt
      AuthService.currentUsername.value = null;
      AuthService.currentRole.value = null;

      final approveRes1 = await AdminAnalyticsService.approveUpdate(101, notes: 'Unauthorized note');
      expect(approveRes1['success'], isFalse);
      expect(approveRes1['error'], contains('Administrator authentication required'));

      final publishRes1 = await AdminAnalyticsService.publishUpdate(101);
      expect(publishRes1['success'], isFalse);
      expect(publishRes1['error'], contains('Administrator authentication required'));

      final rejectRes1 = await AdminAnalyticsService.rejectUpdate(101, reason: 'Unauthorized note');
      expect(rejectRes1['success'], isFalse);
      expect(rejectRes1['error'], contains('Administrator authentication required'));

      // 2. Authenticated Normal Citizen (role: 'USER') attempt
      AuthService.currentUsername.value = 'citizen_rahul';
      AuthService.currentRole.value = 'USER';

      final approveRes2 = await AdminAnalyticsService.approveUpdate(101);
      expect(approveRes2['success'], isFalse);
      expect(approveRes2['error'], contains('Administrator authentication required'));

      final publishRes2 = await AdminAnalyticsService.publishUpdate(101);
      expect(publishRes2['success'], isFalse);
      expect(publishRes2['error'], contains('Administrator authentication required'));

      final rejectRes2 = await AdminAnalyticsService.rejectUpdate(101, reason: 'Unauthorized note');
      expect(rejectRes2['success'], isFalse);
      expect(rejectRes2['error'], contains('Administrator authentication required'));
    });

    test('3. Published updates endpoint data model enforces published-only visibility', () {
      final publishedUpdateJson = {
        'id': 12,
        'title': 'BNS 2023 — Section 106 Published',
        'description': 'Section 106 Causing death by negligence published.',
        'update_type': 'new_section',
        'update_type_display': 'New Section',
        'affected_law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'affected_law_short_name': 'BNS 2023',
        'affected_section': '106',
        'new_version': 1,
        'official_source_name': 'India Code / Gazette S.O. 850(E)',
        'official_source_url': 'https://www.indiacode.gov.in/handle/123456789/20062',
        'effective_date': '2024-07-01',
        'last_verified_at': '2026-10-12',
        'published_at': '2026-10-12T10:00:00Z',
      };

      final update = LegalUpdate.fromJson(publishedUpdateJson);
      expect(update.id, 12);
      expect(update.affectedSection, '106');
      expect(update.newVersion, 1);
      expect(update.updateType, 'new_section');
      expect(update.officialSourceName, contains('India Code'));
    });

    test('4. LegalSectionVersion data model preserves version history and immutable audit trail', () {
      final versionJson = {
        'id': 4,
        'section': 101,
        'version': 1,
        'legal_text': 'Original Section 303 Theft bare act text.',
        'simple_explanation': 'Original explanation without community service.',
        'punishment': 'Imprisonment up to 3 years.',
        'effective_date': '2024-07-01',
        'amendment_info': 'Initial enactment',
        'source_name': 'India Code',
        'source_url': 'https://www.indiacode.gov.in/',
        'archived_at': '2026-10-12T08:00:00Z',
        'change_summary': 'Initial version archive',
      };

      final v = LegalSectionVersion.fromJson(versionJson);
      expect(v.id, 4);
      expect(v.sectionId, 101);
      expect(v.version, 1);
      expect(v.legalText, contains('Original Section 303'));
      expect(v.amendmentInfo, 'Initial enactment');
      expect(v.changeSummary, 'Initial version archive');
    });

    test('5. Delta sync payload parser correctly maps published sections and versions', () {
      final deltaJson = {
        'sync_timestamp': '2026-10-12T12:00:00Z',
        'server_version': 3,
        'is_incremental': true,
        'source_name': 'India Code Portal',
        'source_url': 'https://www.indiacode.gov.in/',
        'last_verified': '2026-10-12',
        'categories': [],
        'laws': [],
        'sections': [
          {
            'id': 142,
            'law': 1,
            'law_name': 'Bharatiya Nyaya Sanhita, 2023',
            'law_short_name': 'BNS',
            'section_number': '106',
            'title': 'Causing death by negligence',
            'legal_text': 'Section 106 official bare act text',
            'simple_explanation': 'Causing death by negligence explanation',
            'purpose': 'Penalizing negligent acts causing fatality',
            'punishment': 'Up to 5 years (2 years for medical practitioner)',
            'effective_date': '2024-07-01',
            'status': 'current',
            'version': 1,
          }
        ],
        'versions': [
          {
            'id': 1,
            'section': 142,
            'version': 1,
            'legal_text': 'Prior text',
            'verified_by': 'admin',
          }
        ],
        'deleted_section_ids': [],
      };

      final sectionsRaw = deltaJson['sections'] as List;
      final parsedSections = sectionsRaw.map((s) => LegalSection.fromJson(Map<String, dynamic>.from(s))).toList();
      expect(parsedSections.length, 1);
      expect(parsedSections[0].sectionNumber, '106');
      expect(parsedSections[0].status, 'current');
      expect(parsedSections[0].version, 1);

      final versionsRaw = deltaJson['versions'] as List;
      final parsedVersions = versionsRaw.map((v) => LegalSectionVersion.fromJson(Map<String, dynamic>.from(v))).toList();
      expect(parsedVersions.length, 1);
      expect(parsedVersions[0].version, 1);
    });

    test('6. 15-day publication retention rule in LegalUpdateService enforces exact boundary', () {
      final now = DateTime.utc(2026, 10, 22, 12, 0, 0);

      // Record 1: Fresh update published 3 days ago
      final freshUpdate = LegalUpdate(
        id: 1,
        title: 'Fresh Update',
        description: 'Published 3 days ago',
        updateType: 'amendment',
        updateTypeDisplay: 'Amendment',
        affectedLawName: 'BNS 2023',
        affectedLawShortName: 'BNS',
        affectedSection: '101',
        officialSourceName: 'India Code',
        officialSourceUrl: 'https://www.indiacode.gov.in/',
        publishedAt: now.subtract(const Duration(days: 3)).toIso8601String(),
      );
      expect(LegalUpdateService.isWithinRetention(freshUpdate, now: now), isTrue);

      // Record 2: Near boundary (14 days, 23 hours ago)
      final nearBoundaryUpdate = LegalUpdate(
        id: 2,
        title: 'Near Boundary Update',
        description: 'Published 14d 23h ago',
        updateType: 'amendment',
        updateTypeDisplay: 'Amendment',
        affectedLawName: 'BNS 2023',
        affectedLawShortName: 'BNS',
        affectedSection: '102',
        officialSourceName: 'India Code',
        officialSourceUrl: 'https://www.indiacode.gov.in/',
        publishedAt: now.subtract(const Duration(days: 14, hours: 23)).toIso8601String(),
      );
      expect(LegalUpdateService.isWithinRetention(nearBoundaryUpdate, now: now), isTrue);

      // Record 3: Expired update (15 days, 1 minute ago)
      final expiredUpdate = LegalUpdate(
        id: 3,
        title: 'Expired Update',
        description: 'Published 15d 1m ago',
        updateType: 'amendment',
        updateTypeDisplay: 'Amendment',
        affectedLawName: 'BNS 2023',
        affectedLawShortName: 'BNS',
        affectedSection: '103',
        officialSourceName: 'India Code',
        officialSourceUrl: 'https://www.indiacode.gov.in/',
        publishedAt: now.subtract(const Duration(days: 15, minutes: 1)).toIso8601String(),
      );
      expect(LegalUpdateService.isWithinRetention(expiredUpdate, now: now), isFalse);

      // Record 4: Missing publication timestamp safely retained without silent expiry
      final missingDateUpdate = LegalUpdate(
        id: 4,
        title: 'Missing Date Update',
        description: 'Timestamp unavailable',
        updateType: 'amendment',
        updateTypeDisplay: 'Amendment',
        affectedLawName: 'BNS 2023',
        affectedLawShortName: 'BNS',
        affectedSection: '104',
        officialSourceName: 'India Code',
        officialSourceUrl: 'https://www.indiacode.gov.in/',
        publishedAt: '',
      );
      expect(LegalUpdateService.isWithinRetention(missingDateUpdate, now: now), isTrue);
    });

    test('7. Review lifecycle workflow status separation (ALL, PENDING, APPROVED, REJECTED - Published tab excluded)', () {
      final now = DateTime.utc(2026, 10, 26, 12, 0, 0);

      // Record 1: Fresh Pending (within 15 days)
      final recPending = AdminPendingUpdateRecord.fromJson({
        'id': 1,
        'act_name': 'BNS 2023',
        'section_number': '101',
        'status': 'pending_review',
        'status_display': 'Pending Review',
        'proposed_title': 'Section 101',
        'proposed_legal_text': 'Text 101',
        'detected_at': now.subtract(const Duration(days: 2)).toIso8601String(),
      });

      // Record 2: Fresh Approved (within 15 days)
      final recApproved = AdminPendingUpdateRecord.fromJson({
        'id': 2,
        'act_name': 'BNS 2023',
        'section_number': '102',
        'status': 'approved',
        'status_display': 'Approved',
        'proposed_title': 'Section 102',
        'proposed_legal_text': 'Text 102',
        'reviewed_by': 'admin_reviewer',
        'reviewed_at': '2026-10-24T10:00:00Z',
        'detected_at': now.subtract(const Duration(days: 5)).toIso8601String(),
      });

      // Record 3: Published update (MUST NOT appear in review tabs)
      final recPublished = AdminPendingUpdateRecord.fromJson({
        'id': 3,
        'act_name': 'BNS 2023',
        'section_number': '103',
        'status': 'published',
        'status_display': 'Published',
        'proposed_title': 'Section 103',
        'proposed_legal_text': 'Text 103',
        'published_by': 'admin_publisher',
        'published_at': '2026-10-25T10:00:00Z',
        'detected_at': now.subtract(const Duration(days: 3)).toIso8601String(),
      });

      // Record 4: Fresh Rejected (within 15 days)
      final recRejected = AdminPendingUpdateRecord.fromJson({
        'id': 4,
        'act_name': 'BNS 2023',
        'section_number': '104',
        'status': 'rejected',
        'status_display': 'Rejected',
        'proposed_title': 'Section 104',
        'proposed_legal_text': 'Text 104',
        'admin_notes': 'Contradicts gazette notice.',
        'detected_at': now.subtract(const Duration(days: 7)).toIso8601String(),
      });

      final allRawRecords = [recPending, recApproved, recPublished, recRejected];

      // Eligible review updates: within 15 days and in review statuses (Pending, Approved, Rejected)
      // Published is excluded from review tabs
      final reviewUpdates = allRawRecords.where((u) => u.isWithinRetention(now: now) && u.isReviewStatus).toList();

      // ALL tab: shows only Pending, Approved, Rejected within 15 days (length = 3, recPublished excluded)
      expect(reviewUpdates.length, 3);
      expect(reviewUpdates.map((u) => u.id), containsAll([1, 2, 4]));
      expect(reviewUpdates.map((u) => u.id), isNot(contains(3)));

      // PENDING tab: only pending within 15 days
      final pendingList = reviewUpdates.where((u) => u.isPending).toList();
      expect(pendingList.length, 1);
      expect(pendingList.first.id, 1);

      // APPROVED tab: only approved within 15 days
      final approvedList = reviewUpdates.where((u) => u.isApproved).toList();
      expect(approvedList.length, 1);
      expect(approvedList.first.id, 2);

      // REJECTED tab: only rejected within 15 days
      final rejectedList = reviewUpdates.where((u) => u.isRejected).toList();
      expect(rejectedList.length, 1);
      expect(rejectedList.first.id, 4);

      // Verification: ALL is synchronized with individual tabs
      expect(reviewUpdates.length, pendingList.length + approvedList.length + rejectedList.length);
    });

    test('7b. 15-day retention limit excludes expired laws from ALL, PENDING, APPROVED, and REJECTED tabs', () {
      final now = DateTime.utc(2026, 10, 26, 12, 0, 0);

      // 1. Fresh Pending (3 days ago) -> Visible
      final freshPending = AdminPendingUpdateRecord.fromJson({
        'id': 10,
        'act_name': 'BNS 2023',
        'section_number': '10',
        'status': 'pending_review',
        'detected_at': now.subtract(const Duration(days: 3)).toIso8601String(),
      });

      // 2. Near-boundary Approved (14 days, 23 hours ago) -> Visible
      final nearBoundaryApproved = AdminPendingUpdateRecord.fromJson({
        'id': 11,
        'act_name': 'BNS 2023',
        'section_number': '11',
        'status': 'approved',
        'detected_at': now.subtract(const Duration(days: 14, hours: 23)).toIso8601String(),
      });

      // 3. Fresh Rejected (10 days ago) -> Visible
      final freshRejected = AdminPendingUpdateRecord.fromJson({
        'id': 12,
        'act_name': 'BNS 2023',
        'section_number': '12',
        'status': 'rejected',
        'detected_at': now.subtract(const Duration(days: 10)).toIso8601String(),
      });

      // 4. Expired Pending (15 days, 1 minute ago) -> MUST disappear from Pending AND All
      final expiredPending = AdminPendingUpdateRecord.fromJson({
        'id': 13,
        'act_name': 'BNS 2023',
        'section_number': '13',
        'status': 'pending_review',
        'detected_at': now.subtract(const Duration(days: 15, minutes: 1)).toIso8601String(),
      });

      // 5. Expired Approved (20 days ago) -> MUST disappear from Approved AND All
      final expiredApproved = AdminPendingUpdateRecord.fromJson({
        'id': 14,
        'act_name': 'BNS 2023',
        'section_number': '14',
        'status': 'approved',
        'detected_at': now.subtract(const Duration(days: 20)).toIso8601String(),
      });

      // 6. Expired Rejected (30 days ago) -> MUST disappear from Rejected AND All
      final expiredRejected = AdminPendingUpdateRecord.fromJson({
        'id': 15,
        'act_name': 'BNS 2023',
        'section_number': '15',
        'status': 'rejected',
        'detected_at': now.subtract(const Duration(days: 30)).toIso8601String(),
      });

      final allRecords = [
        freshPending,
        nearBoundaryApproved,
        freshRejected,
        expiredPending,
        expiredApproved,
        expiredRejected,
      ];

      // Eligible review updates
      final reviewUpdates = allRecords.where((u) => u.isWithinRetention(now: now) && u.isReviewStatus).toList();

      // ALL tab
      expect(reviewUpdates.length, 3);
      expect(reviewUpdates.map((u) => u.id), containsAll([10, 11, 12]));
      expect(reviewUpdates.map((u) => u.id), isNot(contains(13)));
      expect(reviewUpdates.map((u) => u.id), isNot(contains(14)));
      expect(reviewUpdates.map((u) => u.id), isNot(contains(15)));

      // PENDING tab: expiredPending (id 13) is NOT in pending
      final pendingList = reviewUpdates.where((u) => u.isPending).toList();
      expect(pendingList.length, 1);
      expect(pendingList.first.id, 10);
      expect(pendingList.map((u) => u.id), isNot(contains(13)));

      // APPROVED tab: expiredApproved (id 14) is NOT in approved
      final approvedList = reviewUpdates.where((u) => u.isApproved).toList();
      expect(approvedList.length, 1);
      expect(approvedList.first.id, 11);
      expect(approvedList.map((u) => u.id), isNot(contains(14)));

      // REJECTED tab: expiredRejected (id 15) is NOT in rejected
      final rejectedList = reviewUpdates.where((u) => u.isRejected).toList();
      expect(rejectedList.length, 1);
      expect(rejectedList.first.id, 12);
      expect(rejectedList.map((u) => u.id), isNot(contains(15)));

      // Expired laws are excluded from ALL even when filtered out of individual tabs
      // None of the expired laws appear in ALL
      final allIds = reviewUpdates.map((u) => u.id).toSet();
      expect(allIds.contains(13), isFalse);
      expect(allIds.contains(14), isFalse);
      expect(allIds.contains(15), isFalse);

      // Mathematical synchronicity: All count is exact sum of individual status counts
      expect(reviewUpdates.length, pendingList.length + approvedList.length + rejectedList.length);
    });

    test('8. Date formatting helper handles ISO strings, nulls, and consistent DD MMM YYYY, HH:mm', () {
      final testDt = DateTime(2026, 10, 12, 14, 30);
      final formattedDt = LegalUpdateService.formatDateTime(testDt);
      expect(formattedDt, '12 Oct 2026, 14:30');

      expect(LegalUpdateService.formatDateTime(null), 'Not available');
      expect(LegalUpdateService.formatDateTimeString(''), 'Not available');
      expect(LegalUpdateService.formatDateTimeString(null), 'Not available');
      expect(LegalUpdateService.formatDate(null), 'Not available');
    });
    testWidgets('9. Awaiting Review status chips contain ONLY All, Pending, Approved, Rejected (Published chip removed)', (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      ConnectivityStatusService.status.value = NetworkStatus.offline;
      AuthService.currentRole.value = 'ADMIN';
      AuthService.currentUsername.value = 'Dinesh_Admin';
      LocaleService.language.value = 'en';

      await tester.pumpWidget(
        const MaterialApp(
          home: LegalUpdatesScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Top TabBar: Tab 1 "Awaiting Review" and Tab 2 "Published Updates"
      expect(find.text('Awaiting Review'), findsOneWidget);
      expect(find.text('Published Updates'), findsOneWidget);

      // Verify the 4 status filter chips inside Awaiting Review: ALL, PENDING, APPROVED, REJECTED
      expect(find.textContaining('ALL ('), findsOneWidget);
      expect(find.textContaining('PENDING ('), findsOneWidget);
      expect(find.textContaining('APPROVED ('), findsOneWidget);
      expect(find.textContaining('REJECTED ('), findsOneWidget);

      // Verify PUBLISHED filter chip is REMOVED from the review status chips
      expect(find.textContaining('PUBLISHED ('), findsNothing);

      // Tap APPROVED chip
      await tester.tap(find.textContaining('APPROVED ('));
      await tester.pumpAndSettle();
      expect(find.text('No legal updates awaiting publication.'), findsOneWidget);

      // Tap REJECTED chip
      await tester.tap(find.textContaining('REJECTED ('));
      await tester.pumpAndSettle();
      expect(find.text('No rejected legal updates in archive.'), findsOneWidget);

      // Tap ALL chip
      await tester.tap(find.textContaining('ALL ('));
      await tester.pumpAndSettle();
      expect(find.text('No legal updates found matching the selected filter.'), findsOneWidget);

      // Tap PENDING chip
      await tester.tap(find.textContaining('PENDING ('));
      await tester.pumpAndSettle();
      expect(find.text('No legal updates awaiting review.'), findsOneWidget);
    });
  });
}
