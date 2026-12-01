// 公告状态机：与 ui/src/screens/announcements/reducer.ts 逐分支等价（手册 C4.1、7.4）。
// 角标语义复用聊天的 ChatBadge/badgeForFailure：两屏共用同一套五态定义，
// 各自重写一份会在错误码映射上悄悄漂移。
import 'chat_state.dart';

/// 附件下载子态：idle → downloading → done / failed。
enum AnnouncementDownload { idle, downloading, done, failed }

class UiAnnouncement {
  const UiAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    this.pinned = false,
    this.read = false,
    this.createdAt = '',
    this.attachmentIds = const [],
  });

  final String id;
  final String title;
  final String body;
  final bool pinned;
  final bool read;

  /// TS 侧界面未渲染时间；这里保留服务端字段，缺省空串即不显示。
  final String createdAt;
  final List<String> attachmentIds;

  UiAnnouncement copyWith({bool? read}) => UiAnnouncement(
        id: id,
        title: title,
        body: body,
        pinned: pinned,
        read: read ?? this.read,
        createdAt: createdAt,
        attachmentIds: attachmentIds,
      );
}

class AnnouncementState {
  const AnnouncementState({
    this.items = const [],
    this.unreadCount = 0,
    this.badge = ChatBadge.synced,
    this.errorCode,
    this.downloads = const {},
  });

  final List<UiAnnouncement> items;
  final int unreadCount;
  final ChatBadge badge;
  final int? errorCode;

  /// 附件 id → 下载子态。
  final Map<String, AnnouncementDownload> downloads;

  AnnouncementState copyWith({
    List<UiAnnouncement>? items,
    int? unreadCount,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
    Map<String, AnnouncementDownload>? downloads,
  }) {
    return AnnouncementState(
      items: items ?? this.items,
      unreadCount: unreadCount ?? this.unreadCount,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      downloads: downloads ?? this.downloads,
    );
  }
}

sealed class AnnouncementAction {
  const AnnouncementAction();
}

class AnnouncementHydrate extends AnnouncementAction {
  const AnnouncementHydrate(this.items);
  final List<UiAnnouncement> items;
}

class AnnouncementMarkRead extends AnnouncementAction {
  const AnnouncementMarkRead(this.id);
  final String id;
}

class AnnouncementDownloadStart extends AnnouncementAction {
  const AnnouncementDownloadStart(this.attachmentId);
  final String attachmentId;
}

class AnnouncementDownloadDone extends AnnouncementAction {
  const AnnouncementDownloadDone(this.attachmentId);
  final String attachmentId;
}

class AnnouncementDownloadFailed extends AnnouncementAction {
  const AnnouncementDownloadFailed(this.attachmentId, this.code);
  final String attachmentId;
  final int code;
}

class AnnouncementOffline extends AnnouncementAction {
  const AnnouncementOffline();
}

class AnnouncementGap extends AnnouncementAction {
  const AnnouncementGap();
}

class AnnouncementError extends AnnouncementAction {
  const AnnouncementError(this.code);
  final int code;
}

class AnnouncementSynced extends AnnouncementAction {
  const AnnouncementSynced();
}

AnnouncementState initialAnnouncementState() => const AnnouncementState();

int _countUnread(List<UiAnnouncement> items) {
  var n = 0;
  for (final a in items) {
    // 只数未读；等价于 TS 的 reduce，但避免把谓词写进累加表达式里。
    if (!a.read) {
      n++;
    }
  }
  return n;
}

AnnouncementState announcementReduce(
  AnnouncementState state,
  AnnouncementAction action,
) {
  switch (action) {
    case AnnouncementHydrate(items: final items):
      // 重新拉取后旧下载进度已无意义，一并清空。
      return AnnouncementState(
        items: List.unmodifiable(items),
        unreadCount: _countUnread(items),
        badge: ChatBadge.synced,
        downloads: const {},
      );
    case AnnouncementMarkRead(id: final id):
      final items = [
        for (final a in state.items) a.id == id ? a.copyWith(read: true) : a,
      ];
      return state.copyWith(items: items, unreadCount: _countUnread(items));
    case AnnouncementDownloadStart(attachmentId: final id):
      return state.copyWith(
        downloads: {...state.downloads, id: AnnouncementDownload.downloading},
        badge: ChatBadge.pending,
        clearError: true,
      );
    case AnnouncementDownloadDone(attachmentId: final id):
      final downloads = {...state.downloads, id: AnnouncementDownload.done};
      final hasDownloading =
          downloads.values.any((d) => d == AnnouncementDownload.downloading);
      return state.copyWith(
        downloads: downloads,
        badge: hasDownloading ? ChatBadge.pending : ChatBadge.synced,
      );
    case AnnouncementDownloadFailed(attachmentId: final id, code: final code):
      return state.copyWith(
        downloads: {...state.downloads, id: AnnouncementDownload.failed},
        badge: badgeForFailure(code),
        errorCode: code,
      );
    case AnnouncementOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case AnnouncementGap():
      return state.copyWith(badge: ChatBadge.gap);
    case AnnouncementError(code: final code):
      return state.copyWith(
        badge: badgeForFailure(code),
        errorCode: code,
      );
    case AnnouncementSynced():
      return state.copyWith(badge: ChatBadge.synced, clearError: true);
  }
}
