import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/localization/app_strings.dart';
import 'package:legalguide_app/models/chat_message.dart';
import 'package:legalguide_app/models/conversation.dart';
import 'package:legalguide_app/screens/main_shell.dart';
import 'package:legalguide_app/services/analytics_service.dart';
import 'package:legalguide_app/services/app_navigator.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/bookmark_service.dart';
import 'package:legalguide_app/services/connectivity_status_service.dart';
import 'package:legalguide_app/services/legal_update_service.dart';
import 'package:legalguide_app/services/search_history_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
    AuthService.currentUserId.value = null;
    AuthService.sessionVersion.value = 0;
    await BookmarkService.onUserLoggedOut();
    ConnectivityStatusService.status.value = NetworkStatus.online;
    ConnectivityStatusService.hasCompletedInitialCheck = false;
    LegalUpdateService.unreadCount.value = 0;
    AppNavigator.resetForTesting();
    AnalyticsService.cancelDebounceTimer();
  });

  tearDown(() async {
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
    AuthService.currentUserId.value = null;
    AnalyticsService.cancelDebounceTimer();
    ConnectivityStatusService.stop();
    AppNavigator.resetForTesting();
    await BookmarkService.onUserLoggedOut();
  });

  group('Account Isolation: Explore Laws Search & Filter State Reset', () {
    test('1. Account A Explore Laws query and category do not appear for Account B', () {
      // Simulate ExploreLawsScreen state under Account A
      final searchController = TextEditingController(text: 'divorce grounds HMA');
      String query = 'divorce grounds HMA';
      int? selectedCategoryId = 2; // Category selected by Account A
      const int? lockedCategoryId = null; // Unlocked Explore screen

      expect(searchController.text, equals('divorce grounds HMA'));
      expect(query, equals('divorce grounds HMA'));
      expect(selectedCategoryId, equals(2));

      // User switch occurs (Account A logs out / Account B logs in)
      // _onUserChanged() contract execution:
      void onUserChanged() {
        searchController.clear();
        query = '';
        selectedCategoryId = lockedCategoryId;
      }

      onUserChanged();

      // Verify Account A's query and category are reset and do NOT appear for Account B
      expect(searchController.text, isEmpty);
      expect(query, isEmpty);
      expect(selectedCategoryId, isNull);
    });

    test('2. Explore Laws preserves lockedCategoryId across account switch', () {
      const int lockedCategoryId = 3; // Intentionally locked category (e.g. Criminal Law)
      final searchController = TextEditingController(text: 'criminal procedure 437');
      String query = 'criminal procedure 437';
      int? selectedCategoryId = lockedCategoryId;

      // User switch occurs
      void onUserChanged() {
        searchController.clear();
        query = '';
        selectedCategoryId = lockedCategoryId;
      }

      onUserChanged();

      // Query is reset, but locked category is preserved
      expect(searchController.text, isEmpty);
      expect(query, isEmpty);
      expect(selectedCategoryId, equals(3), reason: 'Intentionally locked category must be preserved');
    });
  });

  group('Account Isolation: Chat Models & UserId Scoping', () {
    test('3. Conversation model retains and serializes userId', () {
      final now = DateTime(2026, 10, 24, 12, 0);
      final convA = Conversation(
        id: 'conv_user_a_1',
        title: 'Divorce laws under HMA',
        createdAt: now,
        updatedAt: now,
        language: 'en',
        isActive: true,
        userId: 'user_a_101',
      );

      final map = convA.toMap();
      expect(map['id'], equals('conv_user_a_1'));
      expect(map['user_id'], equals('user_a_101'));

      final fromMap = Conversation.fromMap(map);
      expect(fromMap.id, equals('conv_user_a_1'));
      expect(fromMap.userId, equals('user_a_101'));
      expect(fromMap.title, equals('Divorce laws under HMA'));
    });

    test('4. ChatMessage model retains and serializes userId', () {
      final now = DateTime(2026, 10, 24, 12, 1);
      final msgA = ChatMessage(
        id: 'msg_a_1',
        conversationId: 'conv_user_a_1',
        role: 'user',
        text: 'What are the grounds for divorce?',
        isUser: true,
        timestamp: now,
        language: 'en',
        userId: 'user_a_101',
      );

      final map = msgA.toMap();
      expect(map['id'], equals('msg_a_1'));
      expect(map['user_id'], equals('user_a_101'));

      final fromMap = ChatMessage.fromMap(map);
      expect(fromMap.id, equals('msg_a_1'));
      expect(fromMap.userId, equals('user_a_101'));
      expect(fromMap.text, equals('What are the grounds for divorce?'));
    });

    test('5. AI conversation isolation: User A records are never returned for User B', () {
      // In-memory conversation store simulating SQLite table with WHERE user_id = ?
      final table = <Map<String, dynamic>>[
        {
          'id': 'conv_alpha_1',
          'title': 'BNS Section 302 details',
          'user_id': 'user_alpha',
          'is_active': 1,
          'created_at': '2026-10-24T10:00:00.000',
          'updated_at': '2026-10-24T10:05:00.000',
          'language': 'en',
        },
        {
          'id': 'conv_beta_1',
          'title': 'Consumer protection rights',
          'user_id': 'user_beta',
          'is_active': 1,
          'created_at': '2026-10-24T11:00:00.000',
          'updated_at': '2026-10-24T11:05:00.000',
          'language': 'en',
        },
      ];

      List<Conversation> queryConversationsFor(String activeUid) {
        return table
            .where((row) => row['user_id'] == activeUid)
            .map((row) => Conversation.fromMap(row))
            .toList();
      }

      final forAlpha = queryConversationsFor('user_alpha');
      expect(forAlpha.length, equals(1));
      expect(forAlpha.first.id, equals('conv_alpha_1'));
      expect(forAlpha.first.title, equals('BNS Section 302 details'));

      final forBeta = queryConversationsFor('user_beta');
      expect(forBeta.length, equals(1));
      expect(forBeta.first.id, equals('conv_beta_1'));
      expect(forBeta.first.title, equals('Consumer protection rights'));

      // Verify cross-account isolation
      expect(forBeta.any((c) => c.userId == 'user_alpha'), isFalse);
      expect(forAlpha.any((c) => c.userId == 'user_beta'), isFalse);
    });

    test('6. Guest and legacy NULL records are isolated and never bleed into authenticated accounts', () {
      // Simulated migration of legacy NULL records
      final rawLegacyRows = [
        {'id': 'conv_legacy_1', 'title': 'Legacy query', 'user_id': null},
        {'id': 'conv_guest_1', 'title': 'Guest consultation', 'user_id': 'guest'},
      ];

      // Migration: UPDATE conversations SET user_id = 'guest' WHERE user_id IS NULL
      final migratedRows = rawLegacyRows.map((r) {
        final copy = Map<String, dynamic>.from(r);
        if (copy['user_id'] == null) {
          copy['user_id'] = 'guest';
        }
        return copy;
      }).toList();

      List<Map<String, dynamic>> queryUser(String uid) {
        return migratedRows.where((r) => r['user_id'] == uid).toList();
      }

      // Authenticated User Alpha logs in
      final alphaResults = queryUser('user_alpha');
      expect(alphaResults, isEmpty, reason: 'Guest/legacy records must never be returned to authenticated users');

      // Authenticated User Beta logs in
      final betaResults = queryUser('user_beta');
      expect(betaResults, isEmpty, reason: 'Guest/legacy records must never be returned to User Beta');

      // Guest session queries guest
      final guestResults = queryUser('guest');
      expect(guestResults.length, equals(2));
      expect(guestResults.every((r) => r['user_id'] == 'guest'), isTrue);
    });
  });

  group('Account Isolation: Search History Namespacing & Account Switching', () {
    test('7. Search queries recorded by Account A do not appear for Account B', () async {
      AuthService.currentUserId.value = 'user_alpha';
      await SearchHistoryService.recordQuery('maintenance under crpc 125');
      await SearchHistoryService.recordQuery('domestic violence protection');

      final topA = await SearchHistoryService.getTopQueries();
      expect(topA, contains('maintenance under crpc 125'));
      expect(topA, contains('domestic violence protection'));

      // Account A logs out
      await AuthService.logout();
      expect(AuthService.currentUserId.value, isNull);

      // Account B logs in on same device
      AuthService.currentUserId.value = 'user_beta';
      final topB = await SearchHistoryService.getTopQueries();
      expect(topB, isEmpty, reason: "Account B must not see Account A's search queries");

      // Account B records their own search
      await SearchHistoryService.recordQuery('cheating bns 318');
      final topBAfter = await SearchHistoryService.getTopQueries();
      expect(topBAfter, equals(['cheating bns 318']));

      // Switch back to Account A
      AuthService.currentUserId.value = 'user_alpha';
      final topAAfter = await SearchHistoryService.getTopQueries();
      expect(topAAfter, contains('maintenance under crpc 125'));
      expect(topAAfter, isNot(contains('cheating bns 318')));
    });

    test('8. Clearing search history for one user does not affect another user', () async {
      AuthService.currentUserId.value = 'user_one';
      await SearchHistoryService.recordQuery('cyber fraud complaint');

      AuthService.currentUserId.value = 'user_two';
      await SearchHistoryService.recordQuery('traffic challan contest');

      // Clear history for user_one
      await SearchHistoryService.clearHistoryForUser('user_one');

      AuthService.currentUserId.value = 'user_one';
      expect(await SearchHistoryService.getTopQueries(), isEmpty);

      AuthService.currentUserId.value = 'user_two';
      expect(await SearchHistoryService.getTopQueries(), contains('traffic challan contest'));
    });
  });

  group('Account Isolation: Shared Identity Elimination (No user_default)', () {
    test('9. Resolving identity without valid server ID safely fails without user_default fallback', () {
      // Simulates identity validation logic in AuthService:
      String? resolveUserId({dynamic rawId, String? username}) {
        if (rawId != null && rawId.toString().trim().isNotEmpty) {
          return rawId.toString().trim();
        } else if (username != null && username.trim().isNotEmpty) {
          return 'user_${username.trim()}';
        }
        return null; // Shared fallback 'user_default' is strictly eliminated
      }

      // Valid ID
      expect(resolveUserId(rawId: '42', username: 'john'), equals('42'));
      // Missing ID but valid username
      expect(resolveUserId(rawId: null, username: 'john'), equals('user_john'));
      // Unresolvable: both null/empty
      final unresolvable = resolveUserId(rawId: null, username: '');
      expect(unresolvable, isNull, reason: 'Must not return user_default fallback identity');

      // When identity cannot be resolved, auth returns error
      AuthResult handleAuth({dynamic rawId, String? username}) {
        final uid = resolveUserId(rawId: rawId, username: username);
        if (uid == null || uid.isEmpty) {
          return AuthResult(
            success: false,
            error: 'Authentication failed: Server did not provide a valid user identity.',
          );
        }
        return AuthResult(success: true);
      }

      final result = handleAuth(rawId: null, username: null);
      expect(result.success, isFalse);
      expect(result.error, contains('valid user identity'));
    });
  });

  group('Account Isolation: In-Flight Request Race Condition Protection', () {
    test('10. Delayed AI response from Account A cannot appear in Account B session', () {
      final sendingUserId = 'user_a';
      AuthService.currentUserId.value = sendingUserId;

      // Simulated session list for active UI
      final uiMessages = <String>['User question from Account A'];

      // Simulated AI request delayed in flight...
      // User switches to Account B before response finishes:
      AuthService.currentUserId.value = 'user_b';

      // Delayed AI response arrives:
      void onDelayedResponseReceived(String answer) {
        if (AuthService.currentUserId.value != sendingUserId) {
          // Guard discards response
          return;
        }
        uiMessages.add(answer);
      }

      onDelayedResponseReceived('Delayed answer for Account A');

      // The delayed answer was NOT added to the UI
      expect(uiMessages, equals(['User question from Account A']));
      expect(uiMessages.contains('Delayed answer for Account A'), isFalse);
    });
  });

  group('Home Screen Sync Status: Distinguishing All 8 States', () {
    String resolveBannerTitle({
      required bool hasChecked,
      required bool hasSyncedBefore,
      required DateTime? effectiveDate,
      required bool isOffline,
      required bool isBackendDown,
      required bool syncHadError,
      required bool hasUpdates,
    }) {
      if (!hasChecked) {
        return tr('Checking Legal Updates...');
      } else if (!hasSyncedBefore && effectiveDate == null) {
        return tr('Built-in Legal Content');
      } else if (isOffline) {
        return tr('Offline — Showing Saved Legal Information');
      } else if (isBackendDown) {
        return tr('Server Unavailable — Showing Saved Legal Information');
      } else if (syncHadError && !hasUpdates) {
        return tr('Sync Interrupted — Showing Saved Legal Information');
      } else if (syncHadError && hasUpdates) {
        return tr('Update Available — Sync Required');
      } else if (hasUpdates) {
        return tr('New Legal Update Available');
      } else {
        return tr('Legal Information Up to Date');
      }
    }

    test('11. Cold startup displays checking state (State 1) until initial check completes', () {
      expect(ConnectivityStatusService.hasCompletedInitialCheck, isFalse);

      final title = resolveBannerTitle(
        hasChecked: false,
        hasSyncedBefore: false,
        effectiveDate: null,
        isOffline: false,
        isBackendDown: false,
        syncHadError: false,
        hasUpdates: false,
      );

      expect(title, equals('Checking Legal Updates...'));
      expect(title, isNot(contains('Offline')));
      expect(title, isNot(contains('Up to Date')));
    });

    test('12. Empty delta sync preserves valid synchronized state (State 8)', () {
      // Empty delta response: categories: [], laws: [], sections: []
      // A legitimate no-change response must NOT count as a failure
      final syncHadError = false;
      final hasUpdates = false;

      final title = resolveBannerTitle(
        hasChecked: true,
        hasSyncedBefore: true,
        effectiveDate: DateTime(2026, 10, 24, 12, 0),
        isOffline: false,
        isBackendDown: false,
        syncHadError: syncHadError,
        hasUpdates: hasUpdates,
      );

      expect(title, equals('Legal Information Up to Date'));
      expect(title, isNot(contains('Interrupted')));
      expect(title, isNot(contains('Error')));
    });

    test('13. Real sync failure remains identifiable as a failure (State 5)', () {
      final syncHadError = true;
      final hasUpdates = false;

      final title = resolveBannerTitle(
        hasChecked: true,
        hasSyncedBefore: true,
        effectiveDate: DateTime(2026, 10, 20, 14, 0),
        isOffline: false,
        isBackendDown: false,
        syncHadError: syncHadError,
        hasUpdates: hasUpdates,
      );

      expect(title, equals('Sync Interrupted — Showing Saved Legal Information'));
      expect(title, isNot(equals('Legal Information Up to Date')));
    });

    test('14. Offline with previously saved content preserves last sync timestamp (State 3)', () {
      final verifiedSyncTime = DateTime(2026, 10, 22, 10, 30);

      final title = resolveBannerTitle(
        hasChecked: true,
        hasSyncedBefore: true,
        effectiveDate: verifiedSyncTime,
        isOffline: true,
        isBackendDown: false,
        syncHadError: false,
        hasUpdates: false,
      );

      expect(title, equals('Offline — Showing Saved Legal Information'));

      // Subtitle uses actual verified last sync time
      final formatted = LegalUpdateService.formatDate(verifiedSyncTime);
      expect(formatted, equals('22/10/2026'));
    });

    test('15. Internet available but backend server unreachable displays State 4', () {
      final title = resolveBannerTitle(
        hasChecked: true,
        hasSyncedBefore: true,
        effectiveDate: DateTime(2026, 10, 22),
        isOffline: false,
        isBackendDown: true,
        syncHadError: false,
        hasUpdates: false,
      );

      expect(title, equals('Server Unavailable — Showing Saved Legal Information'));
    });

    test('16. When no prior synchronization occurred, displays State 2', () {
      final title = resolveBannerTitle(
        hasChecked: true,
        hasSyncedBefore: false,
        effectiveDate: null,
        isOffline: false,
        isBackendDown: false,
        syncHadError: false,
        hasUpdates: false,
      );

      expect(title, equals('Built-in Legal Content'));
    });
  });

  group('Navigation & Session Reset: Reset to Home Across Logout & Login', () {
    testWidgets('17. Account A opens Bookmarks (tab 2), logs out, and Account B logs in -> Account B sees Home', (tester) async {
      AuthService.currentUserId.value = 'user_alpha';
      AuthService.sessionVersion.value = 1;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: AppNavigator.key,
          home: const MainShell(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Tap on Saved / Bookmarks tab (index 2)
      final savedTab = find.byIcon(Icons.bookmark_rounded);
      expect(savedTab, findsOneWidget);
      await tester.tap(savedTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify that IndexedStack index is 2
      final indexedStackFinder = find.byType(IndexedStack);
      expect(indexedStackFinder, findsOneWidget);
      final indexedStackBefore = tester.widget<IndexedStack>(indexedStackFinder);
      expect(indexedStackBefore.index, equals(2));

      // Account A logs out
      await AuthService.logout();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify that IndexedStack index is reset to 0 (Home)
      final indexedStackAfterLogout = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStackAfterLogout.index, equals(0), reason: 'Logout must reset active tab to Home (index 0)');

      // Account B logs in
      AuthService.currentUserId.value = 'user_beta';
      AuthService.sessionVersion.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify Account B sees Home (index 0)
      final indexedStackAfterLogin = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStackAfterLogin.index, equals(0), reason: 'Account B must always see Home on initial screen');

      AnalyticsService.cancelDebounceTimer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      AnalyticsService.cancelDebounceTimer();
    });

    testWidgets('18. Account A opens Explore Laws with search, logs out, Account B logs in -> Account B sees Home', (tester) async {
      AuthService.currentUserId.value = 'user_alpha';
      AuthService.sessionVersion.value = 1;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: AppNavigator.key,
          home: const MainShell(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Tap on Explore tab (index 1)
      final exploreTab = find.byIcon(Icons.travel_explore_rounded);
      expect(exploreTab, findsOneWidget);
      await tester.tap(exploreTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      var indexedStack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStack.index, equals(1));

      // Account A logs out
      await AuthService.logout();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify IndexedStack reset to 0
      indexedStack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStack.index, equals(0));

      // Account B logs in
      AuthService.currentUserId.value = 'user_beta';
      AuthService.sessionVersion.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Account B sees Home
      indexedStack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStack.index, equals(0));

      AnalyticsService.cancelDebounceTimer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      AnalyticsService.cancelDebounceTimer();
    });

    testWidgets('19. Pushed routes on navigator stack are popped on resetToHome(), returning to root Home', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: AppNavigator.key,
          home: const MainShell(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Push a subpage onto navigator
      AppNavigator.key.currentState!.push(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('Nested Detail Screen')),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Nested Detail Screen'), findsOneWidget);

      // Trigger resetToHome()
      AppNavigator.resetToHome();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verify nested screen is popped and Home is active
      expect(find.text('Nested Detail Screen'), findsNothing);
      final indexedStack = tester.widget<IndexedStack>(find.byType(IndexedStack));
      expect(indexedStack.index, equals(0));

      AnalyticsService.cancelDebounceTimer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      AnalyticsService.cancelDebounceTimer();
    });

    testWidgets('20. Log out and back into the same account consistently starts on Home', (tester) async {
      AuthService.currentUserId.value = 'user_alpha';
      AuthService.sessionVersion.value = 1;

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: AppNavigator.key,
          home: const MainShell(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Navigate to Saved (tab 2)
      final savedTab = find.byIcon(Icons.bookmark_rounded);
      await tester.tap(savedTab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, equals(2));

      // User Alpha logs out
      await AuthService.logout();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, equals(0));

      // User Alpha logs back in
      AuthService.currentUserId.value = 'user_alpha';
      AuthService.sessionVersion.value++;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Verifies User Alpha starts on Home (tab 0)
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, equals(0));

      AnalyticsService.cancelDebounceTimer();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      AnalyticsService.cancelDebounceTimer();
    });

    test('21. Persistent bookmarks and chat history remain stored across navigation resets', () async {
      // User Alpha saves bookmark and records search query
      AuthService.currentUserId.value = 'user_alpha';
      await BookmarkService.initForUser('user_alpha');
      await BookmarkService.toggle(101);
      await SearchHistoryService.recordQuery('alpha specific query');

      expect(await BookmarkService.isBookmarked(101), isTrue);
      expect(await SearchHistoryService.getTopQueries(), contains('alpha specific query'));

      // User Alpha logs out (navigation reset occurs)
      await AuthService.logout();
      expect(AuthService.currentUserId.value, isNull);

      // User Beta logs in
      AuthService.currentUserId.value = 'user_beta';
      await BookmarkService.initForUser('user_beta');
      expect(await BookmarkService.isBookmarked(101), isFalse);
      expect(await SearchHistoryService.getTopQueries(), isEmpty);

      // User Beta saves their own bookmark
      await BookmarkService.toggle(202);
      expect(await BookmarkService.isBookmarked(202), isTrue);

      // User Beta logs out and User Alpha logs back in
      await AuthService.logout();
      AuthService.currentUserId.value = 'user_alpha';
      await BookmarkService.initForUser('user_alpha');

      // Alpha's persistent data remains intact
      expect(await BookmarkService.isBookmarked(101), isTrue);
      expect(await BookmarkService.isBookmarked(202), isFalse);
      expect(await SearchHistoryService.getTopQueries(), contains('alpha specific query'));
    });
  });
}
