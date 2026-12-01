// 认证相关错误码：数值必须与 contracts/error-codes.json 一致。
// 生成物只覆盖 ui/src/gen；Dart 侧在 check-flutter 落地前先手抄，改动契约时要同步这里。
class AuthErrorCode {
  const AuthErrorCode._();

  static const int badCredentials = 1002;
  static const int totpRequired = 1003;
  static const int inviteInvalid = 1005;
  static const int deviceUnbound = 1008;
}

/// 契约里的错误文案（手册 3.2：界面只展示 action/message，分支只认 code）。
const Map<int, String> authErrorMessages = <int, String>{
  AuthErrorCode.badCredentials: '密码错误，检查后重试',
  AuthErrorCode.totpRequired: '需要二次验证',
  AuthErrorCode.inviteInvalid: '邀请码无效或已过期',
  AuthErrorCode.deviceUnbound: '这台设备还没绑定，需要先入网',
};
