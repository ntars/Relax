// 新闻状态机：与 ui/src/screens/news/reducer.ts 逐分支等价（手册 C4.2 / 7.4）。
// 角标复用聊天屏的 ChatBadge 与 badgeForFailure：五态语义全应用同一套，
// 只有 4004（新闻源不可达）在新闻语境里也算「稍后重试」，先拦一层再委托。
import 'chat_state.dart';

/// 新闻侧错误码补遗：chat_state 只登记了同步链路用到的四个码。
class NewsErrorCode {
  const NewsErrorCode._();

  static const int feedUnreachable = 4004;
  static const int feedParseFailed = 5005;
}

/// 五态角标不自建枚举，复用聊天屏的定义，避免两屏文案与语义漂移。
typedef NewsBadge = ChatBadge;

/// 源管理入口的角色集合，对应 gen/capabilities 的 manage_news_sources。
const Set<String> _feedManagerRoles = {'OWNER', 'ADMIN'};

class NewsItem {
  const NewsItem({
    required this.id,
    required this.title,
    this.sourceUrl = '',
    this.time = '',
    this.read = false,
  });

  /// 服务端新闻桩字段是 snake_case（source_url/created_at/state），
  /// 旧 React 的 camelCase 也一并认，迁壳期间两边数据源都能进。
  factory NewsItem.fromJson(Map<String, dynamic> json) {
    final state = json['state'] as String?;
    final flag = json['read'];
    return NewsItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      sourceUrl:
          json['source_url'] as String? ?? json['sourceUrl'] as String? ?? '',
      time: json['published_at'] as String? ??
          json['created_at'] as String? ??
          json['time'] as String? ??
          '',
      read: flag is bool ? flag : state == 'read',
    );
  }

  final String id;
  final String title;
  final String sourceUrl;
  final String time;
  final bool read;

  NewsItem copyWith({bool? read}) => NewsItem(
        id: id,
        title: title,
        sourceUrl: sourceUrl,
        time: time,
        read: read ?? this.read,
      );
}

class NewsFeed {
  const NewsFeed({
    required this.id,
    required this.title,
    required this.url,
    this.enabled = true,
  });

  final String id;
  final String title;
  final String url;
  final bool enabled;
}

class NewsState {
  const NewsState({
    this.items = const [],
    this.feeds = const [],
    this.role = 'GUEST',
    this.badge = ChatBadge.synced,
    this.errorCode,
  });

  final List<NewsItem> items;
  final List<NewsFeed> feeds;
  final String role;
  final ChatBadge badge;
  final int? errorCode;

  NewsState copyWith({
    List<NewsItem>? items,
    List<NewsFeed>? feeds,
    String? role,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
  }) {
    return NewsState(
      items: items ?? this.items,
      feeds: feeds ?? this.feeds,
      role: role ?? this.role,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

NewsState initialNewsState() => const NewsState();

/// 源管理入口是否可见：只看能力角色数组，界面不写角色比较。
bool canManageFeeds(String role) => _feedManagerRoles.contains(role);

/// 新闻角标判定：4004 与网络/TLS/契约同归离线，游标过期是缺口，其余是错误。
NewsBadge newsBadgeForFailure(int code) {
  if (code == NewsErrorCode.feedUnreachable) {
    return ChatBadge.offline;
  }
  return badgeForFailure(code);
}

sealed class NewsAction {
  const NewsAction();
}

class NewsHydrate extends NewsAction {
  const NewsHydrate(this.items, this.feeds);
  final List<NewsItem> items;
  final List<NewsFeed> feeds;
}

class NewsSetRole extends NewsAction {
  const NewsSetRole(this.role);
  final String role;
}

class NewsAddFeed extends NewsAction {
  const NewsAddFeed(this.feed);
  final NewsFeed feed;
}

class NewsRemoveFeed extends NewsAction {
  const NewsRemoveFeed(this.id);
  final String id;
}

class NewsMarkRead extends NewsAction {
  const NewsMarkRead(this.id);
  final String id;
}

class NewsOffline extends NewsAction {
  const NewsOffline();
}

class NewsGap extends NewsAction {
  const NewsGap();
}

class NewsError extends NewsAction {
  const NewsError(this.code);
  final int code;
}

class NewsSynced extends NewsAction {
  const NewsSynced();
}

NewsState newsReduce(NewsState state, NewsAction action) {
  switch (action) {
    case NewsHydrate(items: final items, feeds: final feeds):
      return state.copyWith(
        items: List.unmodifiable(items),
        feeds: List.unmodifiable(feeds),
        badge: ChatBadge.synced,
        clearError: true,
      );
    case NewsSetRole(role: final role):
      return state.copyWith(role: role);
    case NewsAddFeed(feed: final feed):
      return state.copyWith(feeds: [...state.feeds, feed]);
    case NewsRemoveFeed(id: final id):
      return state.copyWith(
        feeds: [
          for (final feed in state.feeds)
            if (feed.id != id) feed,
        ],
      );
    case NewsMarkRead(id: final id):
      return state.copyWith(
        items: [
          for (final item in state.items)
            item.id == id ? item.copyWith(read: true) : item,
        ],
      );
    case NewsOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case NewsGap():
      return state.copyWith(badge: ChatBadge.gap);
    case NewsError(code: final code):
      return state.copyWith(badge: newsBadgeForFailure(code), errorCode: code);
    case NewsSynced():
      return state.copyWith(badge: ChatBadge.synced, clearError: true);
  }
}
