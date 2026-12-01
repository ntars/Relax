// 日程状态层：与 ui/src/screens/schedules/reducer.ts 逐分支等价（手册 C4.4 / 7.4）。
// 纯函数在前、控制器在后：界面只 watch 状态并调控制器，网络与角色来源都留在这一层。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api_failure.dart';
import 'auth_controller.dart';
import 'chat_state.dart' show ChatBadge, badgeForFailure;
import 'list_gateway_provider.dart';

/// 角色枚举与 contracts/capabilities.json 的 ROLES 同序（ui/src/gen/capabilities.ts）。
enum ScheduleRole { owner, admin, member, child, guest }

/// 能力表手抄自 contracts/capabilities.json；只抄本屏用到的两条，避免和生成物漂移。
const Map<String, Set<ScheduleRole>> scheduleCapabilities = {
  'create_schedules': {
    ScheduleRole.owner,
    ScheduleRole.admin,
    ScheduleRole.member,
  },
  'read_schedules': {
    ScheduleRole.owner,
    ScheduleRole.admin,
    ScheduleRole.member,
    ScheduleRole.child,
  },
};

/// 未知能力名按「不允许」处理：宁可少显示按钮，也不让界面越权。
bool canCreateSchedule(ScheduleRole role) =>
    scheduleCapabilities['create_schedules']?.contains(role) ?? false;

bool canReadSchedules(ScheduleRole role) =>
    scheduleCapabilities['read_schedules']?.contains(role) ?? false;

/// 本屏新增的错误码；3001–3004 复用 chat_state.dart 的 ChatErrorCode（同源 contracts/error-codes.json）。
class ScheduleErrorCode {
  const ScheduleErrorCode._();

  static const int lunarOutOfRange = 4005;
}

/// 服务端条目。字段按 UiOccurrence 取驼峰，同时认服务端桩的蛇形键。
class ScheduleItem {
  const ScheduleItem({
    required this.id,
    required this.title,
    required this.startsAt,
    required this.kind,
    this.lunar = false,
  });

  factory ScheduleItem.fromMap(Map<String, dynamic> raw) {
    return ScheduleItem(
      id: _text(raw['id']),
      title: _text(raw['title']),
      startsAt: _text(raw['startsAt'] ?? raw['start_time']),
      kind: _kind(raw),
      lunar: raw['lunar'] == true,
    );
  }

  final String id;
  final String title;
  final String startsAt;
  final String kind;
  final bool lunar;

  static String _text(Object? value) => value is String ? value : '';

  static String _kind(Map<String, dynamic> raw) {
    final kind = raw['kind'];
    return kind is String && kind.isNotEmpty ? kind : 'event';
  }
}

/// 精确闹钟的两种落点：拿不到授权就只能 setAndAllowWhileIdle（手册 6.4）。
enum AlarmMode { exact, setAndAllowWhileIdle }

class AlarmCapability {
  const AlarmCapability({
    required this.exactAllowed,
    required this.mode,
    this.degraded,
  });

  final bool exactAllowed;
  final AlarmMode mode;

  /// 非空即表示已降级；界面必须原样展示，不能吞掉。
  final String? degraded;
}

const String exactAlarmDeniedNote =
    'EXACT_ALARM_DENIED / cosmetic / 提醒可能延迟至多 15 分钟';

/// 被拒时一定带 degraded 文案：绝不把「可能延迟」渲染成「准时」。
AlarmCapability resolveAlarm(bool exactAllowed) {
  return exactAllowed
      ? const AlarmCapability(exactAllowed: true, mode: AlarmMode.exact)
      : const AlarmCapability(
          exactAllowed: false,
          mode: AlarmMode.setAndAllowWhileIdle,
          degraded: exactAlarmDeniedNote,
        );
}

/// 农历输入校验：1900–2100 且月 1..12、日 1..30。越界语义是 4005。
bool validateLunar(int year, int month, int day) {
  return year >= 1900 &&
      year <= 2100 &&
      month >= 1 &&
      month <= 12 &&
      day >= 1 &&
      day <= 30;
}

class SchedulesState {
  const SchedulesState({
    this.items = const [],
    this.role = ScheduleRole.guest,
    this.alarm = const AlarmCapability(
      exactAllowed: false,
      mode: AlarmMode.setAndAllowWhileIdle,
    ),
    this.badge = ChatBadge.synced,
    this.errorCode,
    this.lunarError = false,
  });

  final List<ScheduleItem> items;
  final ScheduleRole role;
  final AlarmCapability alarm;
  final ChatBadge badge;
  final int? errorCode;
  final bool lunarError;

  SchedulesState copyWith({
    List<ScheduleItem>? items,
    ScheduleRole? role,
    AlarmCapability? alarm,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
    bool? lunarError,
  }) {
    return SchedulesState(
      items: items ?? this.items,
      role: role ?? this.role,
      alarm: alarm ?? this.alarm,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      lunarError: lunarError ?? this.lunarError,
    );
  }
}

SchedulesState initialSchedulesState() => const SchedulesState();

sealed class SchedulesAction {
  const SchedulesAction();
}

class SchedulesHydrate extends SchedulesAction {
  const SchedulesHydrate(this.items);
  final List<ScheduleItem> items;
}

class SchedulesSetRole extends SchedulesAction {
  const SchedulesSetRole(this.role);
  final ScheduleRole role;
}

class SchedulesAlarmCapability extends SchedulesAction {
  const SchedulesAlarmCapability(this.exactAllowed);
  final bool exactAllowed;
}

class SchedulesLunarInvalid extends SchedulesAction {
  const SchedulesLunarInvalid();
}

class SchedulesOffline extends SchedulesAction {
  const SchedulesOffline();
}

class SchedulesGap extends SchedulesAction {
  const SchedulesGap();
}

class SchedulesError extends SchedulesAction {
  const SchedulesError(this.code);
  final int code;
}

class SchedulesSynced extends SchedulesAction {
  const SchedulesSynced();
}

/// 仅 Dart 侧有：create 通道还没进 FFI，本地入列只能标成待同步，不能冒充已落库。
class SchedulesCreated extends SchedulesAction {
  const SchedulesCreated(this.item);
  final ScheduleItem item;
}

SchedulesState schedulesReduce(SchedulesState state, SchedulesAction action) {
  switch (action) {
    case SchedulesHydrate(items: final items):
      return state.copyWith(
        items: List<ScheduleItem>.unmodifiable(items),
        badge: ChatBadge.synced,
        clearError: true,
      );
    case SchedulesSetRole(role: final role):
      return state.copyWith(role: role);
    case SchedulesAlarmCapability(exactAllowed: final exactAllowed):
      return state.copyWith(alarm: resolveAlarm(exactAllowed));
    case SchedulesLunarInvalid():
      return state.copyWith(
        lunarError: true,
        badge: ChatBadge.error,
        errorCode: ScheduleErrorCode.lunarOutOfRange,
      );
    case SchedulesOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case SchedulesGap():
      return state.copyWith(badge: ChatBadge.gap);
    case SchedulesError(code: final code):
      return state.copyWith(
        badge: badgeForFailure(code),
        errorCode: code,
        lunarError: code == ScheduleErrorCode.lunarOutOfRange,
      );
    case SchedulesSynced():
      return state.copyWith(
        badge: ChatBadge.synced,
        clearError: true,
        lunarError: false,
      );
    case SchedulesCreated(item: final item):
      return state.copyWith(
        items: List<ScheduleItem>.unmodifiable([...state.items, item]),
        badge: ChatBadge.pending,
        clearError: true,
        lunarError: false,
      );
  }
}

/// 精确闹钟授权来源。默认 false：平台通道还没接，拿不到授权就只能降级，不能假装准时。
final exactAlarmAllowedProvider = Provider<bool>((ref) => false);

/// 当前角色。九屏的 Shell 接上后由会话注入；测试里 override 成 OWNER/GUEST 验能力门。
final scheduleRoleProvider = Provider<ScheduleRole>((ref) => ScheduleRole.guest);

final schedulesControllerProvider =
    NotifierProvider<SchedulesController, SchedulesState>(SchedulesController.new);

class SchedulesController extends Notifier<SchedulesState> {
  int _drafts = 0;

  @override
  SchedulesState build() => initialSchedulesState();

  String _token() {
    return ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';
  }

  void setRole(ScheduleRole role) {
    state = schedulesReduce(state, SchedulesSetRole(role));
  }

  void applyAlarmCapability(bool exactAllowed) {
    state = schedulesReduce(state, SchedulesAlarmCapability(exactAllowed));
  }

  /// 拉日程列表；resource 与 arrayKey 都是 'schedules'（Rust 侧白名单内的键）。
  Future<void> refresh() async {
    try {
      final rows = await ref.read(listGatewayProvider).list(
            'schedules',
            token: _token(),
            arrayKey: 'schedules',
          );
      state = schedulesReduce(
        state,
        SchedulesHydrate([for (final row in rows) ScheduleItem.fromMap(row)]),
      );
    } on ApiFailure catch (failure) {
      state = schedulesReduce(state, _failureAction(failure));
    }
  }

  /// 非契约码（-1：网络中断/形状不符）没有服务端语义，按离线处理，
  /// 与 TS 里 errorCodeOf 返回 null 走 offline 的分支一致。
  SchedulesAction _failureAction(ApiFailure failure) {
    return failure.code > 0
        ? SchedulesError(failure.code)
        : const SchedulesOffline();
  }

  /// 本地校验并入列；返回 false 表示被校验拦下，界面不要清空输入。
  bool addDraft({
    required String title,
    required String startsAt,
    required String lunarYear,
    required String lunarMonth,
    required String lunarDay,
  }) {
    final text = title.trim();
    if (text.isEmpty) {
      return false;
    }
    final year = lunarYear.trim();
    final month = lunarMonth.trim();
    final day = lunarDay.trim();
    // 三个农历格都填了才校验：只填一部分视为不用农历。
    final hasLunar = year.isNotEmpty && month.isNotEmpty && day.isNotEmpty;
    if (hasLunar &&
        !validateLunar(_toInt(year), _toInt(month), _toInt(day))) {
      state = schedulesReduce(state, const SchedulesLunarInvalid());
      return false;
    }
    _drafts++;
    state = schedulesReduce(
      state,
      SchedulesCreated(
        ScheduleItem(
          id: 'draft-$_drafts',
          title: text,
          startsAt: startsAt.trim(),
          kind: 'event',
          lunar: hasLunar,
        ),
      ),
    );
    return true;
  }

  /// 解析失败给 -1，交给 validateLunar 判为越界（与 TS 里 Number('abc')=NaN 同结论）。
  int _toInt(String raw) => int.tryParse(raw) ?? -1;
}
