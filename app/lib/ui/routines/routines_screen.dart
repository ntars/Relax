// 作息屏：家庭/个人切换 + 五态角标 + 列表/空态/错误行（手册 C4.3 / 7.4）。
// 界面不碰网络，只转发 intent 给 state 层，方便 widget test 换掉数据源。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/chat_state.dart';
import '../../state/routines_state.dart';

// 文案与 TS 的 BADGE_TEXT 一致：同一种失败，两个壳说同一句话。
const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '同步中',
  ChatBadge.offline: '离线，稍后重试',
  ChatBadge.gap: '数据缺口，请下拉刷新',
  ChatBadge.error: '出错了',
};

class RoutinesScreen extends ConsumerStatefulWidget {
  const RoutinesScreen({super.key, this.role = Role.member});

  final Role role;

  @override
  ConsumerState<RoutinesScreen> createState() => _RoutinesScreenState();
}

class _RoutinesScreenState extends ConsumerState<RoutinesScreen> {
  @override
  void initState() {
    super.initState();
    // Riverpod 3 不允许在 initState/build 期间改 provider，推到微任务里做首屏同步与拉取。
    Future.microtask(() {
      if (!mounted) {
        return;
      }
      final controller = ref.read(routinesControllerProvider.notifier);
      controller.setRole(widget.role);
      controller.load();
    });
  }

  @override
  void didUpdateWidget(RoutinesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      Future.microtask(() {
        if (mounted) {
          ref.read(routinesControllerProvider.notifier).setRole(widget.role);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(routinesControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('作息安排'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[state.badge] ?? '',
                key: const Key('routinesBadge'),
              ),
            ),
          ),
        ],
      ),
      body: _body(state),
    );
  }

  Widget _body(RoutinesState state) {
    if (!canReadRoutines(state.role)) {
      return const Center(
        child: Text('无作息读取权限', key: Key('routinesDenied')),
      );
    }
    final items = visibleItems(state);
    return Column(
      children: [
        _scopeBar(state),
        if (state.errorCode != null) _errorLine(state.errorCode!),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Text('还没有作息', key: Key('routinesEmpty')),
                )
              : _list(items),
        ),
      ],
    );
  }

  Widget _scopeBar(RoutinesState state) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          _scopeButton('家庭', 'routinesScopeFamily', RoutineScope.family, state),
          const SizedBox(width: 8),
          _scopeButton('个人', 'routinesScopePersonal', RoutineScope.personal,
              state),
        ],
      ),
    );
  }

  Widget _scopeButton(
    String label,
    String keyName,
    RoutineScope scope,
    RoutinesState state,
  ) {
    final selected = state.scope == scope;
    return TextButton(
      key: Key(keyName),
      onPressed: () {
        ref.read(routinesControllerProvider.notifier).setScope(scope);
      },
      style: TextButton.styleFrom(
        textStyle: TextStyle(
          fontWeight: selected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      child: Text(label),
    );
  }

  Widget _errorLine(int code) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text('加载失败（$code）', key: const Key('routinesError')),
      ),
    );
  }

  Widget _list(List<UiRoutine> items) {
    return ListView.builder(
      key: const Key('routinesList'),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          title: Text(
            item.title,
            style: TextStyle(color: item.active ? null : Colors.grey),
          ),
          subtitle: item.active ? null : const Text('已停用'),
          trailing:
              item.overridesFamily ? const Text('覆盖家庭') : null,
        );
      },
    );
  }
}
