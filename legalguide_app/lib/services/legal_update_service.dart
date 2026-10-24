import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../localization/app_strings.dart';
import '../models/legal_update.dart';
import 'api_service.dart';
import 'connectivity_status_service.dart';

/// Service for fetching and caching published legal updates for normal users.
/// Only PUBLISHED (admin-approved) updates are exposed here.
/// Admin internal pipeline is accessed via AdminAnalyticsService only.
class LegalUpdateService {
  static const String _cacheKey = 'cached_legal_updates';
  static const String _readIdsKey = 'read_legal_update_ids';
  static const String _lastSyncKey = 'legal_updates_last_sync';
  static const String _lastUpdatedKey = 'legal_updates_last_updated';


  static const int retentionDays = 15;

  /// In-memory cache of current updates (refreshed on sync)
  static List<LegalUpdate> _cachedUpdates = [];
  static final ValueNotifier<int> unreadCount = ValueNotifier<int>(0);

  static List<LegalUpdate> get cachedUpdates => List.unmodifiable(_cachedUpdates);

  /// 15-day retention window check for user-facing published legal updates.
  /// If publishedAt is missing/unparseable, safely retains the record without silent deletion.
  static bool isWithinRetention(LegalUpdate u, {DateTime? now}) {
    if (u.publishedAt.isEmpty) {
      return true; // Safety rule: do not silently expire records with missing timestamps
    }
    try {
      final pubDate = DateTime.parse(u.publishedAt).toUtc();
      final current = (now ?? DateTime.now()).toUtc();
      final cutoff = current.subtract(const Duration(days: retentionDays));
      return !pubDate.isBefore(cutoff);
    } catch (_) {
      return true; // Malformed timestamp safe fallback: keep visible
    }
  }

  /// Loads updates from local cache, prunes expired updates beyond 15 days,
  /// then optionally syncs from server.
  static Future<List<LegalUpdate>> loadUpdates({bool forceSync = false}) async {
    // First load from local cache
    await _loadFromCache();

    // Prune updates older than 15 days from published listing
    _cachedUpdates = _cachedUpdates.where((u) => isWithinRetention(u)).toList();

    // Sync from server if online
    final isOnline = ConnectivityStatusService.isInternetConnected;
    if (isOnline || forceSync) {
      await syncFromServer();
    }

    _refreshUnreadCount();
    return _cachedUpdates;
  }

  /// Fetches only new published updates since last sync (incremental).
  static Future<bool> syncFromServer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSync = prefs.getString(_lastSyncKey);

      String url = '${ApiService.baseUrl}/legal-updates/';
      if (lastSync != null && lastSync.isNotEmpty) {
        url += '?since=${Uri.encodeComponent(lastSync)}';
      }

      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final List<dynamic> rawUpdates = json['updates'] as List? ?? [];

        if (rawUpdates.isNotEmpty) {
          final newUpdates = rawUpdates
              .map((e) => LegalUpdate.fromJson(Map<String, dynamic>.from(e as Map)))
              .where((u) => isWithinRetention(u))
              .toList();

          // Merge with existing — avoid duplicates by id
          final existingIds = _cachedUpdates.map((u) => u.id).toSet();
          final readIds = await _getReadIds();

          for (final update in newUpdates) {
            if (!existingIds.contains(update.id)) {
              update.isRead = readIds.contains(update.id);
              _cachedUpdates.insert(0, update);
            }
          }

          // Sort by publishedAt descending and enforce 15-day retention
          _cachedUpdates = _cachedUpdates.where((u) => isWithinRetention(u)).toList();
          _cachedUpdates.sort((a, b) => b.publishedAt.compareTo(a.publishedAt));

          await _saveToCache();
        }

        // Save last sync timestamp from server
        final serverSync = json['last_sync'] as String?;
        if (serverSync != null) {
          await prefs.setString(_lastSyncKey, serverSync);
        }

        // Save last updated timestamp from server (if provided)
        if (json.containsKey('last_updated')) {
          final serverLastUpdated = json['last_updated'] as String?;
          if (serverLastUpdated != null && serverLastUpdated.isNotEmpty) {
            await prefs.setString(_lastUpdatedKey, serverLastUpdated);
          } else {
            await prefs.remove(_lastUpdatedKey);
          }
        }

        _refreshUnreadCount();
        return true;
      }
    } catch (e) {
      debugPrint('[LegalUpdateService] Sync error: $e');
    }
    return false;
  }

  /// Marks an update as read locally. Does not call any server endpoint.
  static Future<void> markAsRead(int updateId) async {
    final readIds = await _getReadIds();
    readIds.add(updateId);
    await _saveReadIds(readIds);

    // Update in-memory flag
    for (final u in _cachedUpdates) {
      if (u.id == updateId) {
        u.isRead = true;
        break;
      }
    }
    _refreshUnreadCount();
  }

  /// Marks all updates as read.
  static Future<void> markAllAsRead() async {
    final allIds = _cachedUpdates.map((u) => u.id).toSet();
    await _saveReadIds(allIds);
    for (final u in _cachedUpdates) {
      u.isRead = true;
    }
    _refreshUnreadCount();
  }

  static void _refreshUnreadCount() {
    final count = _cachedUpdates.where((u) => !u.isRead).length;
    unreadCount.value = count;
  }

  /// Returns the last sync timestamp (to display to user).
  static Future<String?> getLastSyncTimestamp() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastSyncKey);
  }

  static Future<String> getFormattedLastSync() async {
    final ts = await getLastSyncTimestamp();
    if (ts == null) return '';
    try {
      final dt = DateTime.parse(ts).toLocal();
      final months = [
        '', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      return '${dt.day} ${months[dt.month]} ${dt.year}';
    } catch (_) {
      return ts;
    }
  }

  /// Returns the actual legal content update timestamp.
  /// Sourced from backend 'last_updated' or the newest published update in local cache.
  /// Returns null if no legal updates have been published or verified yet.
  static Future<DateTime?> getLastUpdatedDateTime() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_lastUpdatedKey);
    if (stored != null && stored.isNotEmpty) {
      final dt = DateTime.tryParse(stored)?.toLocal();
      if (dt != null) return dt;
    }
    if (_cachedUpdates.isEmpty) {
      await _loadFromCache();
    }
    if (_cachedUpdates.isNotEmpty) {
      final dt = DateTime.tryParse(_cachedUpdates.first.publishedAt)?.toLocal();
      if (dt != null) return dt;
    }
    return null;
  }

  /// Formats a DateTime into standard DD/MM/YYYY.
  static String formatDate(DateTime? dt) {
    if (dt == null) return tr('Not available');
    final day = dt.day.toString().padLeft(2, '0');
    final month = dt.month.toString().padLeft(2, '0');
    final year = dt.year.toString().padLeft(4, '0');
    return '$day/$month/$year';
  }

  /// Formats a DateTime into a consistent, readable date & time: "DD MMM YYYY, HH:mm".
  static String formatDateTime(DateTime? dt) {
    if (dt == null) return tr('Not available');
    final local = dt.toLocal();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final day = local.day.toString().padLeft(2, '0');
    final monthStr = months[local.month - 1];
    final year = local.year.toString();
    final hour = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$day $monthStr $year, $hour:$min';
  }

  /// Formats an ISO raw date string into "DD MMM YYYY, HH:mm" or "Not available".
  static String formatDateTimeString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return tr('Not available');
    try {
      final dt = DateTime.parse(raw);
      return formatDateTime(dt);
    } catch (_) {
      return raw;
    }
  }

  /// Formats an ISO raw date string into "DD/MM/YYYY" or "Not available".
  static String formatDateString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return tr('Not available');
    try {
      final dt = DateTime.parse(raw);
      return formatDate(dt);
    } catch (_) {
      return raw;
    }
  }

  /// Returns the formatted last updated date in DD/MM/YYYY, or "Not available".
  static Future<String> getFormattedLastUpdated() async {
    final dt = await getLastUpdatedDateTime();
    return formatDate(dt);
  }


  // ── Private helpers ──────────────────────────────────────────────

  static Future<void> _loadFromCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final List<dynamic> list = jsonDecode(raw) as List;
        final readIds = await _getReadIds();
        _cachedUpdates = list
            .map((e) {
              final u = LegalUpdate.fromJson(Map<String, dynamic>.from(e as Map));
              u.isRead = readIds.contains(u.id);
              return u;
            })
            .toList();
      }
    } catch (e) {
      debugPrint('[LegalUpdateService] Cache load error: $e');
    }
  }

  static Future<void> _saveToCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(_cachedUpdates.map((u) => u.toJson()).toList());
      await prefs.setString(_cacheKey, encoded);
    } catch (e) {
      debugPrint('[LegalUpdateService] Cache save error: $e');
    }
  }

  static Future<Set<int>> _getReadIds() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_readIdsKey);
    if (raw == null) return {};
    try {
      final list = jsonDecode(raw) as List;
      return list.map((e) => e as int).toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> _saveReadIds(Set<int> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_readIdsKey, jsonEncode(ids.toList()));
  }
}
