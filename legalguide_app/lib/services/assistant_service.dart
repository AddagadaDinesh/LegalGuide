import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../repositories/legal_data_repository.dart';
import 'api_service.dart';
import 'auth_service.dart';
import 'connectivity_status_service.dart';
import 'locale_service.dart';
import 'offline_qa_service.dart';

enum AssistantResponseSource {
  online,
  serviceUnavailableFallback,
  offlineFallback,
}

class AssistantAnswer {
  final String reply;
  final bool isOnline;
  final bool requiresLogin;
  final AssistantResponseSource responseSource;
  final String? failureReason;

  AssistantAnswer({
    required this.reply,
    required this.isOnline,
    this.requiresLogin = false,
    this.responseSource = AssistantResponseSource.online,
    this.failureReason,
  });
}

class AssistantService {
  static Future<AssistantAnswer> ask(String message) async {
    final token = AuthService.token;
    final hasInternet = ConnectivityStatusService.isInternetConnected;

    if (token == null) {
      debugPrint('[AssistantService] No auth token present. Using local legal knowledge.');
      return _offlineAnswer(
        message,
        requiresLogin: true,
        responseSource: hasInternet
            ? AssistantResponseSource.serviceUnavailableFallback
            : AssistantResponseSource.offlineFallback,
        failureReason: 'unauthenticated',
      );
    }

    try {
      final lang = LocaleService.language.value;

      debugPrint('[AssistantService] Sending AI chat request (lang: $lang, hasInternet: $hasInternet)');

      final response = await http
          .post(
            Uri.parse('${ApiService.baseUrl}/assistant/chat/'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Token $token',
            },
            body: jsonEncode({
              'message': message,
              'language': lang,
            }),
          )
          .timeout(const Duration(seconds: 50));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final reply = data['reply'];
        if (reply is String && reply.trim().isNotEmpty) {
          debugPrint('[AssistantService] Online AI response received successfully (HTTP 200).');
          return AssistantAnswer(
            reply: reply,
            isOnline: true,
            responseSource: AssistantResponseSource.online,
          );
        }
      }

      debugPrint(
        '[AssistantService] Backend response not OK (HTTP ${response.statusCode}). '
        'Internet available: $hasInternet. Falling back to local knowledge.',
      );
      return await _offlineAnswer(
        message,
        requiresLogin: false,
        responseSource: AssistantResponseSource.serviceUnavailableFallback,
        failureReason: 'HTTP_${response.statusCode}',
      );
    } catch (e) {
      final isOnlineNow = ConnectivityStatusService.isInternetConnected;
      debugPrint(
        '[AssistantService] AI request error: ${e.runtimeType}. '
        'Internet available: $isOnlineNow. Falling back to local knowledge.',
      );

      return _offlineAnswer(
        message,
        requiresLogin: false,
        responseSource: isOnlineNow
            ? AssistantResponseSource.serviceUnavailableFallback
            : AssistantResponseSource.offlineFallback,
        failureReason: e.runtimeType.toString(),
      );
    }
  }

  static Future<AssistantAnswer> _offlineAnswer(
    String message, {
    required bool requiresLogin,
    required AssistantResponseSource responseSource,
    String? failureReason,
  }) async {
    final sections = await LegalDataRepository.loadSections();
    return AssistantAnswer(
      reply: OfflineQaService.answer(message, sections),
      isOnline: false,
      requiresLogin: requiresLogin,
      responseSource: responseSource,
      failureReason: failureReason,
    );
  }


  /// Generates a concise 3–5 bullet summary ONLY from the already generated answer.
  /// If online and authenticated, calls the dedicated /assistant/summarize/ endpoint.
  /// Otherwise or on timeout/failure, falls back to an extractive summary of the existing answer.
  static Future<List<String>> summarize(String answerText) async {
    final token = AuthService.token;
    final lang = LocaleService.language.value;

    if (token != null) {
      try {
        final response = await http
            .post(
              Uri.parse('${ApiService.baseUrl}/assistant/summarize/'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Token $token',
              },
              body: jsonEncode({
                'text': answerText,
                'language': lang,
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final summaryStr = data['summary'];
          if (summaryStr is String && summaryStr.trim().isNotEmpty) {
            final bullets = summaryStr
                .split('\n')
                .map((l) => l.trim())
                .where((l) => l.isNotEmpty)
                .map((l) => l.replaceFirst(RegExp(r'^[-*•\d.]\s*'), '').trim())
                .where((l) => l.isNotEmpty)
                .toList();
            if (bullets.isNotEmpty) {
              return bullets;
            }
          }
        }
      } catch (_) {
        // Fall back to local extractive summary
      }
    }

    return extractLocalSummary(answerText);
  }

  /// Extracts a 2–4 point summary directly from the existing answer text.
  /// Strictly bounded to text present in [answerText]; does not invent new facts.
  static List<String> extractLocalSummary(String answerText) {
    // Strip raw tags
    final cleaned = answerText
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'#{1,6}\s*'), '');

    final lines = cleaned.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final bullets = <String>[];

    // Check if there are explicit bullet points or numbered points in the answer
    for (final line in lines) {
      final isBullet = RegExp(r'^[-*•]\s+(.*)$').firstMatch(line);
      final isNumbered = RegExp(r'^\d+[\.)]\s*(.*)$').firstMatch(line);
      if (isBullet != null) {
        final content = isBullet.group(1)?.replaceAll(RegExp(r'\*\*'), '').trim();
        if (content != null && content.length > 10 && !content.toLowerCase().contains('relevant law')) {
          bullets.add(content);
        }
      } else if (isNumbered != null) {
        final content = isNumbered.group(1)?.replaceAll(RegExp(r'\*\*'), '').trim();
        if (content != null && content.length > 10) {
          bullets.add(content);
        }
      }
      if (bullets.length >= 4) break;
    }

    // If we gathered 2-4 bullets, return them
    if (bullets.length >= 2) {
      return bullets;
    }

    // Otherwise, split paragraphs into sentences
    final cleanPlain = cleaned
        .replaceAll(RegExp(r'\*\*'), '')
        .replaceAll(RegExp(r'[-*•]'), '')
        .replaceAll(RegExp(r'Quick Answer|త్వరిత సమాధానం|त्वरित उत्तर', caseSensitive: false), '')
        .trim();

    final sentenceRegex = RegExp(r'(?<=[.!?।])\s+');
    final sentences = cleanPlain
        .split(sentenceRegex)
        .map((s) => s.trim())
        .where((s) => s.length > 15 && !s.startsWith('|') && !s.contains('---'))
        .take(4)
        .toList();

    if (sentences.isNotEmpty) {
      return sentences;
    }

    return [cleanPlain.length > 120 ? '${cleanPlain.substring(0, 117)}...' : cleanPlain];
  }
}
