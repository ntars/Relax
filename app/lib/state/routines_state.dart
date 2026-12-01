// 作息状态机：与 ui/src/screens/routines/reducer.ts 逐分支等价（手册 C4.3 / 7.4）。
// 角标五态直接复用聊天的 ChatBadge，失败分类全应用只有一处口径，避免两套码表漂移。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api_failure.dart';
import '../data/list_gateway.dart';
import 'auth_controller.dart';
import 'chat_state.dart';
import 'list_gateway_provider.dart';

/// 取值顺序与 contracts/capabilities.json 的 ROLES 一致，便于对照生成物。
enum Role { owner, admin, member, child, guest }

enum RoutineScope { family, personal }

// 能力表照抄 contracts/capabilities.json 的三个键；契约变更时同步这三行。
const Set<Role> _readers = {Role.owner, Role.admin, Role.member, Role.child};
const Set<Role> _familyManagers = {Role.owner, Role.admin};
const Set<Role> _personalEditors = {
  Role.owner,
  Role.admin,
  Role.member,
  Role.child,
};

bool canReadRoutines(Role role) => _readers.contains(role);

bool canManageFamily(Role role) => _familyManagers.contains(role);

bool canEditPersonal(Role role) => _personalEditors.contains(role);

/// 服务端字段是 snake_case；解析失败一律退到空值，界面只按 id 判断取哪个视图。
int _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  return int.tryParse('$value') ?? 0;
}

class UiRoutine {
  const UiRoutine({
    required this.id,
    required this.title,
    required this.kind,
    required this.daysMask,
    required this.startMinute,
    required this.endMinute,
    required this.active,
    required this.isFamily,
    required this.overridesFamily,
  });

  /// 家庭项的 member_id 为空，缺 is_family 时以此为判据（服务端老版本不带该字段）。
  factory UiRoutine.fromJson(Map<String, dynamic> json) {
    final bool isFamily =
        json['is_family'] as bool? ?? (json['member_id'] == null);
    return UiRoutine(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      kind: '${json['kind'] ?? ''}',
      daysMask: _asInt(json['days_mask']),
      startMinute: _asInt(json['start_minute']),
      endMinute: _asInt(json['end_minute']),
      active: json['active'] as bool? ?? true,
      isFamily: isFamily,
      overridesFamily: json['overrides_family'] as bool? ?? false,
    );
  }

  final String id;
  final String title;
  final String kind;
  final int daysMask;
  final int startMinute;
  final int endMinute;
  final bool active;
  final bool isFamily;
  final bool overridesFamily;
}

class RoutinesState {
  const RoutinesState({
    this.scope = RoutineScope.family,
    this.familyItems = const [],
    this.personalItems = const [],
    this.role = Role.guest,
    this.badge = ChatBadge.synced,
    this.errorCode,
  });

  final RoutineScope scope;
  final List<UiRoutine> familyItems;
  final List<UiRoutine> personalItems;
  final Role role;
  final ChatBadge badge;
  final int? errorCode;

  RoutinesState copyWith({
    RoutineScope? scope,
    List<UiRoutine>? familyItems,
    List<UiRoutine>? personalItems,
    Role? role,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
  }) {
    return RoutinesState(
      scope: scope ?? this.scope,
      familyItems: familyItems ?? this.familyItems,
      personalItems: personalItems ?? this.personalItems,
      role: role ?? this.role,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

RoutinesState initialRoutinesState() => const RoutinesState();

sealed class RoutinesAction {
  const RoutinesAction();
}

class RoutinesHydrate extends RoutinesAction {
  const RoutinesHydrate(this.family, this.personal);
  final List<UiRoutine> family;
  final List<UiRoutine> personal;
}

class RoutinesSetScope extends RoutinesAction {
  const RoutinesSetScope(this.scope);
  final RoutineScope scope;
}

class RoutinesSetRole extends RoutinesAction {
  const RoutinesSetRole(this.role);
  final Role role;
}

class RoutinesUpsert extends RoutinesAction {
  const RoutinesUpsert(this.item);
  final UiRoutine item;
}

class RoutinesOffline extends RoutinesAction {
  const RoutinesOffline();
}

class RoutinesGap extends RoutinesAction {
  const RoutinesGap();
}

class RoutinesError extends RoutinesAction {
  const RoutinesError(this.code);
  final int code;
}

class RoutinesSynced extends RoutinesAction {
  const RoutinesSynced();
}

/// 当前 scope 可见的项：家庭视图=家庭全集，个人视图=个人全集（含覆盖标记）。
List<UiRoutine> visibleItems(RoutinesState state) {
  return state.scope == RoutineScope.family
      ? state.familyItems
      : state.personalItems;
}

RoutinesState routinesReduce(RoutinesState state, RoutinesAction action) {
  return switch (action) {
    RoutinesHydrate(family: final family, personal: final personal) =>
      state.copyWith(
        familyItems: List.unmodifiable(family),
        personalItems: List.unmodifiable(personal),
        badge: ChatBadge.synced,
        clearError: true,
      ),
    RoutinesSetScope(scope: final scope) => state.copyWith(scope: scope),
    RoutinesSetRole(role: final role) => state.copyWith(role: role),
    // 同 id 先剔除再追加：服务端回传的项永远排在末尾，与 TS 的数组顺序一致。
    RoutinesUpsert(item: final item) => state.copyWith(
        familyItems: item.isFamily
            ? [
                for (final r in state.familyItems)
                  if (r.id != item.id) r,
                item,
              ]
            : state.familyItems,
        personalItems: item.isFamily
            ? state.personalItems
            : [
                for (final r in state.personalItems)
                  if (r.id != item.id) r,
                item,
              ],
      ),
    RoutinesOffline() => state.copyWith(badge: ChatBadge.offline),
    RoutinesGap() => state.copyWith(badge: ChatBadge.gap),
    RoutinesError(code: final code) =>
      state.copyWith(badge: badgeForFailure(code), errorCode: code),
    RoutinesSynced() => state.copyWith(badge: ChatBadge.synced, clearError: true),
  };
}

/// 控制器只能落在本文件：本次迁移限定四个文件，state 目录不允许再新增文件。
/// 纯函数部分（routinesReduce）与它解耦，单测仍可绕开 Riverpod。
final routinesControllerProvider =
    NotifierProvider<RoutinesController, RoutinesState>(RoutinesController.new);

class RoutinesController extends Notifier<RoutinesState> {
  @override
  RoutinesState build() => initialRoutinesState();

  String _token() {
    return ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';
  }

  /// 拉一次列表并按 isFamily 拆成两组；形状不符（code<=0）退到离线角标。
  Future<void> load() async {
    try {
      final rows = await ref.read(listGatewayProvider).list(
            'routines',
            token: _token(),
            arrayKey: 'routines',
          );
      final items = [for (final row in rows) UiRoutine.fromJson(row)];
      state = routinesReduce(
        state,
        RoutinesHydrate(
          [
            for (final item in items)
              if (item.isFamily) item,
          ],
          [
            for (final item in items)
              if (!item.isFamily) item,
          ],
        ),
      );
    } on ApiFailure catch (failure) {
      state = routinesReduce(
        state,
        failure.code > 0
            ? RoutinesError(failure.code)
            : const RoutinesOffline(),
      );
    }
  }

  void setScope(RoutineScope scope) {
    state = routinesReduce(state, RoutinesSetScope(scope));
  }

  void setRole(Role role) {
    state = routinesReduce(state, RoutinesSetRole(role));
  }

  void put(UiRoutine item) {
    state = routinesReduce(state, RoutinesUpsert(item));
  }
}
