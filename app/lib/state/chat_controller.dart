// 聊天控制器：乐观入列 → FFI 发送 → 成功转已同步 / 失败按码定角标。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/chat_gateway.dart';
import '../data/gateway_factory.dart';
import 'auth_controller.dart';
import 'chat_state.dart';

final chatGatewayProvider = Provider<ChatGateway>((ref) => createChatGateway());

final chatControllerProvider =
    NotifierProvider<ChatController, ChatState>(ChatController.new);

class ChatController extends Notifier<ChatState> {
  @override
  ChatState build() => const ChatState();

  String _token() {
    return ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';
  }

  /// 拉取历史；服务端按 created_at 倒序返回一页，`cursor` 为空取最新。
  Future<void> refresh({String? cursor}) async {
    try {
      final list = await ref.read(chatGatewayProvider).list(token: _token(), cursor: cursor);
      final pending = state.messages.where((m) => m.pending).toList();
      state = chatReduce(
        state,
        ChatHydrate(
          [
            for (final m in list)
              ChatMessage(
                id: m.id,
                content: m.content,
                readAt: m.readAt,
              ),
            ...pending,
          ],
          pending.length,
        ),
      );
    } on ApiFailure catch (failure) {
      state = chatReduce(state, ChatFailed('', failure.code));
    }
  }

  /// 发送一条：先乐观入列再调 FFI，失败保留 Pending 并标记角标。
  Future<bool> send(String content) async {
    final text = content.trim();
    if (text.isEmpty) {
      return false;
    }
    final id = const Uuid().v4();
    state = chatReduce(state, ChatEnqueue(id, text));
    try {
      final sent = await ref.read(chatGatewayProvider).send(
            token: _token(),
            content: text,
          );
      // 服务端回显的 id 与本地乐观 id 不同：换成服务端 id，界面不跳。
      state = chatReduce(state, ChatSent(id));
      state = state.copyWith(
        messages: [
          for (final m in state.messages)
            m.id == id
                ? ChatMessage(id: sent.id, content: m.content)
                : m,
        ],
      );
      return true;
    } on ApiFailure catch (failure) {
      state = chatReduce(state, ChatFailed(id, failure.code));
      return false;
    }
  }
}
