import '../models/chat_message.dart';
import '../models/conversation.dart';
import 'auth_service.dart';
import 'locale_service.dart';
import 'sqlite_legal_db.dart';

class ChatHistoryService {
  ChatHistoryService._();
  static final ChatHistoryService instance = ChatHistoryService._();

  /// Retrieves the currently active conversation for the user or creates a new one.
  Future<Conversation> getOrCreateActiveConversation({String? language, String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    final active = await SqliteLegalDb.getActiveConversation(userId: uid);
    if (active != null) return active;

    final newConv = Conversation(
      id: 'conv_${DateTime.now().millisecondsSinceEpoch}',
      title: 'New Conversation',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      language: language ?? LocaleService.currentLanguage,
      isActive: true,
      userId: uid,
    );
    await SqliteLegalDb.saveConversation(newConv);
    return newConv;
  }

  /// Explicitly starts a new conversation for the user, setting previous active to false.
  Future<Conversation> startNewConversation({String? language, String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    final newConv = Conversation(
      id: 'conv_${DateTime.now().millisecondsSinceEpoch}',
      title: 'New Conversation',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      language: language ?? LocaleService.currentLanguage,
      isActive: true,
      userId: uid,
    );
    await SqliteLegalDb.setActiveConversation('', userId: uid);
    await SqliteLegalDb.saveConversation(newConv);
    return newConv;
  }

  /// Loads all messages for a specific conversation scoped to the user account.
  Future<List<ChatMessage>> loadMessages(String conversationId, {String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    return await SqliteLegalDb.getMessagesForConversation(conversationId, userId: uid);
  }

  /// Saves a chat message and automatically updates conversation title on first question.
  Future<void> saveMessage(ChatMessage message, {String? userId}) async {
    final uid = userId ?? message.userId ?? AuthService.currentUserId.value;
    final scopedMessage = ChatMessage(
      id: message.id,
      conversationId: message.conversationId,
      role: message.role,
      text: message.text,
      isUser: message.isUser,
      isOnline: message.isOnline,
      requiresLogin: message.requiresLogin,
      timestamp: message.timestamp,
      language: message.language,
      responseMetadata: message.responseMetadata,
      responseSource: message.responseSource,
      userId: uid,
    );
    await SqliteLegalDb.saveChatMessage(scopedMessage);

    if (scopedMessage.isUser) {
      try {
        final convs = await SqliteLegalDb.getConversations(userId: uid, limit: 50);
        final conv = convs.firstWhere(
          (c) => c.id == scopedMessage.conversationId,
          orElse: () => Conversation(
            id: scopedMessage.conversationId,
            title: 'New Conversation',
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
            language: scopedMessage.language,
            userId: uid,
          ),
        );
        if (conv.title == 'New Conversation' ||
            conv.title == 'New Chat' ||
            conv.title.startsWith('New ')) {
          final title = generateTitleFromQuestion(scopedMessage.text);
          if (title.isNotEmpty) {
            await SqliteLegalDb.updateConversationTitle(scopedMessage.conversationId, title, userId: uid);
          }
        }
      } catch (_) {}
    }
  }

  /// Retrieves list of recent conversations for the history viewer scoped to the user account.
  Future<List<Conversation>> getRecentConversations({String? userId, int limit = 30}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    return await SqliteLegalDb.getConversations(userId: uid, limit: limit);
  }

  /// Switches active conversation to the specified [conversationId] for the user account.
  Future<void> switchConversation(String conversationId, {String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    await SqliteLegalDb.setActiveConversation(conversationId, userId: uid);
  }

  /// Deletes a conversation and its messages scoped to the user account.
  Future<void> deleteConversation(String conversationId, {String? userId}) async {
    final uid = userId ?? AuthService.currentUserId.value;
    await SqliteLegalDb.deleteConversation(conversationId, userId: uid);
  }

  /// Called on user logout to clear in-memory state and deactivate previous user active conversation
  Future<void> onUserLoggedOut({String? userId}) async {
    await SqliteLegalDb.clearActiveConversationForUser(userId: userId);
  }

  /// Called on user login
  Future<void> onUserLoggedIn(String userId) async {
    // Ready for user-specific chat loading
  }

  /// Generates a clean, readable conversation title from the initial user question.
  static String generateTitleFromQuestion(String question) {
    var q = question.trim();
    final prefixes = [
      RegExp(r'^what\s+(?:is|are|does)\s+(?:the\s+)?', caseSensitive: false),
      RegExp(r'^how\s+(?:can\s+i|to|do\s+i)\s+', caseSensitive: false),
      RegExp(r'^can\s+you\s+(?:explain|tell\s+me)\s+(?:about\s+)?', caseSensitive: false),
      RegExp(r'^tell\s+me\s+about\s+', caseSensitive: false),
      RegExp(r'^i\s+want\s+to\s+know\s+about\s+', caseSensitive: false),
      RegExp(r'^please\s+explain\s+', caseSensitive: false),
    ];
    for (final p in prefixes) {
      if (p.hasMatch(q)) {
        q = q.replaceFirst(p, '').trim();
        break;
      }
    }
    q = q.replaceAll(RegExp(r'[?.!]+$'), '').trim();
    if (q.isEmpty) return 'Legal Inquiry';
    q = q[0].toUpperCase() + (q.length > 1 ? q.substring(1) : '');
    if (q.length > 38) {
      q = '${q.substring(0, 35)}...';
    }
    return q;
  }
}
