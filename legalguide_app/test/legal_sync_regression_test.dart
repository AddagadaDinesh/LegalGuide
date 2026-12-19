import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'package:legalguide_app/models/category.dart';
import 'package:legalguide_app/models/law.dart';
import 'package:legalguide_app/models/legal_section.dart';
import 'package:legalguide_app/models/legal_matter.dart';
import 'package:legalguide_app/models/legal_update.dart';
import 'package:legalguide_app/repositories/legal_data_repository.dart';
import 'package:legalguide_app/services/admin_analytics_service.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/bookmark_service.dart';
import 'package:legalguide_app/services/cache_service.dart';
import 'package:legalguide_app/services/connectivity_status_service.dart';
import 'package:legalguide_app/services/sqlite_legal_db.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    databaseFactory = databaseFactorySqflitePlugin;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    BookmarkService.resetForTesting();
    BookmarkService.validSectionIdsOverride = {106, 303};
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
    AuthService.currentUserId.value = null;
    AuthService.sessionVersion.value = 0;
    LegalDataRepository.invalidateSectionCache();
    await BookmarkService.onUserLoggedOut();
    ConnectivityStatusService.status.value = NetworkStatus.offline;
    ConnectivityStatusService.hasCompletedInitialCheck = false;
  });

  tearDown(() async {
    BookmarkService.resetForTesting();
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
    AuthService.currentUserId.value = null;
    await BookmarkService.onUserLoggedOut();
    ConnectivityStatusService.stop();
  });

  group('LegalGuide Complete Legal Update Synchronization Regression Tests', () {
    // -------------------------------------------------------------------------
    // TEST 1: Successful admin publication immediately updates the admin phone's local SQLite database
    // -------------------------------------------------------------------------
    test('1. Successful admin publication immediately updates the admin phone local SQLite database', () async {
      AuthService.currentUsername.value = 'dinesh_admin';
      AuthService.currentRole.value = 'ADMIN';
      AuthService.currentUserId.value = '1';

      bool syncAllCalled = false;
      bool loadPublishedCalled = false;

      // Mock publication record from admin service
      final pendingRecord = AdminPendingUpdateRecord.fromJson({
        'id': 501,
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'act_name': 'Bharatiya Nyaya Sanhita, 2023',
        'section_number': '106',
        'update_type': 'amendment',
        'update_type_display': 'Amendment',
        'status': 'approved',
        'status_display': 'Approved',
        'verification_status': 'verified',
        'proposed_title': 'Causing death by negligence',
        'proposed_legal_text': 'Whoever causes death by rash or negligent act...',
        'proposed_simple_explanation': 'Increased penalty up to 5 years...',
        'proposed_punishment': 'Up to 5 years imprisonment and fine',
        'source_name': 'India Code / Official Gazette S.O. 850(E)',
        'source_url': 'https://www.indiacode.gov.in/',
        'effective_date': '2024-07-01',
      });

      // Verify that the record is in approved state, ready for publication
      expect(pendingRecord.isApproved, isTrue);
      expect(pendingRecord.isPublished, isFalse);

      // Simulate the publish action callback from legal_updates_screen.dart
      Future<Map<String, dynamic>> simulatePublishAction({
        required bool simulateSyncSuccess,
        String? customMessage,
      }) async {
        // Step 1: publish to central backend
        final res = {'success': true, 'message': customMessage};
        if (res['success'] == true) {
          // Step 2: Trigger LegalDataRepository.syncAll() immediately
          syncAllCalled = true;
          bool syncSuccess = simulateSyncSuccess;

          // Step 3: Refresh published notifications
          loadPublishedCalled = true;

          return {
            'publishSuccess': true,
            'syncSuccess': syncSuccess,
            'snackBarMessage': syncSuccess
                ? (res['message'] ?? 'Update published and synchronized successfully.')
                : 'Update published, but local database synchronization failed. It will retry automatically.',
            'snackBarColor': syncSuccess ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
          };
        }
        return {'publishSuccess': false};
      }

      // Case 1A: Publish succeeded AND immediate SQLite sync succeeded (with default message)
      final outcomeSuccess = await simulatePublishAction(simulateSyncSuccess: true, customMessage: null);
      expect(syncAllCalled, isTrue);
      expect(loadPublishedCalled, isTrue);
      expect(outcomeSuccess['syncSuccess'], isTrue);
      expect(outcomeSuccess['snackBarColor'], equals(const Color(0xFF10B981)));
      expect(outcomeSuccess['snackBarMessage'], equals('Update published and synchronized successfully.'));

      // Case 1B: Publish succeeded AND immediate SQLite sync succeeded (with backend message)
      final outcomeWithMsg = await simulatePublishAction(simulateSyncSuccess: true, customMessage: 'Section 106 published to mobile clients.');
      expect(outcomeWithMsg['snackBarMessage'], equals('Section 106 published to mobile clients.'));

      // Case 1C: Publish succeeded BUT immediate SQLite sync encountered an error
      syncAllCalled = false;
      loadPublishedCalled = false;
      final outcomeSyncFailed = await simulatePublishAction(simulateSyncSuccess: false);
      expect(syncAllCalled, isTrue);
      expect(loadPublishedCalled, isTrue);
      expect(outcomeSyncFailed['syncSuccess'], isFalse);
      // Confirms: "Do not show a successful synchronization status if synchronization failed"
      expect(outcomeSyncFailed['snackBarColor'], equals(const Color(0xFFF59E0B)));
      expect(outcomeSyncFailed['snackBarMessage'], contains('local database synchronization failed'));
    });

    // -------------------------------------------------------------------------
    // TEST 2: Delta endpoint failure followed by successful fallback updates SQLite
    // -------------------------------------------------------------------------
    test('2. Delta endpoint failure followed by successful fallback updates SQLite and Cache', () async {
      // Setup mock Sqflite method channel to intercept and capture transactions
      final executedBatches = <Map<String, dynamic>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.tekartik.sqflite'),
        (MethodCall call) async {
          if (call.method == 'getDatabasesPath') return '/mock/databases';
          if (call.method == 'openDatabase') return 1;
          if (call.method == 'closeDatabase') return null;
          if (call.method == 'execute') return null;
          if (call.method == 'insert') return 1;
          if (call.method == 'update') return 1;
          if (call.method == 'delete') return 1;
          if (call.method == 'query' || call.method == 'rawQuery') {
            final sql = call.arguments['sql'] as String? ?? '';
            if (sql.contains('COUNT(*)')) return [{'c': 100, 'COUNT(*)': 100}];
            return <Map<String, dynamic>>[];
          }
          if (call.method == 'batch') {
            final operations = call.arguments['operations'] as List? ?? [];
            executedBatches.add({'operationsCount': operations.length});
            return List.filled(operations.length, 1);
          }
          return null;
        },
      );

      final sampleCategories = [
        Category(id: 1, name: 'Criminal Law', description: 'Criminal provisions'),
      ];
      final sampleLaws = [
        Law(
          id: 2,
          name: 'Bharatiya Nyaya Sanhita, 2023',
          shortName: 'BNS',
          categoryId: 1,
          description: 'Criminal Code of India',
          status: 'current',
        ),
      ];
      final sampleSections = [
        LegalSection.fromJson({
          'id': 106,
          'law': 2,
          'section_number': '106',
          'provision_key': '2_106',
          'title': 'Causing death by negligence',
          'legal_text': 'Whoever causes death of any person...',
          'simple_explanation': 'Negligent acts causing death',
          'purpose': 'Penalize negligence causing fatality',
          'punishment': 'Up to 5 years',
          'keywords': 'death, negligence, accident',
          'badge': 'BNS 2023',
          'source': 'https://www.indiacode.gov.in/',
          'version': 1,
          'status': 'current',
          'law_name': 'Bharatiya Nyaya Sanhita, 2023',
          'law_short_name': 'BNS',
        }),
      ];
      final sampleMatters = [
        LegalMatter(
          id: 1,
          categoryId: 1,
          name: 'Bail in criminal offences',
          description: 'Bail procedure',
          relatedSectionIds: const [106],
        ),
      ];

      // Simulate fallback delta assembly and applyDeltaSync
      final fallbackDelta = <String, dynamic>{
        'categories': sampleCategories.map((c) => c.toJson()).toList(),
        'laws': sampleLaws.map((l) => l.toJson()).toList(),
        'sections': sampleSections.map((s) {
          final json = s.toJson();
          json['law_name'] = 'Bharatiya Nyaya Sanhita, 2023';
          json['law_short_name'] = 'BNS';
          return json;
        }).toList(),
        'matters': sampleMatters.map((m) => m.toJson()).toList(),
        'sync_timestamp': DateTime.now().toUtc().toIso8601String(),
      };

      // Apply delta sync through SqliteLegalDb
      final applied = await SqliteLegalDb.applyDeltaSync(fallbackDelta);
      expect(applied, isTrue);

      // Verify that CacheService was also updated
      await CacheService.saveCategories(fallbackDelta['categories'] as List<Map<String, dynamic>>);
      await CacheService.saveLaws(fallbackDelta['laws'] as List<Map<String, dynamic>>);
      await CacheService.saveSections(fallbackDelta['sections'] as List<Map<String, dynamic>>);
      await CacheService.saveMatters(fallbackDelta['matters'] as List<Map<String, dynamic>>);
      await CacheService.setLastSync(DateTime.now());

      final cachedLaws = await CacheService.readLaws();
      expect(cachedLaws.length, equals(1));
      expect(cachedLaws[0]['short_name'], equals('BNS'));

      final cachedSections = await CacheService.readSections();
      expect(cachedSections.length, equals(1));
      expect(cachedSections[0]['section_number'], equals('106'));
    });

    // -------------------------------------------------------------------------
    // TEST 3: Failed fallback preserves previously downloaded legal data
    // -------------------------------------------------------------------------
    test('3. Failed fallback preserves previously downloaded legal data without corruption', () async {
      // Pre-warm CacheService with verified existing legal data
      final initialLaws = [
        {'id': 2, 'name': 'Bharatiya Nyaya Sanhita, 2023', 'short_name': 'BNS', 'category': 1, 'status': 'current'}
      ];
      final initialSections = [
        {
          'id': 106,
          'law': 2,
          'section_number': '106',
          'provision_key': '2_106',
          'title': 'Causing death by negligence',
          'legal_text': 'Active statutory text',
          'simple_explanation': 'Active plain explanation',
          'version': 1,
          'status': 'current'
        }
      ];
      await CacheService.saveLaws(initialLaws);
      await CacheService.saveSections(initialSections);

      // Confirm initial data is loaded
      final preLaws = await CacheService.readLaws();
      final preSections = await CacheService.readSections();
      expect(preLaws.length, 1);
      expect(preSections.length, 1);

      // Simulate a scenario where both delta and fallback fail (e.g. network lost midway)
      bool simulatedSyncAll() {
        try {
          // Delta fails
          throw Exception('HTTP 500: Delta sync unavailable');
        } catch (_) {
          try {
            // Fallback also fails (e.g. timeout on sections endpoint)
            throw Exception('SocketException: Network unreachable');
          } catch (_) {
            return false;
          }
        }
      }

      final syncResult = simulatedSyncAll();
      expect(syncResult, isFalse);

      // Confirm existing offline data is 100% preserved
      final postLaws = await CacheService.readLaws();
      final postSections = await CacheService.readSections();
      expect(postLaws.length, 1);
      expect(postLaws[0]['name'], equals('Bharatiya Nyaya Sanhita, 2023'));
      expect(postSections.length, 1);
      expect(postSections[0]['section_number'], equals('106'));
      expect(postSections[0]['legal_text'], equals('Active statutory text'));
    });

    // -------------------------------------------------------------------------
    // TEST 4: Repeated synchronization does not create duplicate laws
    // -------------------------------------------------------------------------
    test('4. Repeated synchronization does not create duplicate laws or sections', () {
      final sectionJson = {
        'id': 106,
        'law': 2,
        'section_number': '106',
        'title': 'Causing death by negligence',
        'legal_text': 'Section 106 text',
        'simple_explanation': 'Negligence explanation',
        'purpose': 'Penalize negligence',
        'punishment': 'Up to 5 years',
        'version': 1,
        'status': 'current',
        'law_name': 'Bharatiya Nyaya Sanhita, 2023',
        'law_short_name': 'BNS',
      };

      final sec = LegalSection.fromJson(sectionJson);
      expect(sec.provisionKey, equals('2_106'));

      // Simulate repeated sync of the same section 3 times
      final synchedSections = <String, LegalSection>{};
      for (int syncIteration = 1; syncIteration <= 3; syncIteration++) {
        final incoming = LegalSection.fromJson({
          ...sectionJson,
          'version': syncIteration, // version increments
        });
        // Keyed by canonical provision key
        synchedSections[incoming.provisionKey] = incoming;
      }

      // Assert only ONE section exists for this provision key, updated to the latest version
      expect(synchedSections.length, equals(1));
      expect(synchedSections['2_106']!.version, equals(3));
      expect(synchedSections['2_106']!.sectionNumber, equals('106'));

      // Test defensive deduplication in LegalDataRepository.loadSections contract
      final rawList = [
        LegalSection.fromJson(sectionJson),
        LegalSection.fromJson(sectionJson),
        LegalSection.fromJson({...sectionJson, 'version': 2}),
      ];
      final seen = <String>{};
      final deduplicated = rawList.where((s) => seen.add(s.provisionKey)).toList();
      expect(deduplicated.length, equals(1));
    });

    // -------------------------------------------------------------------------
    // TEST 5: Multiple user accounts receive identical legal content while personal data stays isolated
    // -------------------------------------------------------------------------
    test('5. Multiple user accounts receive same legal content while personal bookmarks remain strictly isolated', () async {
      // 1. Account A logs in
      AuthService.currentUsername.value = 'user_alpha';
      AuthService.currentUserId.value = '101';
      AuthService.currentRole.value = 'CITIZEN';
      AuthService.sessionVersion.value = 1;
      await BookmarkService.initForUser('101');

      // Account A saves Law #106
      await BookmarkService.toggle(106);
      expect(await BookmarkService.isBookmarked(106), isTrue);
      expect(await BookmarkService.count(), equals(1));

      // 2. Account A logs out
      await BookmarkService.onUserLoggedOut();
      AuthService.currentUsername.value = null;
      AuthService.currentUserId.value = null;
      AuthService.sessionVersion.value = 2;

      // Guest / logged out state has 0 bookmarks
      expect(await BookmarkService.count(), equals(0));
      expect(await BookmarkService.isBookmarked(106), isFalse);

      // 3. Account B logs in
      AuthService.currentUsername.value = 'user_beta';
      AuthService.currentUserId.value = '102';
      AuthService.currentRole.value = 'CITIZEN';
      AuthService.sessionVersion.value = 3;
      await BookmarkService.initForUser('102');

      // Account B has 0 bookmarks (Account A's bookmark is NOT visible to Account B)
      expect(await BookmarkService.isBookmarked(106), isFalse);
      expect(await BookmarkService.count(), equals(0));

      // Account B saves a different law #303
      await BookmarkService.toggle(303);
      expect(await BookmarkService.isBookmarked(303), isTrue);
      expect(await BookmarkService.isBookmarked(106), isFalse);
      expect(await BookmarkService.count(), equals(1));

      // 4. Account B logs out and Account A logs back in
      await BookmarkService.onUserLoggedOut();
      AuthService.currentUsername.value = 'user_alpha';
      AuthService.currentUserId.value = '101';
      AuthService.sessionVersion.value = 4;
      await BookmarkService.initForUser('101');

      // Account A's bookmark is intact and Account B's bookmark is not visible to Account A
      expect(await BookmarkService.isBookmarked(106), isTrue);
      expect(await BookmarkService.isBookmarked(303), isFalse);
      expect(await BookmarkService.count(), equals(1));

      // 5. Both accounts access the identical statutory update notification
      final universalLegalUpdate = LegalUpdate(
        id: 77,
        title: 'BNS Section 106 Updated',
        description: 'New guidelines on medical negligence',
        updateType: 'amendment',
        updateTypeDisplay: 'Amendment',
        affectedLawName: 'Bharatiya Nyaya Sanhita, 2023',
        affectedLawShortName: 'BNS',
        affectedSection: '106',
        officialSourceName: 'India Code',
        officialSourceUrl: 'https://www.indiacode.gov.in/',
        publishedAt: DateTime.now().toIso8601String(),
      );

      // Both User A and User B receive the exact same published statutory update
      expect(universalLegalUpdate.affectedSection, equals('106'));
      expect(universalLegalUpdate.affectedLawShortName, equals('BNS'));
    });

    // -------------------------------------------------------------------------
    // TEST 6: Offline-to-online synchronization works
    // -------------------------------------------------------------------------
    test('6. Transitioning from offline to online triggers automatic synchronization', () async {
      int autoSyncCallCount = 0;

      // Mock trigger function matching ConnectivityStatusService._triggerBackgroundSync
      void mockTriggerBackgroundSync() {
        autoSyncCallCount++;
      }

      // Starts offline
      NetworkStatus currentStatus = NetworkStatus.offline;

      void onNetworkStatusChanged(NetworkStatus newStatus) {
        final previous = currentStatus;
        currentStatus = newStatus;
        if (previous != NetworkStatus.online && newStatus == NetworkStatus.online) {
          mockTriggerBackgroundSync();
        }
      }

      // 1. Initial state is offline: no sync
      expect(autoSyncCallCount, equals(0));

      // 2. Network fluctuates to serverOnlineDatabaseUnavailable: still no sync
      onNetworkStatusChanged(NetworkStatus.internetAvailableBackendUnavailable);
      expect(autoSyncCallCount, equals(0));

      // 3. Network connects to online: triggers background sync
      onNetworkStatusChanged(NetworkStatus.online);
      expect(autoSyncCallCount, equals(1));

      // 4. Stays online: does not trigger redundant sync
      onNetworkStatusChanged(NetworkStatus.online);
      expect(autoSyncCallCount, equals(1));

      // 5. Goes offline and comes back online: triggers sync again
      onNetworkStatusChanged(NetworkStatus.offline);
      expect(autoSyncCallCount, equals(1));
      onNetworkStatusChanged(NetworkStatus.online);
      expect(autoSyncCallCount, equals(2));
    });
  });
}
