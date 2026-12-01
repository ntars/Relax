// 设置屏纯函数 reducer：与 ui/src/screens/settings/reducer.ts 逐分支等价
// （回收站、审计只读页、能力控制、五态角标）。
// 能力表是 ui/src/gen/capabilities.ts 的手抄镜像；客户端隐藏开关只是体验，
// 服务端中间件才是唯一判定点，所以这里不做任何本地放行。
import 'chat_state.dart';

enum Role {
  owner('OWNER', '主人'),
  admin('ADMIN', '管理员'),
  member('MEMBER', '成员'),
  child('CHILD', '孩子'),
  guest('GUEST', '访客');

  const Role(this.wire, this.label);

  /// 服务端会话里 role 是字符串，界面只认这五个大写值。
  final String wire;
  final String label;

  static Role fromWire(String? raw) {
    for (final role in values) {
      if (role.wire == raw) {
        return role;
      }
    }
    // 未知角色按最小权限处理：宁可少显示，不可多显示。
    return guest;
  }
}

/// 与 capabilities.ts 一一对应；新增能力先改契约再抄这里。
const Map<String, Set<Role>> capabilities = <String, Set<Role>>{
  'clear_recycle_bin': <Role>{Role.owner},
  'create_announcements': <Role>{Role.owner, Role.admin, Role.member},
  'create_schedules': <Role>{Role.owner, Role.admin, Role.member},
  'delete_announcements': <Role>{Role.owner, Role.admin},
  'delete_any_file': <Role>{Role.owner, Role.admin},
  'edit_announcements': <Role>{Role.owner, Role.admin, Role.member},
  'edit_personal_routine': <Role>{
    Role.owner,
    Role.admin,
    Role.member,
    Role.child,
  },
  'edit_personal_schedule': <Role>{
    Role.owner,
    Role.admin,
    Role.member,
    Role.child,
  },
  'edit_system_config': <Role>{Role.owner},
  'manage_family_routines': <Role>{Role.owner, Role.admin},
  'manage_members': <Role>{Role.owner, Role.admin},
  'manage_news_sources': <Role>{Role.owner, Role.admin},
  'mention_others': <Role>{Role.owner, Role.admin, Role.member},
  'read_announcements': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'read_audit_log': <Role>{Role.owner},
  'read_files': <Role>{
    Role.owner,
    Role.admin,
    Role.member,
    Role.child,
    Role.guest,
  },
  'read_messages': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'read_news': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'read_photos': <Role>{
    Role.owner,
    Role.admin,
    Role.member,
    Role.child,
    Role.guest,
  },
  'read_routines': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'read_schedules': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'restore_any_file': <Role>{Role.owner, Role.admin},
  'revoke_devices': <Role>{Role.owner, Role.admin},
  'send_messages': <Role>{Role.owner, Role.admin, Role.member, Role.child},
  'trigger_backup': <Role>{Role.owner, Role.admin},
  'upload_files': <Role>{Role.owner, Role.admin, Role.member},
};

bool canClearRecycleBin(Role role) =>
    capabilities['clear_recycle_bin']?.contains(role) ?? false;

bool canRestoreAnyFile(Role role) =>
    capabilities['restore_any_file']?.contains(role) ?? false;

bool canReadAuditLog(Role role) =>
    capabilities['read_audit_log']?.contains(role) ?? false;

class RecycleItem {
  const RecycleItem({
    required this.id,
    required this.name,
    required this.recycledAt,
  });

  final String id;
  final String name;
  final String recycledAt;
}

class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.actorId,
    required this.action,
    required this.targetType,
    required this.targetId,
    required this.createdAt,
  });

  final int id;
  final String actorId;
  final String action;
  final String targetType;
  final String targetId;
  final String createdAt;
}

class SettingsState {
  const SettingsState({
    this.recycle = const <RecycleItem>[],
    this.audit = const <AuditEntry>[],
    this.role = Role.guest,
    this.badge = ChatBadge.synced,
    this.errorCode,
    this.lastAction,
  });

  final List<RecycleItem> recycle;
  final List<AuditEntry> audit;
  final Role role;
  final ChatBadge badge;
  final int? errorCode;
  final String? lastAction;

  /// 与 TS 的对象展开对齐：只有显式传 clearError / clearLastAction 才清空，
  /// 其余分支保留原值（例如 restored 只改 recycle/lastAction/badge）。
  SettingsState copyWith({
    List<RecycleItem>? recycle,
    List<AuditEntry>? audit,
    Role? role,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
    String? lastAction,
    bool clearLastAction = false,
  }) {
    return SettingsState(
      recycle: recycle ?? this.recycle,
      audit: audit ?? this.audit,
      role: role ?? this.role,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      lastAction: clearLastAction ? null : (lastAction ?? this.lastAction),
    );
  }
}

sealed class SettingsAction {
  const SettingsAction();
}

class SettingsSetRole extends SettingsAction {
  const SettingsSetRole(this.role);
  final Role role;
}

class SettingsRecycleLoaded extends SettingsAction {
  const SettingsRecycleLoaded(this.items);
  final List<RecycleItem> items;
}

class SettingsAuditLoaded extends SettingsAction {
  const SettingsAuditLoaded(this.entries);
  final List<AuditEntry> entries;
}

class SettingsRestored extends SettingsAction {
  const SettingsRestored(this.id);
  final String id;
}

class SettingsCleared extends SettingsAction {
  const SettingsCleared();
}

class SettingsOffline extends SettingsAction {
  const SettingsOffline();
}

class SettingsGap extends SettingsAction {
  const SettingsGap();
}

class SettingsError extends SettingsAction {
  const SettingsError(this.code);
  final int code;
}

class SettingsSynced extends SettingsAction {
  const SettingsSynced();
}

SettingsState settingsReduce(SettingsState state, SettingsAction action) {
  switch (action) {
    case SettingsSetRole(role: final role):
      return state.copyWith(role: role);
    case SettingsRecycleLoaded(items: final items):
      return state.copyWith(
        recycle: List<RecycleItem>.unmodifiable(items),
        badge: ChatBadge.synced,
        clearError: true,
      );
    case SettingsAuditLoaded(entries: final entries):
      return state.copyWith(audit: List<AuditEntry>.unmodifiable(entries));
    case SettingsRestored(id: final id):
      return state.copyWith(
        recycle: List<RecycleItem>.unmodifiable(
          state.recycle.where((item) => item.id != id),
        ),
        lastAction: '已恢复',
        badge: ChatBadge.synced,
      );
    case SettingsCleared():
      return state.copyWith(
        recycle: const <RecycleItem>[],
        lastAction: '回收站已清空',
        badge: ChatBadge.synced,
      );
    case SettingsOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case SettingsGap():
      return state.copyWith(badge: ChatBadge.gap);
    case SettingsError(code: final code):
      // 与聊天屏共享同一张失败映射：3001/3002/3003 离线、3004 缺口、其余错误。
      return state.copyWith(badge: badgeForFailure(code), errorCode: code);
    case SettingsSynced():
      return state.copyWith(badge: ChatBadge.synced, clearError: true);
  }
}

/// 设置屏里可见的能力行：键在能力表里、且该角色被授予时才出现在界面上。
class CapabilityRow {
  const CapabilityRow(this.key, this.label);

  final String key;
  final String label;
}

const List<CapabilityRow> settingsCapabilityRows = <CapabilityRow>[
  CapabilityRow('read_files', '读取文件'),
  CapabilityRow('send_messages', '发送消息'),
  CapabilityRow('upload_files', '上传文件'),
  CapabilityRow('restore_any_file', '恢复任意文件'),
  CapabilityRow('clear_recycle_bin', '清空回收站'),
  CapabilityRow('manage_members', '管理成员'),
  CapabilityRow('revoke_devices', '撤销设备'),
  CapabilityRow('trigger_backup', '触发备份'),
  CapabilityRow('edit_system_config', '修改系统配置'),
  CapabilityRow('read_audit_log', '查看审计日志'),
];

List<CapabilityRow> visibleCapabilityRows(Role role) => <CapabilityRow>[
  for (final row in settingsCapabilityRows)
    if (capabilities[row.key]?.contains(role) ?? false) row,
];
