// 公告屏：列表 + 空态 + 错误态 + 五态角标（手册 C4.1、7.4）。
// 界面只负责取数与派发动作，所有状态迁移留在 announcements_state 的纯函数里。
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_failure.dart';
import '../../state/announcements_state.dart';
import '../../state/auth_controller.dart';
import '../../state/chat_state.dart';
import '../../state/list_gateway_provider.dart';

/// 服务端白名单里的资源名与响应数组键同名，抽常量避免两处写错。
const String _resource = 'announcements';

const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '下载中',
  ChatBadge.offline: '服务端离线，内容已存本地',
  ChatBadge.gap: '已完成但有缺口',
  ChatBadge.error: '错误',
};

String _str(Object? value) => value is String ? value : '';

UiAnnouncement _parseAnnouncement(Map<String, dynamic> raw) {
  final attachments = raw['attachmentIds'];
  return UiAnnouncement(
    id: _str(raw['id']),
    title: _str(raw['title']),
    body: _str(raw['body']),
    pinned: raw['pinned'] == true,
    read: raw['read'] == true,
    // 服务端字段名在旧契约里是 camelCase；兼容 snake_case 免得丢时间。
    createdAt: _str(raw['createdAt'] ?? raw['created_at']),
    attachmentIds: [
      if (attachments is List)
        for (final att in attachments)
          if (att is String) att,
    ],
  );
}

/// 摘要只截一次，避免 ListView 重建时反复分配大字符串。
String _summary(String body) {
  const limit = 48;
  if (body.length <= limit) {
    return body;
  }
  return '${body.substring(0, limit)}…';
}

class AnnouncementsScreen extends ConsumerStatefulWidget {
  const AnnouncementsScreen({super.key});

  @override
  ConsumerState<AnnouncementsScreen> createState() =>
      _AnnouncementsScreenState();
}

class _AnnouncementsScreenState extends ConsumerState<AnnouncementsScreen> {
  AnnouncementState _state = initialAnnouncementState();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_hydrate());
  }

  Future<void> _hydrate() async {
    final source = ref.read(listGatewayProvider);
    final token =
        ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';
    try {
      final rows = await source.list(
        _resource,
        token: token,
        arrayKey: _resource,
      );
      _apply(AnnouncementHydrate([for (final row in rows) _parseAnnouncement(row)]));
    } on ApiFailure catch (failure) {
      _apply(AnnouncementError(failure.code));
    } catch (_) {
      // 无错误码的异常（契约外的中断）对应 TS 的 errorCodeOf === null → 离线横幅。
      _apply(const AnnouncementOffline());
    }
  }

  void _apply(AnnouncementAction action) {
    if (!mounted) {
      return;
    }
    setState(() {
      _loading = false;
      _state = announcementReduce(_state, action);
    });
  }

  void _markRead(String id) {
    setState(() {
      _state = announcementReduce(_state, AnnouncementMarkRead(id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('公告'),
        actions: [
          if (_state.unreadCount > 0)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  '${_state.unreadCount}',
                  key: const Key('announcementsUnreadCount'),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[_state.badge] ?? '',
                key: const Key('announcementsBadge'),
              ),
            ),
          ),
        ],
      ),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_state.badge == ChatBadge.error) {
      return _errorView();
    }
    if (_state.items.isEmpty) {
      return const Center(
        child: Text('还没有公告', key: Key('announcementsEmpty')),
      );
    }
    return ListView.builder(
      key: const Key('announcementsList'),
      itemCount: _state.items.length,
      itemBuilder: (context, index) => _tile(_state.items[index]),
    );
  }

  Widget _errorView() {
    final code = _state.errorCode;
    return Center(
      key: const Key('announcementsError'),
      child: Text(code == null ? '公告加载失败' : '公告加载失败（$code）'),
    );
  }

  Widget _tile(UiAnnouncement item) {
    final theme = Theme.of(context);
    return ListTile(
      onTap: () => _markRead(item.id),
      leading: item.pinned ? const Icon(Icons.push_pin, size: 18) : null,
      title: Text(
        item.title,
        style: TextStyle(
          fontWeight: item.read ? FontWeight.normal : FontWeight.w600,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _summary(item.body),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (item.createdAt.isNotEmpty)
            Text(item.createdAt, style: theme.textTheme.bodySmall),
        ],
      ),
      trailing: item.read
          ? null
          : const Icon(Icons.circle, size: 8, color: Colors.blue),
    );
  }
}
