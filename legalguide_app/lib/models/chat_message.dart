import 'dart:convert';

class ChatMessage {
  final String id;
  final String conversationId;
  final String role; // 'user' or 'assistant'
  final String text;
  final bool isUser;
  final bool? isOnline;
  final bool requiresLogin;
  final DateTime timestamp;
  final String language;
  final String? responseMetadata;
  final String? responseSource; // 'online' | 'service_unavailable_fallback' | 'offline_fallback'
  final String? userId;

  ChatMessage({
    String? id,
    String? conversationId,
    String? role,
    required this.text,
    required this.isUser,
    this.isOnline,
    this.requiresLogin = false,
    required this.timestamp,
    String? language,
    this.responseMetadata,
    this.responseSource,
    this.userId,
  })  : id = id ?? 'msg_${timestamp.millisecondsSinceEpoch}_${isUser ? "u" : "a"}',
        conversationId = conversationId ?? 'conv_default',
        role = role ?? (isUser ? 'user' : 'assistant'),
        language = language ?? 'en';

  String get message => text;

  bool get isServiceUnavailableFallback =>
      responseSource == 'service_unavailable_fallback' || responseSource == 'serviceUnavailableFallback';
  bool get isOfflineFallback =>
      responseSource == 'offline_fallback' || responseSource == 'offlineFallback';
  bool get isOnlineService =>
      responseSource == 'online' || (isOnline == true && responseSource == null);

  Map<String, dynamic> toMap() {
    String? metadata = responseMetadata;
    if (responseSource != null) {
      try {
        Map<String, dynamic> parsed = {};
        if (metadata != null && metadata.trim().startsWith('{')) {
          parsed = Map<String, dynamic>.from(jsonDecode(metadata) as Map);
        } else if (metadata != null && metadata.trim().isNotEmpty) {
          parsed['raw'] = metadata;
        }
        parsed['source'] = responseSource;
        metadata = jsonEncode(parsed);
      } catch (_) {
        metadata = jsonEncode({'source': responseSource, 'raw': metadata});
      }
    }

    return {
      'id': id,
      'conversation_id': conversationId,
      'role': role,
      'message': text,
      'timestamp': timestamp.toIso8601String(),
      'language': language,
      'is_user': isUser ? 1 : 0,
      'is_online': isOnline == null ? null : (isOnline! ? 1 : 0),
      'requires_login': requiresLogin ? 1 : 0,
      'response_metadata': metadata,
      if (userId != null) 'user_id': userId,
    };
  }

  factory ChatMessage.fromMap(Map<String, dynamic> map) {
    final rawMeta = map['response_metadata'] as String?;
    String? source;
    if (rawMeta != null && rawMeta.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawMeta);
        if (decoded is Map && decoded['source'] is String) {
          source = decoded['source'] as String;
        }
      } catch (_) {}
    } else if (rawMeta != null &&
        (rawMeta == 'online' ||
            rawMeta == 'service_unavailable_fallback' ||
            rawMeta == 'offline_fallback')) {
      source = rawMeta;
    }

    final isOnlineVal = map['is_online'] == null ? null : ((map['is_online'] as int) == 1);
    if (source == null && isOnlineVal != null) {
      source = isOnlineVal ? 'online' : 'offline_fallback';
    }

    return ChatMessage(
      id: map['id'] as String?,
      conversationId: map['conversation_id'] as String?,
      role: map['role'] as String?,
      text: map['message'] as String? ?? '',
      isUser: (map['is_user'] as int? ?? 1) == 1,
      isOnline: isOnlineVal,
      requiresLogin: (map['requires_login'] as int? ?? 0) == 1,
      timestamp: DateTime.tryParse(map['timestamp'] as String? ?? '') ?? DateTime.now(),
      language: map['language'] as String? ?? 'en',
      responseMetadata: rawMeta,
      responseSource: source,
      userId: map['user_id'] as String?,
    );
  }
}