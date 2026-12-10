// 认证屏：与 ui/src/screens/auth/ 等价——一个状态机决定渲染哪一屏。
// ui 层只读 state，不直接调 FFI（手册 2.7.3）。
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../contract/error_codes.dart';
import '../../state/auth_controller.dart';
import '../../state/auth_state.dart';

class AuthScreen extends ConsumerWidget {
  const AuthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(authControllerProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Relax')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: switch (state.stage) {
              AuthStage.credentials => const _CredentialsForm(),
              AuthStage.totp => const _TotpForm(),
              AuthStage.bind => const _BindForm(),
              AuthStage.error => _ErrorView(code: state.errorCode),
              AuthStage.done => const _DoneView(),
            },
          ),
        ),
      ),
    );
  }
}

class _CredentialsForm extends ConsumerStatefulWidget {
  const _CredentialsForm();

  @override
  ConsumerState<_CredentialsForm> createState() => _CredentialsFormState();
}

class _CredentialsFormState extends ConsumerState<_CredentialsForm> {
  final _memberId = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _memberId.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final controller = ref.read(authControllerProvider.notifier);
    final deviceId = ref.read(deviceIdProvider);
    await controller.login(
      memberId: _memberId.text.trim(),
      password: _password.text,
      deviceId: deviceId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final busy = state.busy;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('登录', style: TextStyle(fontSize: 22)),
        const SizedBox(height: 16),
        TextField(
          key: const Key('memberId'),
          controller: _memberId,
          decoration: const InputDecoration(labelText: '成员 ID'),
        ),
        TextField(
          key: const Key('password'),
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: '密码'),
        ),
        if (kIsWeb) ...[
          const SizedBox(height: 8),
          const Text(
            'Web 端由浏览器直连服务端，不校验证书指纹；桌面与移动端走内嵌 CA 校验。',
            key: Key('webPinNotice'),
            style: TextStyle(fontSize: 12),
          ),
        ],
        const SizedBox(height: 16),
        // 上次登录的用户快速入口（仅复用 memberId，不自动调 refresh）
        if (state.stage == AuthStage.credentials) ...[
          OutlinedButton(
            onPressed: busy ? null : () {
              _memberId.text = ref.read(authControllerProvider.notifier).getLastMemberId() ?? '';
              // 不自动提交密码，用户点一次登录即可
            },
            child: Text(ref.read(authControllerProvider.notifier).getLastMemberId() != null
                ? '上次登录：${ref.read(authControllerProvider.notifier).getLastMemberId()}'
                : ''),
          ),
        ],
        FilledButton(
          key: const Key('submit'),
          onPressed: busy ? null : _submit,
          child: Text(busy ? '正在登录…' : '登录'),
        ),
      ],
    );
  }
}

class _TotpForm extends ConsumerStatefulWidget {
  const _TotpForm();

  @override
  ConsumerState<_TotpForm> createState() => _TotpFormState();
}

class _TotpFormState extends ConsumerState<_TotpForm> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    // 凭据留在 controller 里：这一步只需要验证码，重填账号密码会在服务端被拒。
    await ref
        .read(authControllerProvider.notifier)
        .submitTotp(_code.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final busy = state.busy;
    return Column(
      key: const Key('totpStage'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('二次验证', style: TextStyle(fontSize: 22)),
        const SizedBox(height: 16),
        TextField(
          key: const Key('totp'),
          controller: _code,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: '6 位验证码'),
        ),
        if (state.errorCode != null) _InlineError(code: state.errorCode),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('submitTotp'),
          onPressed: busy ? null : _submit,
          child: const Text('验证'),
        ),
      ],
    );
  }
}

class _BindForm extends ConsumerStatefulWidget {
  const _BindForm();

  @override
  ConsumerState<_BindForm> createState() => _BindFormState();
}

class _BindFormState extends ConsumerState<_BindForm> {
  final _invite = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _invite.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    await ref.read(authControllerProvider.notifier).enroll(
          inviteCode: _invite.text.trim(),
          name: _name.text.trim(),
          password: _password.text,
          deviceId: ref.read(deviceIdProvider),
          deviceLabel: 'Flutter 客户端',
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(authControllerProvider);
    final busy = state.busy;
    return Column(
      key: const Key('bindStage'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('设备入网', style: TextStyle(fontSize: 22)),
        const SizedBox(height: 16),
        TextField(
          key: const Key('inviteCode'),
          controller: _invite,
          decoration: const InputDecoration(labelText: '邀请码'),
        ),
        TextField(
          key: const Key('name'),
          controller: _name,
          decoration: const InputDecoration(labelText: '昵称'),
        ),
        TextField(
          key: const Key('newPassword'),
          controller: _password,
          obscureText: true,
          decoration: const InputDecoration(labelText: '密码（至少 10 位）'),
        ),
        if (state.errorCode != null) _InlineError(code: state.errorCode),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('submitEnroll'),
          onPressed: busy ? null : _submit,
          child: const Text('入网'),
        ),
      ],
    );
  }
}

/// 表单内的错误行：这两屏留在原位，所以在按钮上方就地报错，而不是切到整屏错误。
class _InlineError extends StatelessWidget {
  const _InlineError({required this.code});

  final int? code;

  @override
  Widget build(BuildContext context) {
    final text = allErrorMessages[code] ?? '认证失败，稍后再试';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(text, key: const Key('inlineError')),
    );
  }
}

class _ErrorView extends ConsumerWidget {
  const _ErrorView({required this.code});

  final int? code;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = allErrorMessages[code] ?? '认证失败，稍后再试';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, key: const Key('errorText')),
        const SizedBox(height: 16),
        OutlinedButton(
          key: const Key('backToLogin'),
          onPressed: () => ref.read(authControllerProvider.notifier).reset(),
          child: const Text('返回登录'),
        ),
      ],
    );
  }
}

class _DoneView extends StatelessWidget {
  const _DoneView();

  @override
  Widget build(BuildContext context) {
    return const Text('已登录', key: Key('authDone'));
  }
}
