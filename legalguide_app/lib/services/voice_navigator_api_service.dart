import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/voice_navigator/service_case.dart';
import '../models/voice_navigator/service_workflow.dart';
import 'api_service.dart';
import 'auth_service.dart';

class VoiceNavigatorApiService {
  static Future<List<ServiceWorkflow>> fetchPublishedServices({http.Client? client}) async {
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient
          .get(Uri.parse('${ApiService.baseUrl}/voice-navigator/services/'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) {
        throw ApiException('Failed to load citizen services (${res.statusCode})');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final raw = data['services'] as List? ?? [];
      return raw
          .whereType<Map>()
          .map((m) => ServiceWorkflow.fromJson(Map<String, dynamic>.from(m)))
          .where((s) => s.isPublished)
          .toList();
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<List<ServiceCase>> fetchUserCases({http.Client? client}) async {
    final token = AuthService.token;
    if (token == null) return [];
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient.get(
        Uri.parse('${ApiService.baseUrl}/voice-navigator/cases/'),
        headers: {'Authorization': 'Token $token'},
      ).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final raw = data['cases'] as List? ?? [];
      final uid = AuthService.currentUserId.value ?? 'guest';
      return raw
          .whereType<Map>()
          .map((m) => ServiceCase.fromJson(Map<String, dynamic>.from(m), fallbackUserId: uid))
          .toList();
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<Map<String, dynamic>?> converseOnline({
    required String message,
    String? caseId,
    String languageMode = 'en',
    String? serviceKey,
    http.Client? client,
  }) async {
    final token = AuthService.token;
    if (token == null) return null;
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient
          .post(
            Uri.parse('${ApiService.baseUrl}/voice-navigator/converse/'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Token $token',
            },
            body: jsonEncode({
              'message': message,
              if (caseId != null && caseId.isNotEmpty) 'case_id': caseId,
              'language_mode': languageMode,
              if (serviceKey != null && serviceKey.isNotEmpty) 'service_key': serviceKey,
            }),
          )
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      return jsonDecode(res.body) as Map<String, dynamic>;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<bool> escalateOnline(String caseId, String reason, {http.Client? client}) async {
    final token = AuthService.token;
    if (token == null) return false;
    final httpClient = client ?? http.Client();
    try {
      final res = await httpClient
          .post(
            Uri.parse('${ApiService.baseUrl}/voice-navigator/cases/$caseId/escalate/'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Token $token',
            },
            body: jsonEncode({'reason': reason}),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      if (client == null) httpClient.close();
    }
  }
}
