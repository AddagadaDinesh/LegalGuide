import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/category.dart';
import '../models/law.dart';
import '../models/legal_section.dart';
import '../models/legal_matter.dart';
import '../models/awareness_topic.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}

class ApiService {
  static const String defaultBaseUrl = 'https://dinesh03.pythonanywhere.com/api';
  static String baseUrl = defaultBaseUrl;

  static Future<List<Category>> fetchCategories() async {
    final response = await http
        .get(Uri.parse('$baseUrl/categories/'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to load categories (${response.statusCode})');
    }
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((json) => Category.fromJson(json)).toList();
  }

  static Future<List<Law>> fetchLaws({int? categoryId}) async {
    final response = await http
        .get(Uri.parse('$baseUrl/laws/'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to load laws (${response.statusCode})');
    }
    final List<dynamic> data = jsonDecode(response.body);
    List<Law> laws = data.map((json) => Law.fromJson(json)).toList();
    if (categoryId != null) {
      laws = laws.where((law) => law.categoryId == categoryId).toList();
    }
    return laws;
  }

  static Future<List<LegalSection>> fetchSections({int? lawId, String? status}) async {
    final queryParams = <String, String>{};
    if (lawId != null) {
      queryParams['law_id'] = lawId.toString();
    }
    if (status != null && status.trim().isNotEmpty && status.trim().toLowerCase() != 'all') {
      queryParams['status'] = status.trim().toLowerCase();
    }
    final uri = Uri.parse('$baseUrl/sections/').replace(
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
    );
    final response = await http
        .get(uri)
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to load sections (${response.statusCode})');
    }
    final List<dynamic> data = jsonDecode(response.body);
    List<LegalSection> sections =
        data.map((json) => LegalSection.fromJson(json)).toList();
    if (lawId != null) {
      sections = sections.where((sec) => sec.lawId == lawId).toList();
    }
    if (status != null && status.trim().isNotEmpty && status.trim().toLowerCase() != 'all') {
      final st = status.trim().toLowerCase();
      sections = sections.where((sec) => sec.status.toLowerCase() == st).toList();
    }
    return sections;
  }

  static Future<List<LegalMatter>> fetchMatters({int? categoryId}) async {
    final response = await http
        .get(Uri.parse('$baseUrl/matters/'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to load matters (${response.statusCode})');
    }
    final List<dynamic> data = jsonDecode(response.body);
    List<LegalMatter> matters =
        data.map((json) => LegalMatter.fromJson(json)).toList();
    if (categoryId != null) {
      matters = matters.where((m) => m.categoryId == categoryId).toList();
    }
    return matters;
  }

  /// Incremental delta sync from backend
  static Future<Map<String, dynamic>> fetchDeltaSync({String? sinceTimestamp}) async {
    String url = '$baseUrl/laws/sync/';
    if (sinceTimestamp != null && sinceTimestamp.isNotEmpty) {
      url += '?since=${Uri.encodeComponent(sinceTimestamp)}';
    }
    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      throw ApiException('Failed to fetch delta update (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Fetch sync status and verification summary
  static Future<Map<String, dynamic>> fetchSyncStatus() async {
    final response = await http
        .get(Uri.parse('$baseUrl/laws/sync/status/'))
        .timeout(const Duration(seconds: 5));
    if (response.statusCode != 200) {
      throw ApiException('Failed to fetch sync status (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// App binary version check for Google Play / APK updates
  static Future<Map<String, dynamic>> checkAppVersion() async {
    final response = await http
        .get(Uri.parse('$baseUrl/app/version/'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to check app version (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Remote feature configuration & dynamic toggles
  static Future<Map<String, dynamic>> fetchFeatureConfig() async {
    final response = await http
        .get(Uri.parse('$baseUrl/app/features/'))
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200) {
      throw ApiException('Failed to fetch feature config (${response.statusCode})');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Fetch published Legal Awareness topics
  static Future<List<AwarenessTopic>> fetchAwarenessTopics() async {
    final response = await http
        .get(Uri.parse('$baseUrl/awareness/'))
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) {
      throw ApiException('Failed to fetch awareness topics (${response.statusCode})');
    }
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((item) => AwarenessTopic.fromJson(Map<String, dynamic>.from(item as Map))).toList();
  }
}


