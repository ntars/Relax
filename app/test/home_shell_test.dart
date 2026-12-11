// 外壳 widget test：闸门分流 + 抽屉切屏 + 九屏注入。
// 九屏各自的分支已经有专属测试，这里只验证外壳把角色与替身网关正确地交给它们。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/auth_gateway.dart';
import 'package:relax_app/data/chat_gateway.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/auth_controller.dart';
import 'package:relax_app/state/chat_controller.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/ui/home/home_shell.dart';

const _session = SessionView(
  sessionToken: 'session-token',
  refreshToken: 'refresh-token',
  memberId: 'm-0001',
  memberName: '主人',
  role: 'OWNER',
);

class _StubAuth implements AuthGateway {
  @override
  Future<SessionView> login({
    required String memberId,
    required String password,
    required String deviceId,
    String totp = '',
  }) async =>
      _session;

  @override
  Future<SessionView> enroll({
    required String inviteCode,
    required String name,
    required String password,
    required String deviceId,
    required String deviceLabel,
  }) async =>
      _session;
}

class _StubList implements ListSource {
  final List<String> resources = <String>[];

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    resources.add(resource);
    return const <Map<String, dynamic>>[];
  }
}

class _StubChat implements ChatGateway {
  @override
  Future<List<MessageView>> list({required String token, String? cursor}) async =>
      const <MessageView>[];

  @override
  Future<int> markRead({required String token, required List<String> messageIds}) async =>
      0;

  @override
  Future<MessageView> send({required String token, required String content}) async {
    throw const ApiFailure(-1, 'STUB');
  }
}

Future<void> _pump(WidgetTester tester, _StubList list) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authGatewayProvider.overrideWithValue(_StubAuth()),
        listGatewayProvider.overrideWithValue(list),
        chatGatewayProvider.overrideWithValue(_StubChat()),
      ],
      child: const MaterialApp(home: AuthGate()),
    ),
  );
}

Future<void> _login(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('memberId')), 'm-0001');
  await tester.enterText(find.byKey(const Key('password')), 'Pw-12345678');
  await tester.tap(find.byKey(const Key('submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('未登录停在认证屏', (tester) async {
    await _pump(tester, _StubList());
    expect(find.byKey(const Key('homeShell')), findsNothing);
    expect(find.byKey(const Key('submit')), findsOneWidget);
  });

  testWidgets('登录成功换到九屏外壳', (tester) async {
    final list = _StubList();
    await _pump(tester, list);
    await _login(tester);
    expect(find.byKey(const Key('homeShell')), findsOneWidget);
    expect(find.byKey(const Key('homeTitle')), findsOneWidget);
    // 外壳一次建九屏，各自的列表请求都该打到自己的资源名上。
    expect(list.resources.toSet(), contains('news'));
    expect(list.resources.toSet(), contains('announcements'));
  });

  testWidgets('抽屉列出九项并能切屏', (tester) async {
    await _pump(tester, _StubList());
    await _login(tester);
    await tester.tap(find.byKey(const Key('homeMenu')));
    await tester.pumpAndSettle();
    // 抽屉是懒加载列表，先看首屏能看到的六项，再滚到底确认第九项也在。
    for (var i = 0; i < 6; i++) {
      expect(find.byKey(Key('homeNav_$i')), findsOneWidget);
    }
    await tester.scrollUntilVisible(
      find.byKey(const Key('homeNav_8')),
      120,
      scrollable: find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.byKey(const Key('homeNav_8')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('homeNav_4')),
      -120,
      scrollable: find.descendant(
        of: find.byType(Drawer),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const Key('homeNav_4')));
    await tester.pumpAndSettle();
    expect(find.text('文件'), findsWidgets);
    expect(find.byKey(const Key('homeTitle')), findsOneWidget);
  });
}
