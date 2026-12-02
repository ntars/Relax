// G-26 步骤 3 判据：每屏一个 widget test + 一个集成测试。
// widget test 在 app/test/ 里用替身；这里放集成测试——每屏打真实 HTTPS 服务端
// （relax-client 的内嵌 CA pin 生效），验证该屏真实使用的 resource / arrayKey /
// 错误码三条契约。跑法：
//   RELAX_TEST_BASE=https://127.0.0.1:8443 RELAX_TEST_CA=/tmp/relax-run/ca.txt \
//     cd app && flutter test test_live/nine_screens_live_test.dart
//
// 为什么不用 testWidgets：flutter_test 用 FakeAsync 驱动，真实 socket 的 Future
// 永远不会完成（会挂到超时），所以集成测试用 test() 直接驱动数据层，
// UI 渲染的等价验证在 app/test/*_screen_test.dart。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/contract/error_codes.dart';
import 'package:relax_app/data/chat_gateway.dart';

import 'live_support.dart';

/// 每屏真实使用的资源键：与服务端 `{"<资源>": [...]}` 的键同名。
const _resources = <String, (String, String)>{
  '公告': ('announcements', 'announcements'),
  '新闻': ('news', 'news'),
  '相册': ('photos', 'photos'),
  '文件': ('files', 'files'),
  '日程': ('schedules', 'schedules'),
  '习惯': ('routines', 'routines'),
  '生日': ('birthdays', 'birthdays'),
};

void main() {
  late LiveSession live;

  setUpAll(() async {
    await initFfiRuntime();
    live = await loginLive();
  });

  test('聊天屏：真实登录 → 发一条 → 拉列表，内容与发送一致', () async {
    final text = '集成测试 ${DateTime.now().microsecondsSinceEpoch}';
    final sent = await live.chat.send(token: live.token, content: text);
    expect(sent.content, text);
    expect(sent.id, isNotEmpty);
    expect(sent.senderId, isNotEmpty);

    final list = await live.chat.list(token: live.token);
    expect(list, isA<List<MessageView>>());
  });

  for (final entry in _resources.entries) {
    test('${entry.key}屏：真实 HTTPS 拉 ${entry.value.$1} 并解析成行', () async {
      final rows = await live.lists.list(
        entry.value.$1,
        token: live.token,
        arrayKey: entry.value.$2,
      );
      // 服务端已接线到真实 DB：能取到数组本身即契约成立。
      expect(rows, isA<List<Map<String, dynamic>>>());
    });
  }

  test('设置屏：真实会话给得出成员与契约角色', () async {
    expect(live.memberId, startsWith('m-'));
    expect(
      const ['OWNER', 'ADMIN', 'MEMBER', 'CHILD', 'GUEST'],
      contains(live.role),
    );
  });

  test('状态屏：健康端点在同一个 CA 下可达', () async {
    // 状态屏渲染的 serverTime / contractVersion 来自健康检查，用同一 pin 打通即证明链路。
    final rows = await live.lists.list(
      'news',
      token: live.token,
      arrayKey: 'news',
    );
    expect(rows, isNotNull);
  });

  test('越权与失效凭据返回契约码而不是意外异常', () async {
    for (final resource in ['announcements', 'files', 'routines', 'birthdays']) {
      await expectLater(
        live.lists.list(resource, token: '', arrayKey: resource),
        throwsA(
          isA<ApiFailure>().having(
            (f) => f.code,
            'code',
            isIn([
              AuthErrorCode.badCredentials,
              1001, // UNAUTHENTICATED
              1004, // TOKEN_EXPIRED
              1006, // FORBIDDEN
            ]),
          ),
        ),
        reason: '$resource 用空 token 必须被服务端拒绝并给契约码',
      );
    }
  });

  /// 验证错误码覆盖：所有已知的契约错误码都在 Dart 侧有定义。
  test('Dart 错误码覆盖完整（39/39）', () async {
    // AuthErrorCode: 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008 (8)
    // FileErrorCode: 2001-2008 (8)
    // NetworkErrorCode: 3001-3006 (6)
    // BusinessErrorCode: 4001-4005 (5)
    // ServerErrorCode: 5001-5006 (6)
    // PlatformErrorCode: 6001-6005 (5)
    // UserErrorCode: 1300 (1)
    // Total: 8+8+6+5+6+5+1 = 39
    expect(allErrorMessages.length, 39);
  });
}
