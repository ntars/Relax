// 聊天状态机：与 ui/src/screens/chat/reducer.ts 逐分支等价（手册 7.4 五态角标）。
// 乐观发送：先 enqueue（pending），成功后 sent；失败按错误码决定角标。
class ChatErrorCode {
  const ChatErrorCode._();

  static const int serverUnreachable = 3001;
  static const int tlsUntrusted = 3002;
  static const int contractMismatch = 3003;
  static const int cursorExpired = 3004;
}

enum ChatBadge { synced, pending, offline, gap, error }

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.content,
    this.pending = false,
    this.readAt,
  });

  final String id;
  final String content;
  final bool pending;

  /// C1.9：服务端回填的已读时间（RFC3339，未读为 null）。
  final String? readAt;

  ChatMessage copyWith({bool? pending, String? readAt}) => ChatMessage(
        id: id,
        content: content,
        pending: pending ?? this.pending,
        readAt: readAt ?? this.readAt,
      );
}

class ChatState {
  const ChatState({
    this.messages = const [],
    this.pendingCount = 0,
    this.badge = ChatBadge.synced,
    this.errorCode,
  });

  final List<ChatMessage> messages;
  final int pendingCount;
  final ChatBadge badge;
  final int? errorCode;

  ChatState copyWith({
    List<ChatMessage>? messages,
    int? pendingCount,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
  }) {
    return ChatState(
      messages: messages ?? this.messages,
      pendingCount: pendingCount ?? this.pendingCount,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

sealed class ChatAction {
  const ChatAction();
}

class ChatEnqueue extends ChatAction {
  const ChatEnqueue(this.id, this.content);
  final String id;
  final String content;
}

class ChatSent extends ChatAction {
  const ChatSent(this.id);
  final String id;
}

class ChatFailed extends ChatAction {
  const ChatFailed(this.id, this.code);
  final String id;
  final int code;
}

class ChatHydrate extends ChatAction {
  const ChatHydrate(this.messages, this.pendingCount);
  final List<ChatMessage> messages;
  final int pendingCount;
}

class ChatOffline extends ChatAction {
  const ChatOffline();
}

class ChatGap extends ChatAction {
  const ChatGap();
}

class ChatMarkError extends ChatAction {
  const ChatMarkError(this.code);
  final int code;
}

class ChatSynced extends ChatAction {
  const ChatSynced();
}

/// 不可达 / 证书 / 契约不兼容 → 离线横幅；游标过期 → 有缺口；其余 → 错误。
ChatBadge badgeForFailure(int code) {
  if (code == ChatErrorCode.serverUnreachable ||
      code == ChatErrorCode.tlsUntrusted ||
      code == ChatErrorCode.contractMismatch) {
    return ChatBadge.offline;
  }
  if (code == ChatErrorCode.cursorExpired) {
    return ChatBadge.gap;
  }
  return ChatBadge.error;
}

ChatState chatReduce(ChatState state, ChatAction action) {
  switch (action) {
    case ChatEnqueue(id: final id, content: final content):
      return state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(id: id, content: content, pending: true),
        ],
        pendingCount: state.pendingCount + 1,
        badge: ChatBadge.pending,
        clearError: true,
      );
    case ChatSent(id: final id):
      final pending = state.pendingCount > 0 ? state.pendingCount - 1 : 0;
      return state.copyWith(
        messages: [
          for (final m in state.messages)
            m.id == id ? m.copyWith(pending: false) : m,
        ],
        pendingCount: pending,
        badge: pending > 0 ? ChatBadge.pending : ChatBadge.synced,
        clearError: true,
      );
    case ChatFailed(code: final code):
      return state.copyWith(badge: badgeForFailure(code), errorCode: code);
    case ChatHydrate(messages: final messages, pendingCount: final pending):
      return ChatState(
        messages: List.unmodifiable(messages),
        pendingCount: pending,
        badge: pending > 0 ? ChatBadge.pending : ChatBadge.synced,
      );
    case ChatOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case ChatGap():
      return state.copyWith(badge: ChatBadge.gap);
    case ChatMarkError(code: final code):
      return state.copyWith(badge: ChatBadge.error, errorCode: code);
    case ChatSynced():
      return state.copyWith(badge: ChatBadge.synced, clearError: true);
  }
}
