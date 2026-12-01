// 新闻屏 widget test：用测试内的 ListSource 替身替换 provider，不碰网络与 FFI。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/ui/news/news_screen.dart';

const _rows = <Map<String, dynamic>>[
  {
    'id': 'n1',
    'title': '标题一',
    'source_url': 'https://a.example/feed.xml',
    'created_at': '2026-01-02T03:04:05Z',
    'state': 'unread',
  },
  {
    'id': 'n2',
    'title': '标题二',
    'source_url': 'https://b.example/feed.xml',
    'created_at': '2026-01-03T04:05:06Z',
    'state': 'read',
  },
];

class _StubList implements ListSource {
  _StubList({
    this.rows = const [],
    this.failCode,
    this.failTimes = 1,
  });

  final List<Map<String, dynamic>> rows;
  final int? failCode;
  final int failTimes;
  int calls = 0;
  final List<String> seen = [];

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls++;
    seen.add('$resource/$arrayKey/$token');
    final code = failCode;
    if (code != null && calls <= failTimes) {
      throw ApiFailure(code, 'STUB');
    }
    return rows;
  }
}

Future<void> _pump(WidgetTester tester, ListSource source, {String role = 'GUEST'}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [listGatewayProvider.overrideWithValue(source)],
      child: MaterialApp(home: NewsScreen(role: role)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('载入成功渲染标题、来源、时间与已同步角标', (tester) async {
    final source = _StubList(rows: _rows);
    await _pump(tester, source);
    expect(find.byKey(const Key('newsList')), findsOneWidget);
    expect(find.text('标题一'), findsOneWidget);
    expect(find.text('a.example · 2026-01-02 03:04'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
    expect(source.seen.single, 'news/news/');
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester, _StubList());
    expect(find.byKey(const Key('newsEmpty')), findsOneWidget);
    expect(find.byKey(const Key('newsList')), findsNothing);
  });

  testWidgets('3001 亮离线角标，重试后恢复列表', (tester) async {
    final source = _StubList(rows: _rows, failCode: 3001, failTimes: 1);
    await _pump(tester, source);
    expect(find.text('离线，稍后重试'), findsOneWidget);
    expect(find.byKey(const Key('newsRetry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('newsRetry')));
    await tester.pumpAndSettle();
    expect(source.calls, 2);
    expect(find.text('标题一'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
  });

  testWidgets('4004 源不可达也走离线横幅', (tester) async {
    await _pump(tester, _StubList(failCode: 4004));
    expect(find.text('离线，稍后重试'), findsOneWidget);
  });

  testWidgets('5005 源解析失败显示错误态', (tester) async {
    await _pump(tester, _StubList(failCode: 5005));
    expect(find.byKey(const Key('newsError')), findsOneWidget);
    expect(find.text('出错了'), findsOneWidget);
    expect(find.byKey(const Key('newsEmpty')), findsNothing);
  });

  testWidgets('点条目本地置读并消掉未读点', (tester) async {
    await _pump(tester, _StubList(rows: _rows));
    expect(find.byKey(const Key('newsUnread-n1')), findsOneWidget);
    await tester.tap(find.text('标题一'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('newsUnread-n1')), findsNothing);
    expect(find.byKey(const Key('newsUnread-n2')), findsNothing);
  });

  testWidgets('ADMIN 角色也照常渲染列表', (tester) async {
    await _pump(tester, _StubList(rows: _rows), role: 'ADMIN');
    expect(find.byKey(const Key('newsList')), findsOneWidget);
    expect(find.text('标题二'), findsOneWidget);
  });
}
