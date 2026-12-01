// 认证屏 widget test：用不触网的 Gateway 替身驱动各分支，验证"错误码 → 渲染哪一屏"。
// 真实链路在 test/net_contract_test.dart 里对着活服务端跑，这里只测界面分支。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/contract/error_codes.dart';
import 'package:relax_app/data/auth_gateway.dart';
import 'package:relax_app/state/auth_controller.dart';
import 'package:relax_app/ui/auth/auth_screen.dart';

const _session = SessionView(
  sessionToken: 'session-token',
  refreshToken: 'refresh-token',
  memberId: 'm-0001',
  memberName: '主人',
  role: 'OWNER',
);

class _StubGateway implements AuthGateway {
  _StubGateway({this.loginCode, this.enrollCode});

  final int? loginCode;
  final int? enrollCode;
  int loginCalls = 0;
  int enrollCalls = 0;
  String? lastMemberId;
  String? lastPassword;
  String? lastTotp;

  @override
  Future<SessionView> login({
    required String memberId,
    required String password,
    required String deviceId,
    String totp = '',
  }) async {
    loginCalls++;
    lastMemberId = memberId;
    lastPassword = password;
    lastTotp = totp;
    if (loginCode != null) {
      throw AuthFailure(loginCode!, 'STUB');
    }
    return _session;
  }

  @override
  Future<SessionView> enroll({
    required String inviteCode,
    required String name,
    required String password,
    required String deviceId,
    required String deviceLabel,
  }) async {
    enrollCalls++;
    if (enrollCode != null) {
      throw AuthFailure(enrollCode!, 'STUB');
    }
    return _session;
  }
}

Future<void> _pump(WidgetTester tester, AuthGateway gateway) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [authGatewayProvider.overrideWithValue(gateway)],
      child: const MaterialApp(home: AuthScreen()),
    ),
  );
}

Future<void> _submitCredentials(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('memberId')), 'm-0001');
  await tester.enterText(find.byKey(const Key('password')), 'Pw-12345678');
  await tester.tap(find.byKey(const Key('submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('登录成功进「已登录」', (tester) async {
    final gateway = _StubGateway();
    await _pump(tester, gateway);
    await _submitCredentials(tester);
    expect(gateway.loginCalls, 1);
    expect(find.byKey(const Key('authDone')), findsOneWidget);
  });

  testWidgets('1003 切到二次验证屏', (tester) async {
    await _pump(tester, _StubGateway(loginCode: AuthErrorCode.totpRequired));
    await _submitCredentials(tester);
    expect(find.byKey(const Key('totpStage')), findsOneWidget);
  });

  testWidgets('1003 后提交验证码复用原凭据', (tester) async {
    final gateway = _StubGateway(loginCode: AuthErrorCode.totpRequired);
    await _pump(tester, gateway);
    await _submitCredentials(tester);
    expect(find.byKey(const Key('totpStage')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('totp')), '123456');
    await tester.tap(find.byKey(const Key('submitTotp')));
    await tester.pumpAndSettle();
    expect(gateway.loginCalls, 2);
    expect(gateway.lastMemberId, 'm-0001');
    expect(gateway.lastPassword, 'Pw-12345678');
    expect(gateway.lastTotp, '123456');
  });

  testWidgets('1008 切到入网屏', (tester) async {
    await _pump(tester, _StubGateway(loginCode: AuthErrorCode.deviceUnbound));
    await _submitCredentials(tester);
    expect(find.byKey(const Key('bindStage')), findsOneWidget);
  });

  testWidgets('1002 显示契约文案并可返回登录', (tester) async {
    await _pump(tester, _StubGateway(loginCode: AuthErrorCode.badCredentials));
    await _submitCredentials(tester);
    expect(find.byKey(const Key('errorText')), findsOneWidget);
    expect(find.text('密码错误，检查后重试'), findsOneWidget);
    await tester.tap(find.byKey(const Key('backToLogin')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('submit')), findsOneWidget);
  });

  testWidgets('1005 邀请码无效留在绑定屏并报文案', (tester) async {
    final gateway = _StubGateway(
      loginCode: AuthErrorCode.deviceUnbound,
      enrollCode: AuthErrorCode.inviteInvalid,
    );
    await _pump(tester, gateway);
    await _submitCredentials(tester);
    await tester.enterText(find.byKey(const Key('inviteCode')), 'bad-code');
    await tester.enterText(find.byKey(const Key('name')), '新成员');
    await tester.enterText(find.byKey(const Key('newPassword')), 'Pw-12345678');
    await tester.tap(find.byKey(const Key('submitEnroll')));
    await tester.pumpAndSettle();
    expect(gateway.enrollCalls, 1);
    expect(find.byKey(const Key('bindStage')), findsOneWidget);
    expect(find.text('邀请码无效或已过期'), findsOneWidget);
  });

  testWidgets('入网成功后进「已登录」', (tester) async {
    final gateway = _StubGateway(loginCode: AuthErrorCode.deviceUnbound);
    await _pump(tester, gateway);
    await _submitCredentials(tester);
    await tester.enterText(find.byKey(const Key('inviteCode')), 'test-invite-001');
    await tester.enterText(find.byKey(const Key('name')), '新成员');
    await tester.enterText(find.byKey(const Key('newPassword')), 'Pw-12345678');
    await tester.tap(find.byKey(const Key('submitEnroll')));
    await tester.pumpAndSettle();
    expect(gateway.enrollCalls, 1);
    expect(find.byKey(const Key('authDone')), findsOneWidget);
  });
}
