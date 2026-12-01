// 日程状态机单测：对应 ui/src/screens/schedules/reducer.test.ts 的分支。
// 纯函数没有 IO，能力/农历/闹钟都在这层断言，界面测试只验渲染与接线。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart' show ChatBadge, ChatErrorCode;
import 'package:relax_app/state/schedules_state.dart';

const _sample = ScheduleItem(
  id: 's1',
  title: '接孩子',
  startsAt: '2026-03-01T17:30',
  kind: 'event',
  lunar: true,
);

SchedulesState _reduce(SchedulesState state, SchedulesAction action) =>
    schedulesReduce(state, action);

void main() {
  group('能力判定', () {
    test('create_schedules：OWNER/ADMIN/MEMBER 可建，CHILD/GUEST 不可', () {
      expect(canCreateSchedule(ScheduleRole.owner), isTrue);
      expect(canCreateSchedule(ScheduleRole.admin), isTrue);
      expect(canCreateSchedule(ScheduleRole.member), isTrue);
      expect(canCreateSchedule(ScheduleRole.child), isFalse);
      expect(canCreateSchedule(ScheduleRole.guest), isFalse);
    });

    test('read_schedules：GUEST 之外都可读', () {
      for (final role in [
        ScheduleRole.owner,
        ScheduleRole.admin,
        ScheduleRole.member,
        ScheduleRole.child,
      ]) {
        expect(canReadSchedules(role), isTrue, reason: 'role=$role');
      }
      expect(canReadSchedules(ScheduleRole.guest), isFalse);
    });
  });

  group('resolveAlarm', () {
    test('拿到授权走精确模式且无降级文案', () {
      final alarm = resolveAlarm(true);
      expect(alarm.exactAllowed, isTrue);
      expect(alarm.mode, AlarmMode.exact);
      expect(alarm.degraded, isNull);
    });

    test('被拒降级到 setAndAllowWhileIdle 并保留降级文案', () {
      final alarm = resolveAlarm(false);
      expect(alarm.exactAllowed, isFalse);
      expect(alarm.mode, AlarmMode.setAndAllowWhileIdle);
      expect(alarm.degraded, contains('EXACT_ALARM_DENIED'));
      expect(alarm.degraded, contains('延迟'));
    });
  });

  group('validateLunar', () {
    test('边界内合法', () {
      expect(validateLunar(1900, 1, 1), isTrue);
      expect(validateLunar(2100, 12, 30), isTrue);
      expect(validateLunar(2026, 6, 15), isTrue);
    });

    test('年 1899/2101、月 0/13、日 0/31 都非法', () {
      expect(validateLunar(1899, 6, 15), isFalse);
      expect(validateLunar(2101, 6, 15), isFalse);
      expect(validateLunar(2026, 0, 15), isFalse);
      expect(validateLunar(2026, 13, 15), isFalse);
      expect(validateLunar(2026, 6, 0), isFalse);
      expect(validateLunar(2026, 6, 31), isFalse);
    });
  });

  group('schedulesReduce', () {
    test('初始：空列表、GUEST、已同步、闹钟未授权', () {
      final state = initialSchedulesState();
      expect(state.items, isEmpty);
      expect(state.role, ScheduleRole.guest);
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
      expect(state.lunarError, isFalse);
      expect(state.alarm.exactAllowed, isFalse);
      expect(state.alarm.mode, AlarmMode.setAndAllowWhileIdle);
      // 与 TS 一致：初始还没收到授权结果，degraded 为空；收到 alarmCapability 后才写文案。
      expect(state.alarm.degraded, isNull);
    });

    test('hydrate 覆盖列表并清错误', () {
      var state = _reduce(initialSchedulesState(), const SchedulesError(5001));
      state = _reduce(state, const SchedulesHydrate([_sample]));
      expect(state.items.single.id, 's1');
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });

    test('setRole 只换角色', () {
      final state = _reduce(
        initialSchedulesState(),
        const SchedulesSetRole(ScheduleRole.member),
      );
      expect(state.role, ScheduleRole.member);
      expect(state.badge, ChatBadge.synced);
    });

    test('alarmCapability 按授权改写闹钟档', () {
      var state = _reduce(
        initialSchedulesState(),
        const SchedulesAlarmCapability(true),
      );
      expect(state.alarm.mode, AlarmMode.exact);
      expect(state.alarm.degraded, isNull);
      state = _reduce(state, const SchedulesAlarmCapability(false));
      expect(state.alarm.degraded, isNotNull);
    });

    test('lunarInvalid 记 4005 并置农历错误', () {
      final state = _reduce(initialSchedulesState(), const SchedulesLunarInvalid());
      expect(state.lunarError, isTrue);
      expect(state.errorCode, ScheduleErrorCode.lunarOutOfRange);
      expect(state.badge, ChatBadge.error);
    });

    test('offline / gap 分别落离线与缺口', () {
      expect(
        _reduce(initialSchedulesState(), const SchedulesOffline()).badge,
        ChatBadge.offline,
      );
      expect(
        _reduce(initialSchedulesState(), const SchedulesGap()).badge,
        ChatBadge.gap,
      );
    });

    test('3001/3002/3003 → 离线，3004 → 缺口，其它 → 错误', () {
      for (final code in [
        ChatErrorCode.serverUnreachable,
        ChatErrorCode.tlsUntrusted,
        ChatErrorCode.contractMismatch,
      ]) {
        expect(
          _reduce(initialSchedulesState(), SchedulesError(code)).badge,
          ChatBadge.offline,
          reason: 'code=$code',
        );
      }
      expect(
        _reduce(
          initialSchedulesState(),
          const SchedulesError(ChatErrorCode.cursorExpired),
        ).badge,
        ChatBadge.gap,
      );
      expect(
        _reduce(initialSchedulesState(), const SchedulesError(5001)).badge,
        ChatBadge.error,
      );
    });

    test('error(4005) 也点亮农历错误，别的码会清掉它', () {
      var state = _reduce(initialSchedulesState(), const SchedulesError(4005));
      expect(state.lunarError, isTrue);
      state = _reduce(state, const SchedulesError(5001));
      expect(state.lunarError, isFalse);
    });

    test('synced 清错误码与农历错误', () {
      var state = _reduce(initialSchedulesState(), const SchedulesLunarInvalid());
      state = _reduce(state, const SchedulesSynced());
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
      expect(state.lunarError, isFalse);
    });

    test('created 追加条目并停在同步中', () {
      final state = _reduce(
        initialSchedulesState(),
        const SchedulesCreated(_sample),
      );
      expect(state.items.single.title, '接孩子');
      expect(state.badge, ChatBadge.pending);
    });
  });
}
