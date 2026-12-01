// 聊天状态机单测：对应 ui/src/screens/chat/reducer.test.ts 的分支。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart';

void main() {
  group('chatReduce', () {
    test('初始为已同步且无消息', () {
      const state = ChatState();
      expect(state.badge, ChatBadge.synced);
      expect(state.messages, isEmpty);
      expect(state.pendingCount, 0);
    });

    test('enqueue 乐观入列并转发送中', () {
      final after = chatReduce(const ChatState(), const ChatEnqueue('a', '你好'));
      expect(after.messages.single.pending, isTrue);
      expect(after.pendingCount, 1);
      expect(after.badge, ChatBadge.pending);
    });

    test('sent 清 pending；仍有待发时保持发送中', () {
      var state = chatReduce(const ChatState(), const ChatEnqueue('a', '1'));
      state = chatReduce(state, const ChatEnqueue('b', '2'));
      state = chatReduce(state, const ChatSent('a'));
      expect(state.pendingCount, 1);
      expect(state.badge, ChatBadge.pending);
      state = chatReduce(state, const ChatSent('b'));
      expect(state.pendingCount, 0);
      expect(state.badge, ChatBadge.synced);
      expect(state.messages.every((m) => !m.pending), isTrue);
    });

    test('3001/3002/3003 → 离线，3004 → 缺口，其它 → 错误', () {
      for (final code in [
        ChatErrorCode.serverUnreachable,
        ChatErrorCode.tlsUntrusted,
        ChatErrorCode.contractMismatch,
      ]) {
        expect(badgeForFailure(code), ChatBadge.offline, reason: 'code=$code');
      }
      expect(badgeForFailure(ChatErrorCode.cursorExpired), ChatBadge.gap);
      expect(badgeForFailure(1002), ChatBadge.error);
    });

    test('hydrate 覆盖消息并按待发数定角标', () {
      final after = chatReduce(
        const ChatState(),
        const ChatHydrate([ChatMessage(id: 's1', content: '历史')], 0),
      );
      expect(after.messages.single.id, 's1');
      expect(after.badge, ChatBadge.synced);
    });

    test('synced 清掉错误码', () {
      var state = chatReduce(const ChatState(), const ChatMarkError(1002));
      expect(state.errorCode, 1002);
      state = chatReduce(state, const ChatSynced());
      expect(state.errorCode, isNull);
      expect(state.badge, ChatBadge.synced);
    });
  });
}
