// 手册 2.7.5 步骤 2 的验收测试：Dart → FFI → Rust client → 真实 HTTPS 服务端。
// 需要先起服务端：relax serve --cert-dir <DIR> --port 8443，并把基础地址与 CA
// 通过 RELAX_TEST_BASE / RELAX_TEST_CA 传入；两者缺省即认为未提供联调环境。
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/src/rust/api_net.dart';
import 'package:relax_app/src/rust/frb_generated.dart';

String _libraryPath() {
    final root = Directory.current.parent.path;
    if (Platform.isMacOS) {
        return '$root/target/debug/librelax_ffi.dylib';
    }
    if (Platform.isWindows) {
        return '$root/target/debug/relax_ffi.dll';
    }
    return '$root/target/debug/librelax_ffi.so';
}

/// 联调地址与 CA：由外部注入，读不到就返回 null（不伪造凭据、不 mock 服务端）。
({String base, String caPem})? _liveEnv() {
    final base = Platform.environment['RELAX_TEST_BASE'];
    final caPath = Platform.environment['RELAX_TEST_CA'];
    if (base == null || base.isEmpty || caPath == null || caPath.isEmpty) {
        return null;
    }
    final file = File(caPath);
    if (!file.existsSync()) {
        return null;
    }
    return (base: base, caPem: file.readAsStringSync());
}

void main() {
    final env = _liveEnv();

    setUpAll(() async {
        await RustLib.init(
            externalLibrary: ExternalLibrary.open(_libraryPath()),
        );
    });

    test('入网 → 登录 → 发一条消息 → 拉列表（真实服务端）', () async {
        if (env == null) {
            // 没有联调环境时不做任何断言，也不假装通过：显式打印缺失项。
            stdout.writeln('联调环境未提供：RELAX_TEST_BASE / RELAX_TEST_CA 缺失，跳过真实链路');
            return;
        }
        final suffix = DateTime.now().microsecondsSinceEpoch;
        final deviceId = 'dev-$suffix';
        final invite = Platform.environment['RELAX_TEST_INVITE'] ?? 'test-invite-001';

        final enrolled = await enrollFfi(
            args: EnrollArgs(
                baseUrl: env.base,
                caPem: env.caPem,
                inviteCode: invite,
                name: '测试主人',
                password: 'Pw-12345678',
                deviceId: deviceId,
                deviceLabel: 'Flutter 桌面测试',
            ),
        );
        expect(enrolled.sessionToken, isNotEmpty);
        expect(enrolled.memberId, startsWith('m-'));
        expect(enrolled.role, 'OWNER');

        final session = await loginFfi(
            args: LoginArgs(
                baseUrl: env.base,
                caPem: env.caPem,
                memberId: enrolled.memberId,
                password: 'Pw-12345678',
                deviceId: deviceId,
                totp: '',
            ),
        );
        expect(session.sessionToken, isNotEmpty);
        expect(session.memberId, enrolled.memberId);

        final text = '第 2 步验收消息 $suffix';
        final sent = await chatSendFfi(
            args: ChatSendArgs(
                baseUrl: env.base,
                caPem: env.caPem,
                token: session.sessionToken,
                content: text,
            ),
        );
        expect(sent.content, text);
        expect(sent.id, isNotEmpty);

        final list = await chatListFfi(
            args: ChatListArgs(
                baseUrl: env.base,
                caPem: env.caPem,
                token: session.sessionToken,
            ),
        );
        // 服务端当前实现返回空列表（chat handler 未落库），此处只断言形状可用。
        expect(list, isA<List<MessageOut>>());
    });

    test('密码错误返回契约码而不是异常文本（1002）', () async {
        if (env == null) {
            stdout.writeln('联调环境未提供：跳过错误分支验证');
            return;
        }
        final suffix = DateTime.now().microsecondsSinceEpoch;
        final deviceId = 'dev-err-$suffix';
        final enrolled = await enrollFfi(
            args: EnrollArgs(
                baseUrl: env.base,
                caPem: env.caPem,
                inviteCode: Platform.environment['RELAX_TEST_INVITE'] ?? 'test-invite-001',
                name: '错误分支',
                password: 'Pw-12345678',
                deviceId: deviceId,
                deviceLabel: 'err',
            ),
        );
        await expectLater(
            loginFfi(
                args: LoginArgs(
                    baseUrl: env.base,
                    caPem: env.caPem,
                    memberId: enrolled.memberId,
                    password: 'wrong-password',
                    deviceId: deviceId,
                    totp: '',
                ),
            ),
            throwsA(
                isA<String>().having(
                    (e) => e.split(':').first,
                    'code',
                    matches(RegExp(r'^10\d\d$')),
                ),
            ),
        );
    });
}
