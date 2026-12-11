// 聊天屏 widget test：发送成功进列表、失败亮离线角标、空输入不发请求。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/chat_gateway.dart';
import 'package:relax_app/state/chat_controller.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/ui/chat/chat_screen.dart';

class _StubChat implements ChatGateway {
  _StubChat({this.failCode});

  final int? failCode;
  int sends = 0;

  @override
  Future<MessageView> send({
    required String token,
    required String content,
  }) async {
    sends++;
    if (failCode != null) {
      throw ApiFailure(failCode!, 'STUB');
    }
    return MessageView(
      id: 'srv-1',
      content: content,
      senderId: 'm-1',
      createdAt: '2026-01-01T00:00:00Z',
    );
  }

  @override
  Future<List<MessageView>> list({required String token, String? cursor}) async =>
      const [];

  @override
  Future<int> markRead({required String token, required List<String> messageIds}) async =>
      0;
}

Future<void> _pump(WidgetTester tester, ChatGateway gateway) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [chatGatewayProvider.overrideWithValue(gateway)],
      child: const MaterialApp(home: ChatScreen()),
    ),
  );
}

void main() {
  testWidgets('发送成功后消息留在列表且角标回到已同步', (tester) async {
    final gateway = _StubChat();
    await _pump(tester, gateway);
    await tester.enterText(find.byKey(const Key('chatInput')), '晚上吃什么');
    await tester.tap(find.byKey(const Key('chatSend')));
    await tester.pumpAndSettle();
    expect(gateway.sends, 1);
    expect(find.text('晚上吃什么'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
  });

  testWidgets('失败时角标变离线', (tester) async {
    await _pump(tester, _StubChat(failCode: ChatErrorCode.serverUnreachable));
    await tester.enterText(find.byKey(const Key('chatInput')), '在吗');
    await tester.tap(find.byKey(const Key('chatSend')));
    await tester.pumpAndSettle();
    expect(find.text('离线'), findsOneWidget);
  });

  testWidgets('空输入不发请求', (tester) async {
    final gateway = _StubChat();
    await _pump(tester, gateway);
    await tester.tap(find.byKey(const Key('chatSend')));
    await tester.pumpAndSettle();
    expect(gateway.sends, 0);
    expect(find.byKey(const Key('chatEmpty')), findsOneWidget);
  });
}
