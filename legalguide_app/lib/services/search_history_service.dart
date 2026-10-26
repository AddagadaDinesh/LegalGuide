import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_service.dart';

class SearchHistoryService {
  static const _minQueryLength = 2;

  /// Generates isolated search history key per user account
  static String _storageKeyFor([String? userId]) {
    final uid = userId ?? AuthService.currentUserId.value;
    if (uid == null || uid.trim().isEmpty) {
      return 'lg_search_history_guest_v2';
    }
    final sanitized = uid.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    return 'lg_search_history_${sanitized}_v2';
  }

  static Future<Map<String, int>> _getCounts([String? userId]) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKeyFor(userId));
    if (raw == null) return {};
    try {
      final Map<String, dynamic> decoded = jsonDecode(raw);
      return decoded.map((key, value) => MapEntry(key, value as int));
    } catch (_) {
      return {};
    }
  }

  /// Records a search query scoped to the user account
  static Future<void> recordQuery(String query, {String? userId}) async {
    final trimmed = query.trim().toLowerCase();
    if (trimmed.length < _minQueryLength) return;
    final counts = await _getCounts(userId);
    counts[trimmed] = (counts[trimmed] ?? 0) + 1;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKeyFor(userId), jsonEncode(counts));
  }

  /// Returns top search queries scoped to the user account
  static Future<List<String>> getTopQueries({String? userId, int limit = 6}) async {
    final counts = await _getCounts(userId);
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.take(limit).map((e) => e.key).toList();
  }

  /// Clears search history for the specified or current user
  static Future<void> clearHistoryForUser([String? userId]) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKeyFor(userId));
  }
}
