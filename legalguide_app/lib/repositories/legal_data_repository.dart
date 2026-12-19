import '../models/category.dart';
import '../models/law.dart';
import '../models/legal_section.dart';
import '../models/legal_section_version.dart';
import '../models/legal_matter.dart';
import '../models/awareness_topic.dart';
import '../data/legal_awareness_data.dart';
import '../services/api_service.dart';
import '../services/cache_service.dart';
import '../services/sqlite_legal_db.dart';

class LegalDataRepository {
  /// Delta refresh from the network into local SQLite database.
  /// Downloads only changed records (incremental delta).
  /// If the delta endpoint fails, securely falls back to collection synchronization
  /// and persists categories, laws, and sections into the local SQLite database.
  static Future<bool> syncAll() async {
    try {
      final lastSyncStr = await SqliteLegalDb.getLastSyncTimestamp();
      final delta = await ApiService.fetchDeltaSync(sinceTimestamp: lastSyncStr);
      final applied = await SqliteLegalDb.applyDeltaSync(delta);
      if (applied) {
        invalidateSectionCache();
        try {
          await LegalAwarenessData.refreshFromDb();
        } catch (_) {}
        if (delta['sync_timestamp'] != null) {
          final serverDt = DateTime.tryParse(delta['sync_timestamp'].toString())?.toLocal();
          if (serverDt != null) {
            await CacheService.setLastSync(serverDt);
          }
        }
        return true;
      }
    } catch (_) {
      // Fall through to atomic collection fallback
    }

    // Fallback: fetch individual collections and persist transactionally into SQLite
    try {
      final results = await Future.wait([
        ApiService.fetchCategories(),
        ApiService.fetchLaws(),
        ApiService.fetchSections(),
        ApiService.fetchMatters(),
        ApiService.fetchAwarenessTopics(),
      ]);

      final categories = results[0] as List<Category>;
      final laws = results[1] as List<Law>;
      final sections = results[2] as List<LegalSection>;
      final matters = results[3] as List<LegalMatter>;
      final awareness = results[4] as List<AwarenessTopic>;

      final catMaps = categories.map((c) => c.toJson()).toList();
      final lawMaps = laws.map((l) => l.toJson()).toList();
      final secMaps = sections.map((s) {
        final json = s.toJson();
        json['law_name'] = s.lawName;
        json['law_short_name'] = s.lawShortName;
        return json;
      }).toList();
      final matMaps = matters.map((m) => m.toJson()).toList();
      final awarenessMaps = awareness.map((a) => a.toJson()).toList();

      final fallbackDelta = <String, dynamic>{
        'categories': catMaps,
        'laws': lawMaps,
        'sections': secMaps,
        'matters': matMaps,
        'awareness_topics': awarenessMaps,
        'sync_timestamp': DateTime.now().toUtc().toIso8601String(),
      };

      // Persist fallback collections into SQLite via atomic transaction
      final applied = await SqliteLegalDb.applyDeltaSync(fallbackDelta);
      if (applied) {
        // Also update CacheService for SharedPreferences compatibility where required
        await CacheService.saveCategories(catMaps);
        await CacheService.saveLaws(lawMaps);
        await CacheService.saveSections(secMaps);
        await CacheService.saveMatters(matMaps);
        await CacheService.setLastSync(DateTime.now());
        invalidateSectionCache();
        try {
          await LegalAwarenessData.refreshFromDb();
        } catch (_) {}
        return true;
      }
    } catch (_) {}

    return false;
  }

  static Future<List<Category>> loadCategories() async {
    try {
      final dbCategories = await SqliteLegalDb.getCategories();
      if (dbCategories.isNotEmpty) return dbCategories;
    } catch (_) {}
    final raw = await CacheService.readCategories();
    return raw.map((json) => Category.fromJson(json)).toList();
  }

  static Future<List<Law>> loadLaws({int? categoryId}) async {
    try {
      final dbLaws = await SqliteLegalDb.getLaws(categoryId: categoryId);
      if (dbLaws.isNotEmpty) return dbLaws;
    } catch (_) {}
    final raw = await CacheService.readLaws();
    var laws = raw.map((json) => Law.fromJson(json)).toList();
    if (categoryId != null) {
      laws = laws.where((law) => law.categoryId == categoryId).toList();
    }
    return laws;
  }

  static Future<List<LegalSection>> loadSections({int? lawId, String? status}) async {
    List<LegalSection> result = [];
    try {
      final dbSections = await SqliteLegalDb.getSections(lawId: lawId, status: status);
      if (dbSections.isNotEmpty) result = dbSections;
    } catch (_) {}
    if (result.isEmpty) {
      try {
        final remoteSections = await ApiService.fetchSections(lawId: lawId, status: status);
        if (remoteSections.isNotEmpty) result = remoteSections;
      } catch (_) {}
    }
    if (result.isEmpty) {
      final raw = await CacheService.readSections();
      var sections = raw.map((json) => LegalSection.fromJson(json)).toList();
      if (lawId != null) {
        sections = sections.where((sec) => sec.lawId == lawId).toList();
      }
      if (status != null && status.trim().isNotEmpty && status.trim().toLowerCase() != 'all') {
        final st = status.trim().toLowerCase();
        sections = sections.where((sec) => sec.status.toLowerCase() == st).toList();
      }
      result = sections;
    }
    // Defensive deduplication using stable legal provision key (Act ID + Section + Subsection)
    final seen = <String>{};
    return result.where((sec) => seen.add(sec.provisionKey)).toList();
  }

  static Set<int>? _validSectionIdCache;

  /// Returns the set of all valid, non-orphaned legal section IDs.
  static Future<Set<int>> loadValidSectionIds({bool forceRefresh = false}) async {
    if (!forceRefresh && _validSectionIdCache != null && _validSectionIdCache!.isNotEmpty) {
      return Set<int>.from(_validSectionIdCache!);
    }
    final sections = await loadSections();
    final ids = sections.map((s) => s.id).toSet();
    if (ids.isNotEmpty) {
      _validSectionIdCache = Set<int>.from(ids);
    }
    return ids;
  }

  /// Invalidates the cached valid section IDs.
  static void invalidateSectionCache() {
    _validSectionIdCache = null;
  }

  static Future<List<LegalSectionVersion>> loadSectionVersions(int sectionId) async {
    try {
      return await SqliteLegalDb.getSectionVersions(sectionId);
    } catch (_) {
      return [];
    }
  }

  static Future<List<LegalMatter>> loadMatters({int? categoryId}) async {
    try {
      final dbMatters = await SqliteLegalDb.getMatters(categoryId: categoryId);
      if (dbMatters.isNotEmpty) return dbMatters;
    } catch (_) {}
    final raw = await CacheService.readMatters();
    var matters = raw.map((json) => LegalMatter.fromJson(json)).toList();
    if (categoryId != null) {
      matters = matters.where((m) => m.categoryId == categoryId).toList();
    }
    return matters;
  }

  static Future<bool> hasSyncedBefore() async {
    final last = await SqliteLegalDb.getLastSyncDateTime();
    if (last != null) return true;
    return CacheService.hasSyncedBefore();
  }

  static Future<DateTime?> lastSyncTime() async {
    final last = await SqliteLegalDb.getLastSyncDateTime();
    if (last != null) return last;
    return CacheService.getLastSync();
  }

  static Future<String> primarySourceName() async {
    try {
      return await SqliteLegalDb.getPrimarySourceName();
    } catch (_) {
      return 'India Code (Official Government Source)';
    }
  }

  static Future<String> lastVerifiedDate() async {
    try {
      return await SqliteLegalDb.getLastVerifiedDate();
    } catch (_) {
      return 'Not available';
    }
  }

  static Future<Map<String, int>> getDatabaseStats() async {
    try {
      return await SqliteLegalDb.getDatabaseStats();
    } catch (_) {
      return {'acts': 0, 'sections': 0, 'versions': 0};
    }
  }
}

