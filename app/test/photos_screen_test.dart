// 相册屏 widget test：网格/空态/错误态/角标/多选；服务端用文件内替身，不触网。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/state/photos_state.dart';
import 'package:relax_app/ui/photos/photos_screen.dart';

class _StubList implements ListSource {
  _StubList({this.rows = const [], this.failCode});

  final List<Map<String, dynamic>> rows;
  final int? failCode;
  int calls = 0;
  String? resource;
  String? arrayKey;
  String? token;

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls++;
    this.resource = resource;
    this.arrayKey = arrayKey;
    this.token = token;
    if (failCode != null) {
      throw ApiFailure(failCode!, 'STUB');
    }
    return rows;
  }
}

const _rows = <Map<String, dynamic>>[
  {
    'id': 'p1',
    'name': 'a.jpg',
    'capture_time': '2026-01-02T10:00:00Z',
    'size': 2048,
  },
  {
    'id': 'p2',
    'name': 'b.jpg',
    'capture_time': '2026-01-02T08:00:00Z',
    'size': 0,
  },
  {
    'id': 'p3',
    'name': 'c.jpg',
    'capture_time': '2025-12-31T20:00:00Z',
    'size': 0,
  },
];

Future<void> _pump(
  WidgetTester tester,
  ListSource source, {
  PhotoRole role = PhotoRole.guest,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [listGatewayProvider.overrideWithValue(source)],
      child: MaterialApp(home: PhotosScreen(role: role)),
    ),
  );
  await tester.pumpAndSettle();
}

String _badge(WidgetTester tester) {
  return tester.widget<Text>(find.byKey(const Key('photosBadge'))).data ?? '';
}

void main() {
  testWidgets('有照片时渲染网格、文件名与已同步角标', (tester) async {
    final stub = _StubList(rows: _rows);
    await _pump(tester, stub);
    expect(stub.calls, 1);
    expect(stub.resource, 'photos');
    expect(stub.arrayKey, 'photos');
    expect(stub.token, '');
    expect(find.byKey(const Key('photosGrid')), findsOneWidget);
    expect(find.text('a.jpg'), findsOneWidget);
    expect(find.text('c.jpg'), findsOneWidget);
    expect(find.text('2026-01-02'), findsOneWidget);
    expect(_badge(tester), '已同步');
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester, _StubList());
    expect(find.byKey(const Key('photosEmpty')), findsOneWidget);
    expect(find.byKey(const Key('photosGrid')), findsNothing);
    expect(_badge(tester), '已同步');
  });

  testWidgets('点照片切换多选，再点取消', (tester) async {
    await _pump(tester, _StubList(rows: _rows));
    await tester.tap(find.byKey(const Key('photoTile-p1')));
    await tester.pumpAndSettle();
    expect(find.text('已选 1 张'), findsOneWidget);
    await tester.tap(find.byKey(const Key('photoTile-p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('photosSelectionCount')), findsNothing);
  });

  testWidgets('3001 失败亮离线角标并显示错误态，可重试', (tester) async {
    final stub = _StubList(failCode: 3001);
    await _pump(tester, stub);
    expect(_badge(tester), '离线，稍后重试');
    expect(find.byKey(const Key('photosError')), findsOneWidget);
    expect(find.byKey(const Key('photosEmpty')), findsNothing);
    await tester.tap(find.byKey(const Key('photosErrorRetry')));
    await tester.pumpAndSettle();
    expect(stub.calls, 2);
    expect(find.byKey(const Key('photosError')), findsOneWidget);
  });

  testWidgets('3004 缺口角标带重试按钮', (tester) async {
    final stub = _StubList(failCode: 3004);
    await _pump(tester, stub);
    expect(_badge(tester), '数据缺口，请下拉刷新');
    expect(find.byKey(const Key('photosRetry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('photosRetry')));
    await tester.pumpAndSettle();
    expect(stub.calls, 2);
  });

  testWidgets('非契约错误按离线兜底', (tester) async {
    final stub = _ThrowingList();
    await _pump(tester, stub);
    expect(_badge(tester), '离线，稍后重试');
    expect(find.byKey(const Key('photosError')), findsOneWidget);
  });
}

class _ThrowingList implements ListSource {
  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    throw const FormatException('坏响应');
  }
}
