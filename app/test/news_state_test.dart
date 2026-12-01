// 新闻状态机单测：对应 ui/src/screens/news/reducer.test.ts 的分支，逐条等价。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/state/news_state.dart';

const _item = NewsItem(id: 'n1', title: '新闻', sourceUrl: 'https://x');

NewsState _hydrated({List<NewsItem> items = const [], List<NewsFeed> feeds = const []}) {
  return newsReduce(initialNewsState(), NewsHydrate(items, feeds));
}

void main() {
  group('initialNewsState', () {
    test('空列表、GUEST、已同步、无错误码', () {
      final state = initialNewsState();
      expect(state.items, isEmpty);
      expect(state.feeds, isEmpty);
      expect(state.role, 'GUEST');
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });
  });

  group('canManageFeeds', () {
    test('OWNER/ADMIN 可见，MEMBER/CHILD/GUEST 不可见', () {
      expect(canManageFeeds('OWNER'), isTrue);
      expect(canManageFeeds('ADMIN'), isTrue);
      expect(canManageFeeds('MEMBER'), isFalse);
      expect(canManageFeeds('CHILD'), isFalse);
      expect(canManageFeeds('GUEST'), isFalse);
    });
  });

  group('新闻与源列表', () {
    test('hydrate 载入新闻与源并转已同步', () {
      final state = _hydrated(
        items: const [_item],
        feeds: const [
          NewsFeed(id: 'f1', title: '源', url: 'https://x/feed'),
        ],
      );
      expect(state.items, hasLength(1));
      expect(state.feeds, hasLength(1));
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });

    test('hydrate 会清掉上一次的错误态', () {
      final errored = newsReduce(
        initialNewsState(),
        const NewsError(NewsErrorCode.feedParseFailed),
      );
      final state = newsReduce(errored, const NewsHydrate([_item], []));
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });

    test('hydrate 后列表不可被外部改写', () {
      final items = [_item];
      final state = newsReduce(initialNewsState(), NewsHydrate(items, const []));
      expect(() => state.items.add(_item), throwsUnsupportedError);
    });

    test('markRead 只改对应项', () {
      final state = _hydrated(
        items: const [
          NewsItem(id: 'n1', title: 'a', sourceUrl: ''),
          NewsItem(id: 'n2', title: 'b', sourceUrl: ''),
        ],
      );
      final after = newsReduce(state, const NewsMarkRead('n1'));
      expect(after.items[0].read, isTrue);
      expect(after.items[1].read, isFalse);
    });

    test('markRead 不存在的 id 不改任何项', () {
      final after = newsReduce(_hydrated(items: const [_item]), const NewsMarkRead('nope'));
      expect(after.items.single.read, isFalse);
    });

    test('addFeed / removeFeed 增删源', () {
      final added = newsReduce(
        initialNewsState(),
        const NewsAddFeed(NewsFeed(id: 'f1', title: '源', url: 'https://x')),
      );
      expect(added.feeds, hasLength(1));
      final removed = newsReduce(added, const NewsRemoveFeed('f1'));
      expect(removed.feeds, isEmpty);
    });

    test('removeFeed 只删命中的源', () {
      final state = _hydrated(
        feeds: const [
          NewsFeed(id: 'f1', title: 'a', url: 'https://a'),
          NewsFeed(id: 'f2', title: 'b', url: 'https://b'),
        ],
      );
      final after = newsReduce(state, const NewsRemoveFeed('f1'));
      expect(after.feeds.single.id, 'f2');
    });

    test('setRole 切换源管理可见性依据', () {
      final admin = newsReduce(initialNewsState(), const NewsSetRole('ADMIN'));
      expect(canManageFeeds(admin.role), isTrue);
      final member = newsReduce(admin, const NewsSetRole('MEMBER'));
      expect(canManageFeeds(member.role), isFalse);
    });
  });

  group('五态角标', () {
    test('源不可达 4004 → 离线并记错误码', () {
      final state = newsReduce(
        initialNewsState(),
        const NewsError(NewsErrorCode.feedUnreachable),
      );
      expect(state.badge, ChatBadge.offline);
      expect(state.errorCode, 4004);
    });

    test('网络/TLS/契约失败 → 离线', () {
      for (final code in [
        ChatErrorCode.serverUnreachable,
        ChatErrorCode.tlsUntrusted,
        ChatErrorCode.contractMismatch,
      ]) {
        expect(newsBadgeForFailure(code), ChatBadge.offline, reason: 'code=$code');
      }
    });

    test('游标过期 → 缺口；源解析失败 → 错误', () {
      expect(newsBadgeForFailure(ChatErrorCode.cursorExpired), ChatBadge.gap);
      expect(newsBadgeForFailure(NewsErrorCode.feedParseFailed), ChatBadge.error);
      expect(newsBadgeForFailure(-1), ChatBadge.error);
    });

    test('offline/gap/synced 动作直接切角标', () {
      expect(newsReduce(initialNewsState(), const NewsOffline()).badge,
          ChatBadge.offline);
      expect(newsReduce(initialNewsState(), const NewsGap()).badge, ChatBadge.gap);
      final off = newsReduce(initialNewsState(), const NewsOffline());
      expect(newsReduce(off, const NewsSynced()).badge, ChatBadge.synced);
    });

    test('synced 清掉错误码', () {
      var state = newsReduce(initialNewsState(), const NewsError(5005));
      expect(state.errorCode, 5005);
      state = newsReduce(state, const NewsSynced());
      expect(state.errorCode, isNull);
      expect(state.badge, ChatBadge.synced);
    });

    test('切角标不动列表', () {
      final state = _hydrated(items: const [_item]);
      final after = newsReduce(state, const NewsGap());
      expect(after.items, hasLength(1));
      expect(after.items.single.title, '新闻');
    });
  });
}
