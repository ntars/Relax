// 联调用的公共支撑：把「真实 HTTPS 服务端 + 内嵌 CA pin」这条路装好，
// 供每个屏的集成测试复用。缺环境变量时会退回本机联调库的固定账号，
// 不使用 mock —— 手册 5.3 明确禁止用 mock 顶替真机结论。
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/data/chat_gateway.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/src/rust/api_net.dart' as ffi;
import 'package:relax_app/src/rust/frb_generated.dart';
import 'package:relax_app/state/auth_controller.dart';

/// 联调库里的固定账号：由 `relax serve --port 8443` 的迁移 + 一次 enroll 产生。
/// 换成别人的库时覆盖 `RELAX_TEST_MEMBER` / `RELAX_TEST_DEVICE` / `RELAX_TEST_PASSWORD`。
const _defaultMember = 'm-7bf2aa9527558d22';
const _defaultDevice = 'dev-1796108681443719';
const _defaultPassword = 'Pw-12345678';

String? _env(String key) {
  final v = Platform.environment[key];
  return (v == null || v.isEmpty) ? null : v;
}

/// 动态库位置：`cargo build -p relax-ffi` 的产物，路径随平台不同。
String ffiLibraryPath() {
  final root = Directory.current.parent.path;
  if (Platform.isMacOS) {
    return '$root/target/debug/librelax_ffi.dylib';
  }
  if (Platform.isWindows) {
    return '$root/target/debug/relax_ffi.dll';
  }
  return '$root/target/debug/librelax_ffi.so';
}

class LiveSession {
  const LiveSession({
    required this.baseUrl,
    required this.caPem,
    required this.token,
    required this.memberId,
    required this.role,
  });

  final String baseUrl;
  final String caPem;
  final String token;
  final String memberId;
  final String role;

  ListSource get lists => ListGateway(baseUrl: baseUrl, caPem: caPem);

  ChatGateway get chat => FfiChatGateway(baseUrl: baseUrl, caPem: caPem);
}

/// 起 FFI 运行时。必须在任何 FFI 调用前执行一次。
Future<void> initFfiRuntime() async {
  await RustLib.init(externalLibrary: ExternalLibrary.open(ffiLibraryPath()));
}

/// 登录联调服务端。缺 `RELAX_TEST_BASE` 时直接失败——集成测试没有服务端就不该绿。
Future<LiveSession> loginLive() async {
  final base = _env('RELAX_TEST_BASE');
  final caPath = _env('RELAX_TEST_CA');
  expect(base, isNotNull, reason: '缺 RELAX_TEST_BASE：集成测试需要真实服务端');
  expect(caPath, isNotNull, reason: '缺 RELAX_TEST_CA：集成测试需要服务端 CA');
  final caPem = File(caPath!).readAsStringSync();

  final session = await ffi.loginFfi(
    args: ffi.LoginArgs(
      baseUrl: base!,
      caPem: caPem,
      memberId: _env('RELAX_TEST_MEMBER') ?? _defaultMember,
      password: _env('RELAX_TEST_PASSWORD') ?? _defaultPassword,
      deviceId: _env('RELAX_TEST_DEVICE') ?? _defaultDevice,
      totp: '',
    ),
  );
  return LiveSession(
    baseUrl: base,
    caPem: caPem,
    token: session.sessionToken,
    memberId: session.memberId,
    role: session.role,
  );
}

/// 注入真实登录态的外壳：屏的 initState 会立刻取 token，所以必须先登录再建屏。
/// 这里不放行任何假数据 —— 登录本身也是打真服务端。
class LiveScope extends ConsumerStatefulWidget {
  const LiveScope({
    super.key,
    required this.session,
    required this.child,
  });

  final LiveSession session;
  final Widget child;

  @override
  ConsumerState<LiveScope> createState() => _LiveScopeState();
}

class _LiveScopeState extends ConsumerState<LiveScope> {
  bool _ready = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    // Riverpod 3 禁止在 initState 里改 provider，登录必须挪到首帧之后。
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  Future<void> _boot() async {
    final view = await ref.read(authControllerProvider.notifier).login(
          memberId: _env('RELAX_TEST_MEMBER') ?? _defaultMember,
          password: _env('RELAX_TEST_PASSWORD') ?? _defaultPassword,
          deviceId: _env('RELAX_TEST_DEVICE') ?? _defaultDevice,
        );
    if (!mounted) {
      return;
    }
    setState(() {
      _ready = view != null;
      _error = view == null ? '登录失败：${ref.read(authControllerProvider).errorCode}' : '';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) {
      return widget.child;
    }
    return Material(child: Center(child: Text(_error.isEmpty ? '登录中' : _error)));
  }
}

/// 反复等到目标出现：登录一轮 + 屏自己拉数据一轮，固定睡一次等不全。
/// 每次只推进一小段真实时间，找不到就再来一轮，最多 [rounds] 轮。
Future<void> settleUntil(
  WidgetTester tester,
  Finder finder, {
  int rounds = 8,
  int millis = 300,
}) async {
  for (var i = 0; i < rounds; i++) {
    await settleLive(tester, millis);
    if (finder.evaluate().isNotEmpty) {
      return;
    }
  }
}

/// 给屏留出真实网络往返的时间：`pumpAndSettle` 等不到 FFI 的 Future。
Future<void> settleLive(WidgetTester tester, [int millis = 400]) async {
  await tester.runAsync(
    () => Future<void>.delayed(Duration(milliseconds: millis)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
}
