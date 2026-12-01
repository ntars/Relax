// 设置屏 / 状态屏 widget test：纯状态注入 + 会话替身，不触网也不 mock 服务端。
// 覆盖：身份与角色、能力开关显隐、离线横幅、回收站恢复/清空、审计可见性、
// 状态入口跳转，以及状态屏三行 + 五态角标与横幅。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/auth_gateway.dart';
import 'package:relax_app/state/auth_controller.dart';
import 'package:relax_app/state/auth_state.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/state/settings_state.dart';
import 'package:relax_app/state/status_state.dart';
import 'package:relax_app/ui/settings/settings_screen.dart';
import 'package:relax_app/ui/settings/status_screen.dart';

const _ownerSession = SessionView(
  sessionToken: 'session-token',
  refreshToken: 'refresh-token',
  memberId: 'm-0001',
  memberName: '主人',
  role: 'OWNER',
);

const _guestSession = SessionView(
  sessionToken: 'guest-token',
  refreshToken: 'guest-refresh',
  memberId: 'm-0009',
  memberName: '客人',
  role: 'GUEST',
);

/// 会话替身：AuthController.session 是可变字段，测试直接在 build 里塞值。
class _StubAuth extends AuthController {
  _StubAuth(this._view);

  final SessionView? _view;

  @override
  AuthState build() {
    session = _view;
    // 用 done 起步，退出登录后才能观察到 credentials 的差异。
    return const AuthState(stage: AuthStage.done);
  }
}

Future<void> _pumpSettings(
  WidgetTester tester, {
  SessionView? session = _ownerSession,
  SettingsState state = const SettingsState(),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authControllerProvider.overrideWith(() => _StubAuth(session)),
      ],
      child: MaterialApp(home: SettingsScreen(initialState: state)),
    ),
  );
  await tester.pumpAndSettle();
}

const _recycleTwo = <RecycleItem>[
  RecycleItem(id: 'f1', name: 'a.jpg', recycledAt: '2026-11-01T00:00:00Z'),
  RecycleItem(id: 'f2', name: 'b.jpg', recycledAt: '2026-11-02T00:00:00Z'),
];

const _auditOne = <AuditEntry>[
  AuditEntry(
    id: 1,
    actorId: 'owner',
    action: 'backup',
    targetType: 'system',
    targetId: 'b1',
    createdAt: '2026-11-01T00:00:00Z',
  ),
];

void main() {
  group('设置屏', () {
    testWidgets('显示当前身份与角色', (tester) async {
      await _pumpSettings(tester);
      expect(find.byKey(const Key('settingsMember')), findsOneWidget);
      expect(find.text('主人'), findsOneWidget);
      expect(find.text('主人（OWNER）'), findsOneWidget);
    });

    testWidgets('OWNER 能看到审计与清空能力开关', (tester) async {
      await _pumpSettings(tester);
      expect(
        find.byKey(const ValueKey<String>('cap_read_audit_log')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('cap_clear_recycle_bin')),
        findsOneWidget,
      );
    });

    testWidgets('GUEST 只看到读文件这类公开能力开关', (tester) async {
      await _pumpSettings(tester, session: _guestSession);
      expect(
        find.byKey(const ValueKey<String>('cap_read_audit_log')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('cap_clear_recycle_bin')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('cap_read_files')),
        findsOneWidget,
      );
    });

    testWidgets('MEMBER 看不到回收站与审计区', (tester) async {
      const member = SessionView(
        sessionToken: 't',
        refreshToken: 'r',
        memberId: 'm-0002',
        memberName: '成员甲',
        role: 'MEMBER',
      );
      await _pumpSettings(tester, session: member);
      expect(find.text('回收站（保留 30 天）'), findsNothing);
      expect(find.text('审计日志（只读，保留 180 天）'), findsNothing);
    });

    testWidgets('退出登录清掉会话并显示未登录', (tester) async {
      await _pumpSettings(tester);
      await tester.ensureVisible(find.byKey(const Key('settingsLogout')));
      await tester.tap(find.byKey(const Key('settingsLogout')));
      await tester.pumpAndSettle();
      expect(find.text('未登录'), findsOneWidget);
      expect(find.text('访客（GUEST）'), findsOneWidget);
    });

    testWidgets('离线角标渲染离线横幅', (tester) async {
      await _pumpSettings(
        tester,
        state: const SettingsState(badge: ChatBadge.offline),
      );
      expect(find.byKey(const Key('settingsOfflineBanner')), findsOneWidget);
      expect(find.text('服务端离线，内容已存本地'), findsWidgets);
    });

    testWidgets('错误码横幅只认 code', (tester) async {
      await _pumpSettings(
        tester,
        state: const SettingsState(badge: ChatBadge.error, errorCode: 5005),
      );
      expect(find.text('错误码 5005'), findsOneWidget);
    });

    testWidgets('回收站可恢复单条、可清空并显示动作提示', (tester) async {
      await _pumpSettings(
        tester,
        state: const SettingsState(recycle: _recycleTwo, role: Role.owner),
      );
      expect(find.text('a.jpg'), findsOneWidget);

      final restore = find.byKey(const ValueKey<String>('restore_f1'));
      await tester.ensureVisible(restore);
      await tester.tap(restore);
      await tester.pumpAndSettle();
      expect(find.text('a.jpg'), findsNothing);
      expect(find.text('已恢复'), findsOneWidget);

      final clear = find.byKey(const Key('settingsClearRecycle'));
      await tester.ensureVisible(clear);
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(find.text('b.jpg'), findsNothing);
      expect(find.byKey(const Key('settingsRecycleEmpty')), findsOneWidget);
      expect(find.text('回收站已清空'), findsOneWidget);
    });

    testWidgets('审计条目对 OWNER 只读展示', (tester) async {
      await _pumpSettings(tester, state: const SettingsState(audit: _auditOne));
      expect(find.text('backup · owner'), findsOneWidget);
      expect(find.textContaining('system/b1'), findsOneWidget);
    });

    testWidgets('状态子区域入口跳到状态屏', (tester) async {
      await _pumpSettings(tester);
      final entry = find.byKey(const Key('settingsStatusEntry'));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('statusBadge')), findsOneWidget);
      expect(find.byKey(const Key('statusRows')), findsOneWidget);
    });
  });

  group('状态屏', () {
    const healthy = ServerStatusInfo(
      ok: true,
      complete: true,
      degradedCount: 0,
      version: '0.1.0',
      contractVersion: '1.0.0',
      certDaysRemaining: 300,
    );

    testWidgets('三行详情 + 正常角标', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: StatusScreen(state: ServerStatusState(info: healthy)),
        ),
      );
      expect(find.byKey(const Key('statusBadge')), findsOneWidget);
      expect(find.text('服务端正常'), findsOneWidget);
      expect(find.text('已连接'), findsOneWidget);
      expect(find.text('剩余 300 天'), findsOneWidget);
      expect(find.text('1.0.0'), findsOneWidget);
    });

    testWidgets('info.ok=false 渲染离线横幅与不可达', (tester) async {
      const offline = ServerStatusInfo(
        ok: false,
        complete: false,
        degradedCount: 1,
        version: '0.1.0',
        contractVersion: '1.0.0',
      );
      final state = serverStatusReduce(
        const ServerStatusState(),
        const StatusLoaded(offline),
      );
      await tester.pumpWidget(MaterialApp(home: StatusScreen(state: state)));
      expect(find.text('不可达'), findsOneWidget);
      expect(find.byKey(const Key('statusOfflineBanner')), findsOneWidget);
      expect(find.text('服务端离线，内容已存本地'), findsWidgets);
    });

    testWidgets('complete=false 的 degraded 文案进缺口横幅', (tester) async {
      final state = serverStatusReduce(
        const ServerStatusState(),
        const StatusLoaded(
          ServerStatusInfo(
            ok: true,
            complete: false,
            degradedCount: 2,
            version: '0.1.0',
            contractVersion: '1.0.0',
          ),
        ),
      );
      await tester.pumpWidget(MaterialApp(home: StatusScreen(state: state)));
      expect(find.byKey(const Key('statusGapBanner')), findsOneWidget);
      expect(find.textContaining('2 项降级'), findsOneWidget);
    });

    testWidgets('无详情时三行显示未知与未配置', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: StatusScreen()));
      expect(find.text('未知'), findsWidgets);
      expect(find.text('未配置'), findsOneWidget);
    });

    testWidgets('错误码横幅与重新检查回调', (tester) async {
      var reloads = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatusScreen(
            state: const ServerStatusState(
              badge: ChatBadge.error,
              errorCode: 5001,
            ),
            onReload: () => reloads++,
          ),
        ),
      );
      expect(find.text('错误码 5001'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('statusReload')));
      await tester.tap(find.byKey(const Key('statusReload')));
      expect(reloads, 1);
    });
  });
}
