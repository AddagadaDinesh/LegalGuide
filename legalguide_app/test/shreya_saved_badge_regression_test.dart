import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legalguide_app/services/auth_service.dart';
import 'package:legalguide_app/services/bookmark_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Canonical valid section IDs in the legal catalog (ID 1 is orphaned/non-existent)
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

  group('Shreya Saved Badge Count Regression Tests (Scenarios 1 to 9)', () {
    test('1. Shreya has zero saved laws: page is empty and badge is hidden', () async {
      // Shreya (user 44) previously had legacy orphaned record '1' in raw persistent storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_44_v2', ['1']);

      // Shreya logs into the app
      await BookmarkService.initForUser('44');

      // The count must be 0 because orphaned section 1 is not in the valid legal catalog
      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(0), reason: 'Zero saved laws must result in count 0 (badge hidden)');

      final savedSections = await BookmarkService.getSavedSections();
      expect(savedSections, isEmpty, reason: 'Saved page is empty (zero valid saved laws)');
    });

    test('2. Shreya saves one law: page shows one law and badge shows 1', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_44_v2', ['1']); // Starts with legacy orphaned 1
      await BookmarkService.initForUser('44');

      // Shreya saves Section 2 (BNS Section 103(1))
      await BookmarkService.toggle(2);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(1), reason: 'Exactly 1 saved law must produce badge count 1');
      expect(await BookmarkService.isBookmarked(2), isTrue);
    });

    test('3. Shreya saves a second law: badge shows 2', () async {
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(2);
      expect(await BookmarkService.count(), equals(1));

      // Shreya saves Section 4 (Section 318 Cheating)
      await BookmarkService.toggle(4);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(2), reason: 'Exactly 2 saved laws must produce badge count 2');
    });

    test('4. Shreya removes one law: badge returns to 1', () async {
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(2));

      // Shreya removes Section 2
      await BookmarkService.toggle(2);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(1), reason: 'Removing one law must immediately update count to 1');
      expect(await BookmarkService.isBookmarked(2), isFalse);
      expect(await BookmarkService.isBookmarked(4), isTrue);
    });

    test('5. Shreya removes the last law: badge disappears', () async {
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(1));

      // Shreya removes the final saved section
      await BookmarkService.toggle(4);

      final badgeCount = await BookmarkService.count();
      expect(badgeCount, equals(0), reason: 'Removing last law must return 0 so badge disappears');
      expect(await BookmarkService.isBookmarked(4), isFalse);

      final savedSections = await BookmarkService.getSavedSections();
      expect(savedSections, isEmpty);
    });

    test('6. DineshCh and Shreya have independent saved-law lists', () async {
      // DineshCh (user 45) saves sections 2 and 11
      await BookmarkService.initForUser('45');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);
      expect(await BookmarkService.count(), equals(2));

      // Shreya (user 44) saves section 4
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(4);
      expect(await BookmarkService.count(), equals(1));

      // Verify physical storage is completely isolated
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('lg_saved_user_45_v2'), equals(['2', '11']));
      expect(prefs.getStringList('lg_saved_user_44_v2'), equals(['4']));
    });

    test('7. Switching from DineshCh to Shreya does not carry over the previous account badge count', () async {
      // 1. DineshCh is logged in and has 2 saved laws
      await BookmarkService.initForUser('45');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);
      expect(await BookmarkService.count(), equals(2));

      // 2. DineshCh logs out
      await BookmarkService.onUserLoggedOut();
      expect(await BookmarkService.count(), equals(0), reason: 'Logged out state must show 0 saved items');

      // 3. Shreya logs in with legacy orphaned ID in storage
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('lg_saved_user_44_v2', ['1']);
      await BookmarkService.initForUser('44');

      // Shreya's badge must be 0 (hidden), completely free of DineshCh's 2
      final shreyaBadge = await BookmarkService.count();
      expect(shreyaBadge, equals(0), reason: 'Shreya must not inherit DineshCh count of 2');
    });

    test('8. Switching back to DineshCh restores only DineshCh saved state', () async {
      // Setup both accounts with different saved lists
      await BookmarkService.initForUser('45');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);

      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(4);

      // Shreya logs out
      await BookmarkService.onUserLoggedOut();

      // DineshCh logs back in
      await BookmarkService.initForUser('45');

      expect(await BookmarkService.count(), equals(2));
      expect(await BookmarkService.isBookmarked(2), isTrue);
      expect(await BookmarkService.isBookmarked(11), isTrue);
      expect(await BookmarkService.isBookmarked(4), isFalse, reason: 'Shreya item must not appear in DineshCh');
    });

    test('9. App restart and offline mode preserve correct saved counts', () async {
      // 1. DineshCh saves sections 2 and 11
      await BookmarkService.initForUser('45');
      await BookmarkService.toggle(2);
      await BookmarkService.toggle(11);

      // 2. Shreya saves section 4
      await BookmarkService.initForUser('44');
      await BookmarkService.toggle(4);

      // Simulate app kill / restart: in-memory state is completely cleared
      BookmarkService.resetForTesting();
      BookmarkService.validSectionIdsOverride = validSections;

      // App re-initializes offline for DineshCh from local persistent storage
      await BookmarkService.initForUser('45');
      expect(await BookmarkService.count(), equals(2));

      // Simulate app kill / restart for Shreya
      BookmarkService.resetForTesting();
      BookmarkService.validSectionIdsOverride = validSections;

      // Shreya re-initializes offline from local persistent storage
      await BookmarkService.initForUser('44');
      expect(await BookmarkService.count(), equals(1));
    });
  });
}
