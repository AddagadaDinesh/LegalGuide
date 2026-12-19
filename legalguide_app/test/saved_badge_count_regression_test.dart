import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/bookmark_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Canonical valid section IDs in the legal catalog (ID 1 and 9999 are orphaned/non-existent)
  const validSections = {2, 4, 11, 12};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    BookmarkService.resetForTesting();
    BookmarkService.validSectionIdsOverride = validSections;
    AuthService.currentUsername.value = null;
    AuthService.currentRole.value = null;
    AuthService.currentUserId.value = null;
    AuthService.sessionVersion.value = 0;
  });

  tearDown(() async {
    BookmarkService.resetForTesting();
  });

  group('Universal Saved Laws Badge Count & Account Isolation Tests', () {
    test('1. New user with zero saved laws: page is empty and badge is hidden', () async {
      // New user (user_101) with clean storage
      await BookmarkService.initForUser('user_101');

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(0), reason: 'New user with zero saved laws must have badge count 0');

      final savedSections = await BookmarkService.getSavedSections();
      expect(savedSections, isEmpty, reason: 'Saved page must be empty');
    });

    test('2. Existing user with zero valid saved laws: orphaned legacy records do not inflate badge', () async {
      // Existing user (user_202) previously had legacy orphaned record '1' in persistent storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_user_202_v2', ['1']);

      // User logs into the app
      await BookmarkService.initForUser('user_202');

      // The count must be 0 because orphaned section 1 is not in the valid legal catalog
      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(0), reason: 'Orphaned ID 1 must not inflate the badge; count must be 0');

      final savedSections = await BookmarkService.getSavedSections();
      expect(savedSections, isEmpty, reason: 'Saved page must be empty when no valid laws are saved');
    });

    test('3. User with one saved law: badge shows 1 and item is bookmarked', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_user_303_v2', ['1']); // Starts with legacy orphaned 1
      await BookmarkService.initForUser('user_303');

      // User saves Section 2 (BNS Section 103(1))
      await BookmarkService.toggle(2);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(1), reason: 'Exactly 1 valid saved law must produce badge count 1');
      expect(await BookmarkService.isBookmarked(2), isTrue);
    });

    test('4. User with multiple saved laws: badge increments correctly', () async {
      await BookmarkService.initForUser('user_303');
      await BookmarkService.toggle(2);
      expect(await BookmarkService.count(), equals(1));

      // User saves Section 4 (Section 318 Cheating)
      await BookmarkService.toggle(4);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(2), reason: 'Exactly 2 valid saved laws must produce badge count 2');
      expect(await BookmarkService.isBookmarked(2), isTrue);
      expect(await BookmarkService.isBookmarked(4), isTrue);
    });

    test('5. User removes a saved law: badge decrements immediately', () async {
      await BookmarkService.initForUser('user_303');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(2));

      // User removes Section 2
      await BookmarkService.toggle(2);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(1), reason: 'Removing one law must immediately update count to 1');
      expect(await BookmarkService.isBookmarked(2), isFalse);
      expect(await BookmarkService.isBookmarked(4), isTrue);
    });

    test('6. User removes the last saved law: badge returns to 0 and disappears', () async {
      await BookmarkService.initForUser('user_303');
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(1));

      // User removes the final saved section
      await BookmarkService.toggle(4);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(0), reason: 'Removing last law must return 0 so badge disappears');
      expect(await BookmarkService.isBookmarked(4), isFalse);

      final savedSections = await BookmarkService.getSavedSections();
      expect(savedSections, isEmpty);
    });

    test('7. Multiple sample accounts have completely independent saved-law lists', () async {
      // Account Alpha (ID: user_alpha_401) saves sections 2 and 11
      await BookmarkService.initForUser('user_alpha_401');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);
      expect(await BookmarkService.count(), equals(2));

      // Account Beta (ID: user_beta_502) saves section 4
      await BookmarkService.initForUser('user_beta_502');
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(1));

      // Account Gamma (ID: 88) saves section 12
      await BookmarkService.initForUser('88');
      await BookmarkService.toggle(12);
      expect(await BookmarkService.count(), equals(1));

      // Verify physical storage is completely isolated per account
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('lg_saved_user_user_alpha_401_v2'), equals(['2', '11']));
      expect(prefs.getStringList('lg_saved_user_user_beta_502_v2'), equals(['4']));
      expect(prefs.getStringList('lg_saved_user_88_v2'), equals(['12']));
    });

    test('8. User logs out and another user logs in: badge does not leak previous count', () async {
      // 1. Account Alpha is logged in with 2 saved laws
      await BookmarkService.initForUser('user_alpha_401');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);
      expect(await BookmarkService.count(), equals(2));

      // 2. Account Alpha logs out
      await BookmarkService.onUserLoggedOut();
      expect(await BookmarkService.count(), equals(0), reason: 'Logged out state must show 0 saved items');

      // 3. Account Beta logs in with legacy orphaned ID in storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_user_beta_502_v2', ['1']);
      await BookmarkService.initForUser('user_beta_502');

      // Account Beta's badge must be 0 (hidden), completely free of Account Alpha's 2
      final betaBadge = await BookmarkService.count();
      expect(betaBadge, equals(0), reason: 'Account Beta must not inherit Account Alpha count of 2');
    });

    test('9. Switching back and forth restores only the active account saved state', () async {
      // Setup multiple accounts with distinct saved lists
      await BookmarkService.initForUser('user_alpha_401');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);

      await BookmarkService.initForUser('user_beta_502');
      await BookmarkService.toggle(4);

      // Account Beta logs out
      await BookmarkService.onUserLoggedOut();

      // Account Alpha logs back in
      await BookmarkService.initForUser('user_alpha_401');

      expect(await BookmarkService.count(), equals(2));
      expect(await BookmarkService.isBookmarked(2), isTrue);
      expect(await BookmarkService.isBookmarked(11), isTrue);
      expect(await BookmarkService.isBookmarked(4), isFalse, reason: 'Account Beta item must not appear in Account Alpha');

      // Switch back to Account Beta
      await BookmarkService.onUserLoggedOut();
      await BookmarkService.initForUser('user_beta_502');

      expect(await BookmarkService.count(), equals(1));
      expect(await BookmarkService.isBookmarked(4), isTrue);
      expect(await BookmarkService.isBookmarked(2), isFalse);
      expect(await BookmarkService.isBookmarked(11), isFalse);
    });

    test('10. App restart and offline access preserve correct saved counts for all accounts', () async {
      // Account Alpha saves sections 2 and 11
      await BookmarkService.initForUser('user_alpha_401');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);

      // Account Beta saves section 4
      await BookmarkService.initForUser('user_beta_502');
      await BookmarkService.toggle(4);

      // Account Gamma (numeric ID 44) saves section 12
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(12);

      // Simulate app kill / restart: in-memory state is completely cleared
      BookmarkService.resetForTesting();
      BookmarkService.validSectionIdsOverride = validSections;

      // App re-initializes offline for Account Alpha from local persistent storage
      await BookmarkService.initForUser('user_alpha_401');
      expect(await BookmarkService.count(), equals(2));

      // Simulate app restart for Account Beta
      BookmarkService.resetForTesting();
      BookmarkService.validSectionIdsOverride = validSections;
      await BookmarkService.initForUser('user_beta_502');
      expect(await BookmarkService.count(), equals(1));

      // Simulate app restart for Account Gamma
      BookmarkService.resetForTesting();
      BookmarkService.validSectionIdsOverride = validSections;
      await BookmarkService.initForUser('44');
      expect(await BookmarkService.count(), equals(1));
    });

    test('11. Legacy invalid strings, non-existent IDs, and duplicates do not inflate badge', () async {
      final prefs = await SharedPreferences.getInstance();
      // Raw corrupted storage with duplicate '2', orphaned '1', non-existent '9999', and non-integer 'corrupt'
      await prefs.setStringList('lg_saved_user_legacy_test_v2', ['1', '2', '2', 'corrupt', '9999']);

      await BookmarkService.initForUser('legacy_test');

      // Only Section 2 is valid -> badge count must be exactly 1
      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(1), reason: 'Corrupted and duplicate entries must not inflate badge; only valid Section 2 counts');

      // Removing the single valid Section 2 drops count to 0
      await BookmarkService.toggle(2);
      expect(await BookmarkService.count(), equals(0), reason: 'After removing the only valid section, count must drop to 0');
    });
  });
}

