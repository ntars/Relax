// 服务端状态屏：连接 / 证书 / 契约版本三行 + 五态角标 + 离线与缺口横幅。
// 判定全在 status_state.dart 纯函数里；本文件只按 state 渲染，不触网。
import 'package:material_ui/material_ui.dart';

import '../../state/chat_state.dart';
import '../../state/status_state.dart';

const Map<ChatBadge, String> _badgeText = <ChatBadge, String>{
  ChatBadge.synced: '服务端正常',
  ChatBadge.pending: '检查中',
  ChatBadge.offline: '服务端离线，内容已存本地',
  ChatBadge.gap: '服务端有缺口',
  ChatBadge.error: '服务端错误',
};

class StatusScreen extends StatelessWidget {
  const StatusScreen({
    super.key,
    this.state = const ServerStatusState(),
    this.onReload,
  });

  /// 纯状态注入：Shell 把 doctor 结果转换成 ServerStatusState 后传进来。
  final ServerStatusState state;

  /// 为空时不渲染「重新检查」，避免界面持有它拿不到的数据层。
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('服务端状态'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[state.badge] ?? '',
                key: const Key('statusBadge'),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ..._banners(context),
          Column(
            key: const Key('statusRows'),
            children: [
              _row('连接', _connectionText()),
              _row('证书', _certText()),
              _row('契约版本', state.info?.contractVersion ?? '未知'),
            ],
          ),
          if (onReload != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: OutlinedButton(
                key: const Key('statusReload'),
                onPressed: onReload,
                child: const Text('重新检查'),
              ),
            ),
        ],
      ),
    );
  }

  /// 角标已经表达离线时，连接行不能再自相矛盾地写「已连接」。
  String _connectionText() {
    final info = state.info;
    if (state.badge == ChatBadge.offline) {
      return '不可达';
    }
    if (info == null) {
      return '未知';
    }
    return info.ok ? '已连接' : '不可达';
  }

  String _certText() {
    final days = state.info?.certDaysRemaining;
    return days == null ? '未配置' : '剩余 $days 天';
  }

  List<Widget> _banners(BuildContext context) {
    final degraded = state.degraded;
    return <Widget>[
      if (state.badge == ChatBadge.offline)
        _banner(context, '服务端离线，内容已存本地', const Key('statusOfflineBanner')),
      if (state.badge == ChatBadge.gap && degraded != null)
        _banner(context, degraded, const Key('statusGapBanner')),
      if (state.errorCode != null)
        _banner(
          context,
          '错误码 ${state.errorCode}',
          const Key('statusErrorBanner'),
        ),
    ];
  }

  Widget _banner(BuildContext context, String text, Key key) {
    return Container(
      key: key,
      width: double.infinity,
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text(text),
    );
  }

  Widget _row(String label, String value) {
    return ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(value, key: ValueKey<String>('statusRow_$label')),
    );
  }
}
