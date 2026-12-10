// 认证控制器：把状态机接到数据层（Riverpod 3，Notifier）。
// 只做三件事：置 busy、调 gateway、把失败码交给纯函数决定下一屏。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/auth_gateway.dart';
import '../data/gateway_factory.dart';
import 'auth_state.dart';

/// 设备身份：每次启动生成一个 v4；绑定成功后服务端记住这台设备。
final deviceIdProvider = Provider<String>((ref) => const Uuid().v4());

/// 数据层入口：测试里用 override 换成不触网的替身，生产走 FFI。
final authGatewayProvider = Provider<AuthGateway>((ref) => createAuthGateway());

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  SessionView? session;

  // 1003 时服务端要的是"同一组凭据 + 验证码"，所以第一次登录的凭据必须留着；
  // 只存到内存，成功或失败后立即清掉，避免密码在进程里长期驻留。
  String? _pendingMemberId;
  String _pendingPassword = '';

  @override
  AuthState build() => const AuthState.initial();

  String? _lastMemberId;

  void reset() {
    session = null;
    _pendingMemberId = null;
    _pendingPassword = '';
    state = authReduce(state, const AuthReset());
  }

  void rememberLastMemberId(String memberId) {
    _lastMemberId = memberId.trim();
  }

  String? getLastMemberId() => _lastMemberId;

  /// 返回 null 表示失败；界面据 state.stage 决定渲染哪一屏。
  Future<SessionView?> login({
    required String memberId,
    required String password,
    required String deviceId,
    String totp = '',
  }) async {
    state = authReduce(state, const AuthSubmit());
    try {
      final view = await ref.read(authGatewayProvider).login(
            memberId: memberId,
            password: password,
            deviceId: deviceId,
            totp: totp,
          );
      session = view;
      _pendingMemberId = null;
      _pendingPassword = '';
      state = authReduce(state, const AuthSucceeded());
      // 记住上次成功登录的账号，用于快速入口（不落盘，仅内存）
      _lastMemberId = memberId.trim();
      return view;
    } on AuthFailure catch (failure) {
      // 需要二次验证时留着凭据，其余失败立即丢弃。
      if (failure.code == 1003) {
        _pendingMemberId = memberId;
        _pendingPassword = password;
      } else {
        _pendingMemberId = null;
        _pendingPassword = '';
      }
      state = authReduce(state, AuthFailed(failure.code));
      return null;
    }
  }

  /// 二次验证：复用第一次登录的成员与密码，只补验证码。
  /// 没有待验证凭据时直接按密码错误处理，不发一次注定失败的请求。
  Future<SessionView?> submitTotp(String code) {
    final memberId = _pendingMemberId;
    if (memberId == null) {
      state = authReduce(state, const AuthFailed(1002));
      return Future<SessionView?>.value();
    }
    return login(
      memberId: memberId,
      password: _pendingPassword,
      deviceId: ref.read(deviceIdProvider),
      totp: code,
    );
  }

  Future<SessionView?> enroll({
    required String inviteCode,
    required String name,
    required String password,
    required String deviceId,
    required String deviceLabel,
  }) async {
    state = authReduce(state, const AuthSubmit());
    try {
      final view = await ref.read(authGatewayProvider).enroll(
            inviteCode: inviteCode,
            name: name,
            password: password,
            deviceId: deviceId,
            deviceLabel: deviceLabel,
          );
      session = view;
      state = authReduce(state, const AuthSucceeded());
      return view;
    } on AuthFailure catch (failure) {
      state = authReduce(state, AuthFailed(failure.code));
      return null;
    }
  }
}
