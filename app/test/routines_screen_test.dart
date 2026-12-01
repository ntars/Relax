// 作息屏 widget test：列表/空态/错误行/五态角标/权限门，全部走替身数据源。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/state/routines_state.dart';
import 'package:relax_app/ui/routines/routines_screen.dart';

/// 只实现 list 的替身：记录调用参数，按需抛出契约错误码。
class _StubList implements ListSource {
  _StubList({this.rows = const [], this.failure});

  final List<Map<String, dynamic>> rows;
  final ApiFailure? failure;
  final List<String> calls = [];

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls.add('$resource/$arrayKey');
    final f = failure;
    if (f != null) {
      throw f;
    }
    return rows;
  }
}

Map<String, dynamic> _familyRow(String id, String title) {
  return <String, dynamic>{
    'id': id,
    'member_id': null,
    'title': title,
    'kind': 'wake',
    'days_mask': 127,
    'start_minute': 420,
    'end_minute': 430,
    'active': true,
    'overrides_family': false,
  };
}

Map<String, dynamic> _personalRow(String id, String title) {
  return <String, dynamic>{
    'id': id,
    'member_id': 'm-1',
    'title': title,
    'kind': 'nap',
    'active': true,
    'overrides_family': true,
  };
}

Future<void> _pump(
  WidgetTester tester,
  ListSource source, {
  Role role = Role.member,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [listGatewayProvider.overrideWithValue(source)],
      child: MaterialApp(home: RoutinesScreen(role: role)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('家庭视图渲染家庭项并按契约参数拉取', (tester) async {
    final stub = _StubList(
      rows: [_familyRow('r1', '起床'), _personalRow('r2', '午睡')],
    );
    await _pump(tester, stub);
    expect(stub.calls, ['routines/routines']);
    expect(find.byKey(const Key('routinesList')), findsOneWidget);
    expect(find.text('起床'), findsOneWidget);
    expect(find.text('午睡'), findsNothing);
    expect(find.text('已同步'), findsOneWidget);
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester, _StubList());
    expect(find.byKey(const Key('routinesEmpty')), findsOneWidget);
    expect(find.byKey(const Key('routinesList')), findsNothing);
  });

  testWidgets('3001 失败：错误行 + 离线角标', (tester) async {
    await _pump(
      tester,
      _StubList(failure: const ApiFailure(3001, 'SERVER_UNREACHABLE')),
    );
    expect(find.byKey(const Key('routinesError')), findsOneWidget);
    expect(find.text('加载失败（3001）'), findsOneWidget);
    expect(find.text('离线，稍后重试'), findsOneWidget);
  });

  testWidgets('3004 失败：缺口角标', (tester) async {
    await _pump(
      tester,
      _StubList(failure: const ApiFailure(3004, 'CURSOR_EXPIRED')),
    );
    expect(find.text('数据缺口，请下拉刷新'), findsOneWidget);
  });

  testWidgets('切到个人：只留个人项并带覆盖标记', (tester) async {
    await _pump(
      tester,
      _StubList(rows: [_familyRow('r1', '起床'), _personalRow('r2', '午睡')]),
    );
    await tester.tap(find.byKey(const Key('routinesScopePersonal')));
    await tester.pumpAndSettle();
    expect(find.text('午睡'), findsOneWidget);
    expect(find.text('起床'), findsNothing);
    expect(find.text('覆盖家庭'), findsOneWidget);
  });

  testWidgets('GUEST 无读权限：只出提示，不出列表', (tester) async {
    await _pump(
      tester,
      _StubList(rows: [_familyRow('r1', '起床')]),
      role: Role.guest,
    );
    expect(find.byKey(const Key('routinesDenied')), findsOneWidget);
    expect(find.byKey(const Key('routinesList')), findsNothing);
  });
}
