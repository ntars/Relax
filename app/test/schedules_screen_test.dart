// 日程屏 widget test：列表/空态/错误态/角标、农历校验、能力门、闹钟降级。
// 服务端用实现 ListSource 的替身替换，不触网、不起服务（手册 2.7.3）。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/state/schedules_state.dart';
import 'package:relax_app/ui/schedules/schedules_screen.dart';

class _StubList implements ListSource {
  _StubList({this.rows = const [], List<int>? failures})
      : _failures = [...?failures];

  final List<Map<String, dynamic>> rows;
  final List<int> _failures;
  int calls = 0;

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls++;
    expect(resource, 'schedules');
    expect(arrayKey, 'schedules');
    if (_failures.isNotEmpty) {
      throw ApiFailure(_failures.removeAt(0), 'STUB');
    }
    return rows;
  }
}

Future<void> _pump(
  WidgetTester tester, {
  ListSource? source,
  ScheduleRole role = ScheduleRole.owner,
  bool exactAllowed = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        listGatewayProvider.overrideWithValue(source ?? _StubList()),
        scheduleRoleProvider.overrideWithValue(role),
        exactAlarmAllowedProvider.overrideWithValue(exactAllowed),
      ],
      child: const MaterialApp(home: SchedulesScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _add(WidgetTester tester) async {
  final button = find.byKey(const Key('schedulesAdd'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('列表渲染标题、时间与农历标签，角标已同步', (tester) async {
    await _pump(
      tester,
      source: _StubList(
        rows: [
          {
            'id': 's1',
            'title': '接孩子',
            'startsAt': '2026-03-01T17:30',
            'kind': 'event',
            'lunar': true,
          },
        ],
      ),
    );
    expect(find.byKey(const Key('schedulesList')), findsOneWidget);
    expect(find.text('接孩子'), findsOneWidget);
    expect(find.text('2026-03-01T17:30'), findsOneWidget);
    expect(find.text('农历'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester);
    expect(find.byKey(const Key('schedulesEmpty')), findsOneWidget);
    expect(find.byKey(const Key('schedulesList')), findsNothing);
  });

  testWidgets('3001 → 离线角标，重试按钮再拉一次', (tester) async {
    final source = _StubList(
      rows: [
        {'id': 's1', 'title': '体检', 'startsAt': '09:00'},
      ],
      failures: [3001],
    );
    await _pump(tester, source: source);
    expect(find.text('离线，稍后重试'), findsOneWidget);
    expect(find.text('出错了'), findsNothing);
    await tester.tap(find.byKey(const Key('schedulesRetry')));
    await tester.pumpAndSettle();
    expect(source.calls, 2);
    expect(find.text('体检'), findsOneWidget);
  });

  testWidgets('5001 → 错误态有可见文案', (tester) async {
    await _pump(tester, source: _StubList(failures: [5001]));
    expect(find.byKey(const Key('schedulesError')), findsOneWidget);
    expect(find.text('出错了'), findsOneWidget);
    expect(find.text('出错了（错误码 5001），可以重试'), findsOneWidget);
  });

  testWidgets('3004 → 缺口角标', (tester) async {
    await _pump(tester, source: _StubList(failures: [3004]));
    expect(find.text('数据缺口，请下拉刷新'), findsOneWidget);
  });

  testWidgets('农历越界报 4005 文案且不入列', (tester) async {
    final source = _StubList();
    await _pump(tester, source: source);
    await tester.enterText(find.byKey(const Key('schedulesTitle')), '纪念日');
    await tester.enterText(find.byKey(const Key('schedulesLunarYear')), '1899');
    await tester.enterText(find.byKey(const Key('schedulesLunarMonth')), '13');
    await tester.enterText(find.byKey(const Key('schedulesLunarDay')), '31');
    await _add(tester);
    expect(find.byKey(const Key('schedulesLunarError')), findsOneWidget);
    expect(find.byKey(const Key('schedulesList')), findsNothing);
    expect(find.byKey(const Key('schedulesEmpty')), findsOneWidget);
    expect(source.calls, 1);
  });

  testWidgets('合法农历入列并标农历，角标转同步中', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(const Key('schedulesTitle')), '生日');
    await tester.enterText(find.byKey(const Key('schedulesLunarYear')), '2026');
    await tester.enterText(find.byKey(const Key('schedulesLunarMonth')), '6');
    await tester.enterText(find.byKey(const Key('schedulesLunarDay')), '15');
    await _add(tester);
    expect(find.byKey(const Key('schedulesLunarError')), findsNothing);
    expect(find.text('生日'), findsOneWidget);
    expect(find.text('农历'), findsOneWidget);
    expect(find.text('同步中'), findsOneWidget);
  });

  testWidgets('农历只填一部分时不校验，按公历入列', (tester) async {
    await _pump(tester);
    await tester.enterText(find.byKey(const Key('schedulesTitle')), '家长会');
    await tester.enterText(find.byKey(const Key('schedulesLunarYear')), '1800');
    await _add(tester);
    expect(find.byKey(const Key('schedulesLunarError')), findsNothing);
    expect(find.text('家长会'), findsOneWidget);
    expect(find.text('农历'), findsNothing);
  });

  testWidgets('GUEST 看不到表单与列表，只有无权限文案', (tester) async {
    await _pump(tester, role: ScheduleRole.guest);
    expect(find.byKey(const Key('schedulesTitle')), findsNothing);
    expect(find.byKey(const Key('schedulesEmpty')), findsNothing);
    expect(find.text('当前角色看不到日程列表'), findsOneWidget);
  });

  testWidgets('闹钟被拒显示降级文案，授权后不显示', (tester) async {
    await _pump(tester);
    expect(find.byKey(const Key('schedulesDegraded')), findsOneWidget);
    expect(find.textContaining('EXACT_ALARM_DENIED'), findsOneWidget);
    await _pump(tester, exactAllowed: true);
    expect(find.byKey(const Key('schedulesDegraded')), findsNothing);
  });
}
