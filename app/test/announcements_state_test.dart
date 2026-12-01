// 公告状态机单测：逐条对应 ui/src/screens/announcements/reducer.test.ts 的分支。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/announcements_state.dart';
import 'package:relax_app/state/chat_state.dart';

UiAnnouncement _ann(String id, bool read) => UiAnnouncement(
      id: id,
      title: '公告$id',
      body: '内容',
      read: read,
    );

void main() {
  group('announcementReduce 未读角标', () {
    test('初始为已同步、无公告、无下载', () {
      final state = initialAnnouncementState();
      expect(state.badge, ChatBadge.synced);
      expect(state.items, isEmpty);
      expect(state.unreadCount, 0);
      expect(state.errorCode, isNull);
      expect(state.downloads, isEmpty);
    });

    test('hydrate 计算未读条数并清空旧错误与下载', () {
      var state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementError(1006),
      );
      state = announcementReduce(
        state,
        const AnnouncementDownloadStart('att-1'),
      );
      state = announcementReduce(
        state,
        AnnouncementHydrate([_ann('a', false), _ann('b', true), _ann('c', false)]),
      );
      expect(state.unreadCount, 2);
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
      expect(state.downloads, isEmpty);
    });

    test('markRead 只减对应公告的未读，重复标记不重复减', () {
      var state = announcementReduce(
        const AnnouncementState(),
        AnnouncementHydrate([_ann('a', false), _ann('b', false)]),
      );
      state = announcementReduce(state, const AnnouncementMarkRead('a'));
      expect(state.unreadCount, 1);
      state = announcementReduce(state, const AnnouncementMarkRead('a'));
      expect(state.unreadCount, 1);
      expect(state.items.first.read, isTrue);
    });

    test('全部已读 → 未读归零', () {
      var state = announcementReduce(
        const AnnouncementState(),
        AnnouncementHydrate([_ann('a', false), _ann('b', false)]),
      );
      state = announcementReduce(state, const AnnouncementMarkRead('a'));
      state = announcementReduce(state, const AnnouncementMarkRead('b'));
      expect(state.unreadCount, 0);
      expect(state.items.every((a) => a.read), isTrue);
    });
  });

  group('announcementReduce 附件下载', () {
    test('downloadStart → downloading + 下载中角标', () {
      final state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementDownloadStart('att-1'),
      );
      expect(state.downloads['att-1'], AnnouncementDownload.downloading);
      expect(state.badge, ChatBadge.pending);
    });

    test('downloadStart 清掉旧错误码', () {
      var state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementError(1006),
      );
      state = announcementReduce(
        state,
        const AnnouncementDownloadStart('att-1'),
      );
      expect(state.errorCode, isNull);
    });

    test('downloadDone 后无其它下载 → 已同步', () {
      var state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementDownloadStart('att-1'),
      );
      state = announcementReduce(
        state,
        const AnnouncementDownloadDone('att-1'),
      );
      expect(state.downloads['att-1'], AnnouncementDownload.done);
      expect(state.badge, ChatBadge.synced);
    });

    test('并行下载：一个完成另一个仍下载 → 保持下载中', () {
      var state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementDownloadStart('att-1'),
      );
      state = announcementReduce(
        state,
        const AnnouncementDownloadStart('att-2'),
      );
      state = announcementReduce(
        state,
        const AnnouncementDownloadDone('att-1'),
      );
      expect(state.badge, ChatBadge.pending);
      state = announcementReduce(
        state,
        const AnnouncementDownloadDone('att-2'),
      );
      expect(state.badge, ChatBadge.synced);
    });

    test('downloadFailed 标记 failed 且按码定角标与错误码', () {
      final state = announcementReduce(
        const AnnouncementState(),
        const AnnouncementDownloadFailed('att-1', 3001),
      );
      expect(state.downloads['att-1'], AnnouncementDownload.failed);
      expect(state.badge, ChatBadge.offline);
      expect(state.errorCode, 3001);
    });
  });

  group('announcementReduce 五态角标', () {
    test('3001/3002/3003 → 离线，3004 → 缺口，其它 → 错误', () {
      for (final code in [3001, 3002, 3003]) {
        final state = announcementReduce(
          const AnnouncementState(),
          AnnouncementError(code),
        );
        expect(state.badge, ChatBadge.offline, reason: 'code=$code');
        expect(state.errorCode, code);
      }
      expect(
        announcementReduce(const AnnouncementState(), const AnnouncementError(3004))
            .badge,
        ChatBadge.gap,
      );
      final other = announcementReduce(
        const AnnouncementState(),
        const AnnouncementError(1006),
      );
      expect(other.badge, ChatBadge.error);
      expect(other.errorCode, 1006);
    });

    test('offline/gap 动作直接切角标，synced 清错误码', () {
      final offline = announcementReduce(
        const AnnouncementState(),
        const AnnouncementOffline(),
      );
      expect(offline.badge, ChatBadge.offline);
      expect(
        announcementReduce(offline, const AnnouncementGap()).badge,
        ChatBadge.gap,
      );
      final errored = announcementReduce(
        const AnnouncementState(),
        const AnnouncementError(1006),
      );
      final synced = announcementReduce(errored, const AnnouncementSynced());
      expect(synced.badge, ChatBadge.synced);
      expect(synced.errorCode, isNull);
    });

    test('badgeForFailure 复用聊天屏的错误码映射', () {
      expect(badgeForFailure(3001), ChatBadge.offline);
      expect(badgeForFailure(3002), ChatBadge.offline);
      expect(badgeForFailure(3003), ChatBadge.offline);
      expect(badgeForFailure(3004), ChatBadge.gap);
      expect(badgeForFailure(1006), ChatBadge.error);
    });
  });
}
