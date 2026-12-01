// 认证状态机单测：与 ui/src/screens/auth/reducer.test.ts 一一对应。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/contract/error_codes.dart';
import 'package:relax_app/state/auth_state.dart';

void main() {
  group('authReduce', () {
    test('初始状态是凭据页且不忙', () {
      const state = AuthState.initial();
      expect(state.stage, AuthStage.credentials);
      expect(state.errorCode, isNull);
      expect(state.busy, isFalse);
    });

    test('submit 置 busy 并清掉上次错误', () {
      const before = AuthState(stage: AuthStage.error, errorCode: 1002);
      final after = authReduce(before, const AuthSubmit());
      expect(after.busy, isTrue);
      expect(after.errorCode, isNull);
      expect(after.stage, AuthStage.error);
    });

    test('1003 进二次验证', () {
      final after = authReduce(
        const AuthState.initial(),
        const AuthFailed(AuthErrorCode.totpRequired),
      );
      expect(after.stage, AuthStage.totp);
      expect(after.errorCode, AuthErrorCode.totpRequired);
      expect(after.busy, isFalse);
    });

    test('1005 与 1008 都进入网绑定', () {
      for (final code in [AuthErrorCode.inviteInvalid, AuthErrorCode.deviceUnbound]) {
        final after = authReduce(const AuthState.initial(), AuthFailed(code));
        expect(after.stage, AuthStage.bind, reason: 'code=$code');
      }
    });

    test('其它错误码落到错误页', () {
      final after = authReduce(
        const AuthState.initial(),
        const AuthFailed(AuthErrorCode.badCredentials),
      );
      expect(after.stage, AuthStage.error);
    });

    test('成功进 done，reset 回到初始', () {
      final ok = authReduce(const AuthState.initial(), const AuthSucceeded());
      expect(ok.stage, AuthStage.done);
      final reset = authReduce(ok, const AuthReset());
      expect(reset, const AuthState.initial());
    });
  });
}
