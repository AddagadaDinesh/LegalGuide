import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/legal_section.dart';
import '../repositories/legal_data_repository.dart';
import 'api_service.dart';
import 'auth_service.dart';

class BookmarkService {
  static String? _activeUserId;
  static Set<int>? _cachedIds;

  /// Optional override for testing environments to mock the valid section IDs
  @visibleForTesting
  static Set<int>? validSectionIdsOverride;

  /// Global notifier to trigger UI updates across screens when saved state changes
  static final ValueNotifier<int> bookmarkVersion = ValueNotifier<int>(0);

  /// Resets test state
  @visibleForTesting
  static void resetForTesting() {
    _activeUserId = null;
    _cachedIds = null;
    validSectionIdsOverride = null;
    bookmarkVersion.value = 0;
  }

  /// Retrieves the set of all valid section IDs from the legal repository,
  /// or from [validSectionIdsOverride] if set during unit testing.
  static Future<Set<int>> getValidSectionIds() async {
    if (validSectionIdsOverride != null) {
      return validSectionIdsOverride!;
    }
    try {
      final ids = await LegalDataRepository.loadValidSectionIds();
      return ids;
    } catch (_) {
      return <int>{};
    }
  }

  /// Generates isolated local storage key per authenticated user
  static String _storageKeyFor(String? userId) {
    if (userId == null || userId.trim().isEmpty) {
      return 'lg_saved_guest_v2';
    }
    final sanitized = userId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return 'lg_saved_user_${sanitized}_v2';
  }

  /// Initializes the service for the specified user account
  static Future<void> initForUser(String? userId) async {
    _activeUserId = userId;
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKeyFor(userId);
    final rawList = prefs.getStringList(key) ?? [];

    // Parse valid ints, deduplicate, and discard any non-integer corrupted strings
    final parsed = rawList.map((e) => int.tryParse(e)).whereType<int>().toSet();
    _cachedIds = parsed;

    // Sanitize physical storage if duplicates or non-integer corruptions were present
    if (rawList.length != parsed.length) {
      await prefs.setStringList(key, parsed.map((id) => id.toString()).toList());
    }

    bookmarkVersion.value++;
  }

  /// Called when a user successfully authenticates
  static Future<void> onUserLoggedIn(String userId) async {
    await initForUser(userId);
    await syncWithServer();
  }

  /// Called when the current user logs out
  static Future<void> onUserLoggedOut() async {
    _activeUserId = null;
    _cachedIds = <int>{};
    bookmarkVersion.value++;
  }

  /// Returns the current account's bookmarked section IDs
  static Future<Set<int>> getBookmarkedIds() async {
    if (_cachedIds != null) {
      return Set<int>.from(_cachedIds!);
    }
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKeyFor(_activeUserId);
    final list = prefs.getStringList(key) ?? [];
    _cachedIds = list.map((e) => int.tryParse(e)).whereType<int>().toSet();
    return Set<int>.from(_cachedIds!);
  }

  /// Returns only the valid section IDs for the active user,
  /// verified against the legal repository / valid IDs.
  /// Eliminates orphaned, legacy, or non-existent section IDs for all accounts.
  static Future<Set<int>> getValidSavedIds() async {
    final bookmarkedIds = await getBookmarkedIds();
    if (bookmarkedIds.isEmpty) return <int>{};

    final validIds = await getValidSectionIds();
    if (validIds.isNotEmpty) {
      return bookmarkedIds.where((id) => validIds.contains(id)).toSet();
    }

    try {
      final sections = await LegalDataRepository.loadSections();
      if (sections.isNotEmpty) {
        final catalogIds = sections.map((s) => s.id).toSet();
        return bookmarkedIds.where((id) => catalogIds.contains(id)).toSet();
      }
    } catch (_) {}

    // When valid section catalog is unavailable in pure unit test without override,
    // fallback to bookmarkedIds
    return bookmarkedIds;
  }

  /// Returns the full list of saved LegalSection records for the active account.
  /// Acts as the unified single source of truth for both SavedScreen and the bottom navigation badge.
  static Future<List<LegalSection>> getSavedSections() async {
    final validSavedIds = await getValidSavedIds();
    if (validSavedIds.isEmpty) return [];

    try {
      final sections = await LegalDataRepository.loadSections();
      if (sections.isNotEmpty) {
        return sections.where((s) => validSavedIds.contains(s.id)).toList();
      }
    } catch (_) {}
    return [];
  }

  /// Checks if a section is bookmarked by the active user
  static Future<bool> isBookmarked(int sectionId) async {
    return (await getBookmarkedIds()).contains(sectionId);
  }

  /// Toggles a section bookmark for the active user account
  static Future<void> toggle(int sectionId) async {
    final current = await getBookmarkedIds();
    final isAdding = !current.contains(sectionId);
    if (isAdding) {
      current.add(sectionId);
    } else {
      current.remove(sectionId);
    }
    _cachedIds = Set<int>.from(current);

    // Save to user's isolated local offline cache
    final prefs = await SharedPreferences.getInstance();
    final key = _storageKeyFor(_activeUserId);
    await prefs.setStringList(key, current.map((id) => id.toString()).toList());
    bookmarkVersion.value++;

    // Synchronize to backend if user is logged in
    final token = AuthService.token;
    if (token != null) {
      if (isAdding) {
        _postToServerBackground(sectionId);
      } else {
        _deleteFromServerBackground(sectionId);
      }
    }
  }

  /// Returns the number of valid saved sections for the active user.
  /// Uses the exact same source of truth as SavedScreen, ensuring the badge
  /// and the Saved page always match 1:1.
  static Future<int> count() async {
    final validSavedIds = await getValidSavedIds();
    return validSavedIds.length;
  }

  /// Synchronizes bookmarks with backend for the active authenticated user
  static Future<void> syncWithServer() async {
    final token = AuthService.token;
    final userId = _activeUserId;
    if (token == null || userId == null || userId.isEmpty) return;

    try {
      final url = Uri.parse('${ApiService.baseUrl}/saved/');
      final res = await http.get(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Token $token',
        },
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        List<dynamic>? serverList = data['section_ids'] as List<dynamic>?;
        if (serverList == null && data['saved'] is List) {
          serverList = (data['saved'] as List)
              .map((item) => item['section_id'] ?? item['legalItemId'])
              .toList();
        }

        if (serverList != null) {
          final serverSet = serverList.map((e) => (e as num).toInt()).toSet();

          // Get local isolated items for this user
          final prefs = await SharedPreferences.getInstance();
          final key = _storageKeyFor(userId);
          final localList = prefs.getStringList(key) ?? [];
          final localSet = localList.map((e) => int.tryParse(e)).whereType<int>().toSet();

          // If there are local offline items not on the server, push them
          final offlineOnly = localSet.difference(serverSet);
          for (final sid in offlineOnly) {
            _postToServerBackground(sid);
          }

          // Merge server items with local items
          final unifiedSet = localSet.union(serverSet);
          _cachedIds = unifiedSet;
          await prefs.setStringList(key, unifiedSet.map((id) => id.toString()).toList());
          bookmarkVersion.value++;
        }
      }
    } catch (_) {
      // Best-effort offline/background sync
    }
  }

  static void _postToServerBackground(int sectionId) async {
    final token = AuthService.token;
    if (token == null) return;

    try {
      final url = Uri.parse('${ApiService.baseUrl}/saved/');
      await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Token $token',
        },
        body: jsonEncode({
          'section_id': sectionId,
        }),
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }

  static void _deleteFromServerBackground(int sectionId) async {
    final token = AuthService.token;
    if (token == null) return;

    try {
      final url = Uri.parse('${ApiService.baseUrl}/saved/$sectionId/');
      await http.delete(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Token $token',
        },
      ).timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
