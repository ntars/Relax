// 服务端状态屏纯函数 reducer：与 ui/src/screens/settings/statusReducer.ts 逐分支等价。
// doctor 的 ok/complete/degraded 映射到五态角标：ok=false → 离线横幅，
// ok=true 但 complete=false → 有缺口（degraded 文案可展开）。
import 'chat_state.dart';

class ServerStatusInfo {
  const ServerStatusInfo({
    required this.ok,
    required this.complete,
    required this.degradedCount,
    required this.version,
    required this.contractVersion,
    this.certDaysRemaining,
  });

  final bool ok;
  final bool complete;
  final int degradedCount;
  final String version;
  final String contractVersion;

  /// null 表示这台机器没配证书（本地回环场景），界面显示「未配置」。
  final int? certDaysRemaining;
}

class ServerStatusState {
  const ServerStatusState({
    this.badge = ChatBadge.synced,
    this.info,
    this.degraded,
    this.errorCode,
  });

  final ChatBadge badge;
  final ServerStatusInfo? info;
  final String? degraded;
  final int? errorCode;

  /// 语义对齐 TS 的对象展开：默认保留旧值，清空必须显式声明。
  ServerStatusState copyWith({
    ChatBadge? badge,
    ServerStatusInfo? info,
    String? degraded,
    bool clearDegraded = false,
    int? errorCode,
    bool clearError = false,
  }) {
    return ServerStatusState(
      badge: badge ?? this.badge,
      info: info ?? this.info,
      degraded: clearDegraded ? null : (degraded ?? this.degraded),
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

sealed class ServerStatusAction {
  const ServerStatusAction();
}

class StatusLoaded extends ServerStatusAction {
  const StatusLoaded(this.info);
  final ServerStatusInfo info;
}

class StatusOffline extends ServerStatusAction {
  const StatusOffline();
}

class StatusGap extends ServerStatusAction {
  const StatusGap(this.degraded);
  final String degraded;
}

class StatusError extends ServerStatusAction {
  const StatusError(this.code);
  final int code;
}

ServerStatusState serverStatusReduce(
  ServerStatusState state,
  ServerStatusAction action,
) {
  switch (action) {
    case StatusLoaded(info: final info):
      if (!info.ok) {
        return state.copyWith(
          badge: ChatBadge.offline,
          info: info,
          clearError: true,
        );
      }
      if (!info.complete) {
        return state.copyWith(
          badge: ChatBadge.gap,
          info: info,
          degraded: '${info.degradedCount} 项降级，运行 relax doctor 查看明细',
        );
      }
      return state.copyWith(
        badge: ChatBadge.synced,
        info: info,
        clearDegraded: true,
        clearError: true,
      );
    case StatusOffline():
      return state.copyWith(badge: ChatBadge.offline, clearError: true);
    case StatusGap(degraded: final degraded):
      return state.copyWith(badge: ChatBadge.gap, degraded: degraded);
    case StatusError(code: final code):
      // 复用聊天屏的失败映射：只有网络/证书/契约类才归离线，其余算真错误。
      final offline = badgeForFailure(code) == ChatBadge.offline;
      return state.copyWith(
        badge: offline ? ChatBadge.offline : ChatBadge.error,
        errorCode: code,
      );
  }
}
