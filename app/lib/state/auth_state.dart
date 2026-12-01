// 认证流程状态机：与 ui/src/screens/auth/reducer.ts 逐分支等价（手册 8.4）。
// 纯函数、无 IO，可直接单测；分支只认错误码，不读错误文案（手册 3.2）。
import '../contract/error_codes.dart';

enum AuthStage { credentials, totp, bind, done, error }

class AuthState {
  const AuthState({
    required this.stage,
    this.errorCode,
    this.busy = false,
  });

  const AuthState.initial()
      : stage = AuthStage.credentials,
        errorCode = null,
        busy = false;

  final AuthStage stage;
  final int? errorCode;
  final bool busy;

  AuthState copyWith({AuthStage? stage, int? errorCode, bool? busy}) {
    return AuthState(
      stage: stage ?? this.stage,
      errorCode: errorCode,
      busy: busy ?? this.busy,
    );
  }

  @override
  String toString() => 'AuthState($stage, code=$errorCode, busy=$busy)';

  @override
  bool operator ==(Object other) =>
      other is AuthState &&
      other.stage == stage &&
      other.errorCode == errorCode &&
      other.busy == busy;

  @override
  int get hashCode => Object.hash(stage, errorCode, busy);
}

sealed class AuthAction {
  const AuthAction();
}

class AuthSubmit extends AuthAction {
  const AuthSubmit();
}

class AuthFailed extends AuthAction {
  const AuthFailed(this.code);
  final int code;
}

class AuthSucceeded extends AuthAction {
  const AuthSucceeded();
}

class AuthReset extends AuthAction {
  const AuthReset();
}

AuthState authReduce(AuthState state, AuthAction action) {
  return switch (action) {
    AuthSubmit() => state.copyWith(errorCode: null, busy: true),
    AuthFailed(code: final code) => switch (code) {
        AuthErrorCode.totpRequired =>
          AuthState(stage: AuthStage.totp, errorCode: code),
        AuthErrorCode.inviteInvalid ||
        AuthErrorCode.deviceUnbound =>
          AuthState(stage: AuthStage.bind, errorCode: code),
        _ => AuthState(stage: AuthStage.error, errorCode: code),
      },
    AuthSucceeded() => const AuthState(stage: AuthStage.done),
    AuthReset() => const AuthState.initial(),
  };
}
