// 新闻屏：列表 + 空态 + 错误态 + 五态角标（手册 C4.2 / 7.4）。
// 界面不碰网络形状，只把 listGateway 的结果交给 news_state 的纯函数。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_failure.dart';
import '../../state/auth_controller.dart';
import '../../state/list_gateway_provider.dart';
import '../../state/news_state.dart';

const Map<NewsBadge, String> _badgeText = {
  NewsBadge.synced: '已同步',
  NewsBadge.pending: '同步中',
  NewsBadge.offline: '离线，稍后重试',
  NewsBadge.gap: '数据缺口，请下拉刷新',
  NewsBadge.error: '出错了',
};

class NewsScreen extends ConsumerStatefulWidget {
  const NewsScreen({super.key, this.role = 'GUEST'});

  /// 角色由外壳按会话注入；默认 GUEST 是「最小权限」，漏传时不会露出源管理。
  final String role;

  @override
  ConsumerState<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends ConsumerState<NewsScreen> {
  NewsState _state = initialNewsState();

  @override
  void initState() {
    super.initState();
    _state = newsReduce(_state, NewsSetRole(widget.role));
    _load();
  }

  @override
  void didUpdateWidget(covariant NewsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      setState(() {
        _state = newsReduce(_state, NewsSetRole(widget.role));
      });
    }
  }

  String get _token =>
      ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';

  /// 本屏的 resource 与 arrayKey 都是 news：服务端返回 `{"news": [...]}`。
  Future<void> _load() async {
    try {
      final rows = await ref.read(listGatewayProvider).list(
            'news',
            token: _token,
            arrayKey: 'news',
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _state = newsReduce(
          _state,
          NewsHydrate([for (final row in rows) NewsItem.fromJson(row)], const []),
        );
      });
    } on ApiFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() {
        // 负码是「形状不符/链路断了」这类非契约失败，旧 React 走 offline 兜底。
        _state = failure.code <= 0
            ? newsReduce(_state, const NewsOffline())
            : newsReduce(_state, NewsError(failure.code));
      });
    }
  }

  /// 阅读状态客户端胜（news_reads 由客户端写），先本地置读再等同步。
  void _markRead(String id) {
    setState(() {
      _state = newsReduce(_state, NewsMarkRead(id));
    });
  }

  Widget _banner() {
    final needsRetry = _state.badge == NewsBadge.offline ||
        _state.badge == NewsBadge.gap;
    if (!needsRetry) {
      return const SizedBox.shrink();
    }
    // 角标文案已经在标题栏展示，这里只补一个重试入口，避免同一句话出现两次。
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const Key('newsRetry'),
          onPressed: _load,
          child: const Text('重试'),
        ),
      ),
    );
  }

  Widget _body() {
    if (_state.badge == NewsBadge.error) {
      return Center(
        child: Column(
          key: const Key('newsError'),
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('新闻加载失败'),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('newsRetry'),
              onPressed: _load,
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }
    if (_state.items.isEmpty) {
      return const Center(child: Text('还没有新闻', key: Key('newsEmpty')));
    }
    return ListView.builder(
      key: const Key('newsList'),
      itemCount: _state.items.length,
      itemBuilder: (context, index) {
        final item = _state.items[index];
        return ListTile(
          title: Text(item.title),
          subtitle: Text(_subtitle(item)),
          trailing: item.read
              ? null
              : Icon(Icons.fiber_manual_record,
                  key: Key('newsUnread-${item.id}'), size: 10),
          onTap: () => _markRead(item.id),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('📰 新闻聚合'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[_state.badge] ?? '',
                key: const Key('newsBadge'),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _banner(),
          Expanded(child: _body()),
        ],
      ),
    );
  }
}

/// 副标题就是「来源 + 时间」；来源取 host，取不到时用域名原串兜底。
String _subtitle(NewsItem item) {
  final host = Uri.tryParse(item.sourceUrl)?.host ?? '';
  final source = host.isNotEmpty
      ? host
      : (item.sourceUrl.isEmpty ? '未知来源' : item.sourceUrl);
  return item.time.isEmpty ? source : '$source · ${_shortTime(item.time)}';
}

/// RFC3339 的日期时间够界面用，秒和时区对列表没信息量。
String _shortTime(String raw) {
  final at = raw.indexOf('T');
  if (at <= 0) {
    return raw;
  }
  final minutes = at + 6;
  final tail = raw.length >= minutes ? raw.substring(0, minutes) : raw;
  return tail.replaceFirst('T', ' ');
}
