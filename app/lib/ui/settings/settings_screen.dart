// 设置屏：当前身份 + 能力可见性 + 回收站/审计（按能力表显隐）+ 状态入口 + 退出登录。
// 界面只读 state、只转发事件；客户端显隐只是体验，ACL 判定在服务端中间件。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/auth_controller.dart';
import '../../state/chat_state.dart';
import '../../state/settings_state.dart';
import 'status_screen.dart';

const Map<ChatBadge, String> _badgeText = <ChatBadge, String>{
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '同步中',
  ChatBadge.offline: '服务端离线，内容已存本地',
  ChatBadge.gap: '有缺口，请查看 degraded',
  ChatBadge.error: '出错了',
};

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.initialState = const SettingsState()});

  /// 纯状态注入：Shell 把已加载的回收站/审计数据从这里送进来，测试也走同一条路。
  final SettingsState initialState;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late SettingsState _state = widget.initialState;

  void _dispatch(SettingsAction action) {
    setState(() => _state = settingsReduce(_state, action));
  }

  void _logout() {
    ref.read(authControllerProvider.notifier).reset();
  }

  Future<void> _openStatus() {
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const StatusScreen()));
  }

  @override
  Widget build(BuildContext context) {
    // 会话存在 AuthController 的可变字段上，watch 认证状态是为了 reset() 后能重绘。
    final authState = ref.watch(authControllerProvider);
    final session = ref.read(authControllerProvider.notifier).session;
    final role = session == null ? Role.guest : Role.fromWire(session.role);
    final name = session?.memberName ?? '未登录';
    return Scaffold(
      appBar: AppBar(title: const Text('设置'), actions: [_badgeChip()]),
      // 设置为单屏短页，整棵树一次建完，省掉懒加载带来的滚动定位问题。
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _identityTile(name, role, session?.memberId ?? ''),
            ..._banners(),
            if (_state.lastAction != null) _hint(_state.lastAction!),
            _capabilitySection(role),
            if (canRestoreAnyFile(role) || canClearRecycleBin(role))
              _recycleSection(role),
            if (canReadAuditLog(role)) _auditSection(),
            const Divider(height: 24),
            _statusEntry(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: FilledButton.tonal(
                key: const Key('settingsLogout'),
                onPressed: session == null || authState.busy ? null : _logout,
                child: const Text('退出登录'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badgeChip() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Center(
        child: Text(
          _badgeText[_state.badge] ?? '',
          key: const Key('settingsBadge'),
        ),
      ),
    );
  }

  Widget _identityTile(String name, Role role, String memberId) {
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.person)),
      title: Text(name, key: const Key('settingsMember')),
      subtitle: Text(
        '${role.label}（${role.wire}）',
        key: const Key('settingsRole'),
      ),
      trailing: Text(memberId),
    );
  }

  List<Widget> _banners() {
    return <Widget>[
      if (_state.badge == ChatBadge.offline)
        _banner('服务端离线，内容已存本地', const Key('settingsOfflineBanner')),
      if (_state.badge == ChatBadge.gap)
        _banner('有缺口，请查看 degraded', const Key('settingsGapBanner')),
      if (_state.errorCode != null)
        _banner('错误码 ${_state.errorCode}', const Key('settingsErrorBanner')),
    ];
  }

  Widget _banner(String text, Key key) {
    return Container(
      key: key,
      width: double.infinity,
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text(text),
    );
  }

  Widget _hint(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Text(text, key: const Key('settingsLastAction')),
    );
  }

  Widget _capabilitySection(Role role) {
    final rows = visibleCapabilityRows(role);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('能力可见性'),
        for (final row in rows)
          SwitchListTile(
            key: ValueKey<String>('cap_${row.key}'),
            title: Text(row.label),
            value: true,
            // 开关只是把服务端已授予的能力可视化，本地不给改，避免造出假权限。
            onChanged: null,
          ),
      ],
    );
  }

  Widget _recycleSection(Role role) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('回收站（保留 30 天）'),
        if (_state.recycle.isEmpty)
          const ListTile(
            title: Text('回收站是空的', key: Key('settingsRecycleEmpty')),
          )
        else
          for (final item in _state.recycle)
            ListTile(
              title: Text(item.name),
              subtitle: Text(item.recycledAt),
              trailing: canRestoreAnyFile(role)
                  ? TextButton(
                      key: ValueKey<String>('restore_${item.id}'),
                      onPressed: () => _dispatch(SettingsRestored(item.id)),
                      child: const Text('恢复'),
                    )
                  : null,
            ),
        if (canClearRecycleBin(role) && _state.recycle.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton(
              key: const Key('settingsClearRecycle'),
              onPressed: () => _dispatch(const SettingsCleared()),
              child: const Text('清空回收站'),
            ),
          ),
      ],
    );
  }

  Widget _auditSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('审计日志（只读，保留 180 天）'),
        if (_state.audit.isEmpty)
          const ListTile(title: Text('暂无审计记录', key: Key('settingsAuditEmpty')))
        else
          for (final entry in _state.audit)
            ListTile(
              dense: true,
              title: Text('${entry.action} · ${entry.actorId}'),
              subtitle: Text(
                '${entry.createdAt} → ${entry.targetType}/${entry.targetId}',
              ),
            ),
      ],
    );
  }

  Widget _statusEntry() {
    return ListTile(
      key: const Key('settingsStatusEntry'),
      leading: const Icon(Icons.monitor_heart_outlined),
      title: const Text('服务端状态'),
      subtitle: const Text('连接 / 证书 / 契约版本'),
      trailing: const Icon(Icons.chevron_right),
      onTap: _openStatus,
    );
  }

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}
