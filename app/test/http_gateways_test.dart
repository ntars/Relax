// Web 数据层单测：传输用一个内存 http.Client，不连服务端也不伪造业务层。
// 验的是"信封与错误码怎么解"——这正是 Web 与 FFI 两条路径必须一致的部分。
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:relax_app/data/api_failure.dart';
import 'package:relax_app/data/http_gateways.dart';
import 'package:relax_app/data/http_transport.dart';

HttpTransport _transport(MockClient client) =>
    HttpTransport(baseUrl: 'https://relax.test', client: client);

/// 默认 Response 按 latin1 编码，中文会炸；统一用 UTF-8 字节构造。
http.Response _json(Object body, int status) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

void main() {
  test('登录成功时从信封里取出会话与成员', () async {
    final gateway = HttpAuthGateway(
      transport: _transport(
        MockClient((request) async {
          expect(request.url.path, '/api/v1/auth/login');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['memberId'], 'm-1');
          expect(body['totp'], isNull);
          return _json({
              'ok': true,
              'data': {
                'sessionToken': 'st-1',
                'refreshToken': 'rt-1',
                'member': {'id': 'm-1', 'name': '阿甲', 'role': 'OWNER'},
              },
            }, 200);
        }),
      ),
    );

    final session = await gateway.login(
      memberId: 'm-1',
      password: 'Pw-12345678',
      deviceId: 'dev-1',
    );

    expect(session.sessionToken, 'st-1');
    expect(session.refreshToken, 'rt-1');
    expect(session.memberId, 'm-1');
    expect(session.role, 'OWNER');
  });

  test('认证失败按契约码抛 ApiFailure 而不是文本', () async {
    final gateway = HttpAuthGateway(
      transport: _transport(
        MockClient(
          (_) async => _json({
              'ok': false,
              'error': {'code': 1002, 'name': 'BAD_CREDENTIALS'},
            }, 401),
        ),
      ),
    );

    await expectLater(
      gateway.login(memberId: 'm-1', password: 'x', deviceId: 'dev-1'),
      throwsA(isA<ApiFailure>().having((f) => f.code, 'code', 1002)),
    );
  });

  test('非 JSON 的错误体回落成 -1，不冒充契约错误', () async {
    final gateway = HttpAuthGateway(
      transport: _transport(
        MockClient((_) async => http.Response.bytes(utf8.encode('<html>502</html>'), 502)),
      ),
    );

    await expectLater(
      gateway.login(memberId: 'm-1', password: 'x', deviceId: 'dev-1'),
      throwsA(isA<ApiFailure>().having((f) => f.code, 'code', -1)),
    );
  });

  test('发消息解析裸响应（chat 路由不套信封）', () async {
    final gateway = HttpChatGateway(
      transport: _transport(
        MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer st-1');
          return _json({
              'id': 'msg-1',
              'content': '晚上吃什么',
              'sender_id': 'm-1',
              'created_at': '2026-12-01T10:00:00Z',
            }, 200);
        }),
      ),
    );

    final message = await gateway.send(token: 'st-1', content: '晚上吃什么');
    expect(message.id, 'msg-1');
    expect(message.senderId, 'm-1');
  });

  test('列表按 arrayKey 取数组，形状不符抛 -1', () async {
    final ok = HttpListSource(
      transport: _transport(
        MockClient(
          (_) async => _json({
              'announcements': [
                {'id': 'a-1', 'title': '停水'},
              ],
            }, 200),
        ),
      ),
    );
    expect(
      await ok.list('announcements', token: 'st-1', arrayKey: 'announcements'),
      [
        {'id': 'a-1', 'title': '停水'},
      ],
    );

    final bad = HttpListSource(
      transport: _transport(
        MockClient((_) async => _json({'items': []}, 200)),
      ),
    );
    await expectLater(
      bad.list('announcements', token: 'st-1', arrayKey: 'announcements'),
      throwsA(isA<ApiFailure>().having((f) => f.code, 'code', -1)),
    );
  });
}
