// 作息状态机单测：对应 ui/src/screens/routines/reducer.ts 的每个分支。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/state/routines_state.dart';

UiRoutine _item(String id, {bool isFamily = true}) {
  return UiRoutine(
    id: id,
    title: 't-$id',
    kind: 'wake',
    daysMask: 127,
    startMinute: 420,
    endMinute: 430,
    active: true,
    isFamily: isFamily,
    overridesFamily: !isFamily,
  );
}

void main() {
  group('初始状态与能力表', () {
    test('默认家庭视图、GUEST、已同步、无错误码', () {
      final state = initialRoutinesState();
      expect(state.scope, RoutineScope.family);
      expect(state.familyItems, isEmpty);
      expect(state.personalItems, isEmpty);
      expect(state.role, Role.guest);
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });

    test('三个能力键与 contracts/capabilities.json 一致', () {
      expect(canReadRoutines(Role.guest), isFalse);
      expect(canReadRoutines(Role.child), isTrue);
      expect(canManageFamily(Role.member), isFalse);
      expect(canManageFamily(Role.admin), isTrue);
      expect(canEditPersonal(Role.child), isTrue);
      expect(canEditPersonal(Role.guest), isFalse);
    });
  });

  group('routinesReduce', () {
    test('hydrate 覆盖两组并回到已同步', () {
      var state = routinesReduce(
        initialRoutinesState(),
        const RoutinesError(1002),
      );
      final family = [_item('f1')];
      final personal = [_item('p1', isFamily: false)];
      state = routinesReduce(state, RoutinesHydrate(family, personal));
      expect(state.familyItems.single.id, 'f1');
      expect(state.personalItems.single.id, 'p1');
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
      // 入参列表不被状态直接引用，调用方后续改动不会污染状态。
      expect(identical(state.familyItems, family), isFalse);
    });

    test('setScope 切换视图，visibleItems 跟着换组', () {
      final state = routinesReduce(
        routinesReduce(
          initialRoutinesState(),
          RoutinesHydrate([_item('f1')], [_item('p1', isFamily: false)]),
        ),
        const RoutinesSetScope(RoutineScope.personal),
      );
      expect(state.scope, RoutineScope.personal);
      expect(visibleItems(state).single.id, 'p1');
      final back = routinesReduce(state, const RoutinesSetScope(RoutineScope.family));
      expect(visibleItems(back).single.id, 'f1');
    });

    test('setRole 只改角色', () {
      final state = routinesReduce(
        initialRoutinesState(),
        const RoutinesSetRole(Role.owner),
      );
      expect(state.role, Role.owner);
      expect(state.familyItems, isEmpty);
    });

    test('upsert 家庭项：同 id 替换、新 id 追加，不动个人组', () {
      final personal = [_item('p1', isFamily: false)];
      var state = routinesReduce(
        initialRoutinesState(),
        RoutinesHydrate([_item('f1')], personal),
      );
      state = routinesReduce(state, RoutinesUpsert(_item('f1')));
      expect(state.familyItems.single.id, 'f1');
      expect(identical(state.personalItems, personal), isFalse);
      expect(state.personalItems.single.id, 'p1');
      state = routinesReduce(state, RoutinesUpsert(_item('f2')));
      expect(state.familyItems.map((r) => r.id), ['f1', 'f2']);
    });

    test('upsert 个人项只改个人组', () {
      var state = routinesReduce(
        initialRoutinesState(),
        RoutinesHydrate([_item('f1')], [_item('p1', isFamily: false)]),
      );
      state = routinesReduce(
        state,
        RoutinesUpsert(_item('p2', isFamily: false)),
      );
      expect(state.personalItems.map((r) => r.id), ['p1', 'p2']);
      expect(state.familyItems.single.id, 'f1');
    });

    test('offline / gap 只改角标，不清错误码', () {
      var state = routinesReduce(initialRoutinesState(), const RoutinesError(1002));
      state = routinesReduce(state, const RoutinesOffline());
      expect(state.badge, ChatBadge.offline);
      expect(state.errorCode, 1002);
      state = routinesReduce(state, const RoutinesGap());
      expect(state.badge, ChatBadge.gap);
      expect(state.errorCode, 1002);
    });

    test('error 按码分五态：3001/3002/3003 离线，3004 缺口，其余错误', () {
      for (final code in [3001, 3002, 3003]) {
        final state = routinesReduce(initialRoutinesState(), RoutinesError(code));
        expect(state.badge, ChatBadge.offline, reason: 'code=$code');
        expect(state.errorCode, code);
      }
      expect(
        routinesReduce(initialRoutinesState(), const RoutinesError(3004)).badge,
        ChatBadge.gap,
      );
      expect(
        routinesReduce(initialRoutinesState(), const RoutinesError(1002)).badge,
        ChatBadge.error,
      );
    });

    test('synced 清错误码并回已同步', () {
      var state = routinesReduce(initialRoutinesState(), const RoutinesError(3004));
      state = routinesReduce(state, const RoutinesSynced());
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });
  });

  group('UiRoutine.fromJson', () {
    test('snake_case 字段按契约读出，家庭项 isFamily 为真', () {
      final item = UiRoutine.fromJson(<String, dynamic>{
        'id': 'r1',
        'member_id': null,
        'title': '起床',
        'kind': 'wake',
        'days_mask': 127,
        'start_minute': 420,
        'end_minute': 430,
        'active': true,
        'overrides_family': false,
      });
      expect(item.id, 'r1');
      expect(item.title, '起床');
      expect(item.daysMask, 127);
      expect(item.startMinute, 420);
      expect(item.endMinute, 430);
      expect(item.isFamily, isTrue);
      expect(item.overridesFamily, isFalse);
    });

    test('member_id 存在即个人项，字段缺失走兜底', () {
      final item = UiRoutine.fromJson(<String, dynamic>{
        'id': 'r2',
        'member_id': 'm-1',
        'title': '午睡',
      });
      expect(item.isFamily, isFalse);
      expect(item.active, isTrue);
      expect(item.daysMask, 0);
    });
  });
}
