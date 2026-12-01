// 公告屏 widget test：列表/空态/错误态/离线角标/已读交互。
// 服务端用文件内的 ListSource 替身替换，不 mock FFI，也不触网。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/ui/announcements/announcements_screen.dart';

class _StubListSource implements ListSource {
  _StubListSource({this.rows = const [], this.failCode});

  final List<Map<String, dynamic>> rows;
  final int? failCode;
  int calls = 0;
  String? lastResource;
  String? lastArrayKey;

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls++;
    lastResource = resource;
    lastArrayKey = arrayKey;
    final code = failCode;
    if (code != null) {
      throw ApiFailure(code, 'STUB');
    }
    return rows;
  }
}

Future<void> _pump(WidgetTester tester, ListSource source) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [listGatewayProvider.overrideWithValue(source)],
      child: const MaterialApp(home: AnnouncementsScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> _row({
  required String id,
  required String title,
  String body = '正文',
  bool read = false,
  String createdAt = '',
}) {
  return {
    'id': id,
    'title': title,
    'body': body,
    'pinned': false,
    'read': read,
    'createdAt': createdAt,
    'attachmentIds': const <String>[],
  };
}

void main() {
  testWidgets('列表显示标题、摘要、时间，并按公告资源取数', (tester) async {
    final source = _StubListSource(
      rows: [
        _row(
          id: 'a1',
          title: '停水通知',
          body: '周六上午停水',
          createdAt: '2026-11-30 09:00',
        ),
        _row(id: 'a2', title: '缴费提醒', read: true),
      ],
    );
    await _pump(tester, source);

    expect(source.calls, 1);
    expect(source.lastResource, 'announcements');
    expect(source.lastArrayKey, 'announcements');
    expect(find.byKey(const Key('announcementsList')), findsOneWidget);
    expect(find.text('停水通知'), findsOneWidget);
    expect(find.text('周六上午停水'), findsOneWidget);
    expect(find.text('2026-11-30 09:00'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
    expect(find.byKey(const Key('announcementsUnreadCount')), findsOneWidget);
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester, _StubListSource());

    expect(find.byKey(const Key('announcementsEmpty')), findsOneWidget);
    expect(find.byKey(const Key('announcementsList')), findsNothing);
  });

  testWidgets('不可恢复错误显示错误态', (tester) async {
    await _pump(tester, _StubListSource(failCode: 1006));

    expect(find.byKey(const Key('announcementsError')), findsOneWidget);
    expect(find.text('公告加载失败（1006）'), findsOneWidget);
    expect(find.text('错误'), findsOneWidget);
  });

  testWidgets('网络不可达只换离线角标，列表仍显示空态', (tester) async {
    await _pump(tester, _StubListSource(failCode: 3001));

    expect(find.text('服务端离线，内容已存本地'), findsOneWidget);
    expect(find.byKey(const Key('announcementsEmpty')), findsOneWidget);
    expect(find.byKey(const Key('announcementsError')), findsNothing);
  });

  testWidgets('点击未读公告后未读角标消失', (tester) async {
    await _pump(
      tester,
      _StubListSource(rows: [_row(id: 'a1', title: '停水通知')]),
    );
    expect(find.byKey(const Key('announcementsUnreadCount')), findsOneWidget);

    await tester.tap(find.text('停水通知'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('announcementsUnreadCount')), findsNothing);
  });
}
