// 日程屏（C4.4）：日程列表 + 农历输入 + 精确闹钟降级提示 + 五态角标。
// 与 ui/src/screens/schedules/SchedulesScreen.tsx 等价；界面只读 state、只调 controller。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/chat_state.dart' show ChatBadge;
import '../../state/schedules_state.dart';

const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '同步中',
  ChatBadge.offline: '离线，稍后重试',
  ChatBadge.gap: '数据缺口，请下拉刷新',
  ChatBadge.error: '出错了',
};

class SchedulesScreen extends ConsumerStatefulWidget {
  const SchedulesScreen({super.key});

  @override
  ConsumerState<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends ConsumerState<SchedulesScreen> {
  final _title = TextEditingController();
  final _startsAt = TextEditingController();
  final _year = TextEditingController();
  final _month = TextEditingController();
  final _day = TextEditingController();

  @override
  void initState() {
    super.initState();
    // 为什么放进 microtask：initState 里直接改 provider 会撞上「构建期修改」断言。
    Future<void>.microtask(() {
      if (!mounted) {
        return;
      }
      final controller = ref.read(schedulesControllerProvider.notifier);
      controller.setRole(ref.read(scheduleRoleProvider));
      controller.applyAlarmCapability(ref.read(exactAlarmAllowedProvider));
      controller.refresh();
    });
  }

  @override
  void dispose() {
    for (final controller in [_title, _startsAt, _year, _month, _day]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _retry() {
    ref.read(schedulesControllerProvider.notifier).refresh();
  }

  void _add() {
    final controller = ref.read(schedulesControllerProvider.notifier);
    final accepted = controller.addDraft(
      title: _title.text,
      startsAt: _startsAt.text,
      lunarYear: _year.text,
      lunarMonth: _month.text,
      lunarDay: _day.text,
    );
    // 被校验拦下时保留输入，用户改完再交，不用重填。
    if (!accepted) {
      return;
    }
    for (final field in [_title, _startsAt, _year, _month, _day]) {
      field.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(schedulesControllerProvider);
    ref.listen<ScheduleRole>(scheduleRoleProvider, (_, next) {
      ref.read(schedulesControllerProvider.notifier).setRole(next);
    });
    ref.listen<bool>(exactAlarmAllowedProvider, (_, next) {
      ref.read(schedulesControllerProvider.notifier).applyAlarmCapability(next);
    });
    return Scaffold(
      appBar: AppBar(
        title: const Text('📅 日程提醒'),
        actions: [
          Center(
            child: Text(
              _badgeText[state.badge] ?? '',
              key: const Key('schedulesBadge'),
            ),
          ),
          if (state.badge == ChatBadge.offline ||
              state.badge == ChatBadge.gap)
            TextButton(
              key: const Key('schedulesRetry'),
              onPressed: _retry,
              child: const Text('重试'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (state.alarm.degraded != null) _degraded(state.alarm.degraded!),
          if (canCreateSchedule(state.role)) _form(),
          ..._body(state),
        ],
      ),
    );
  }

  Widget _degraded(String note) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        note,
        key: const Key('schedulesDegraded'),
        style: const TextStyle(color: Colors.orange),
      ),
    );
  }

  Widget _field(Key key, TextEditingController controller, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        key: key,
        controller: controller,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  Widget _form() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('新增日程', style: TextStyle(fontSize: 18)),
        const SizedBox(height: 8),
        _field(const Key('schedulesTitle'), _title, '日程标题'),
        _field(const Key('schedulesStartsAt'), _startsAt, '开始时间'),
        const Text('农历（可选，生日/纪念日）'),
        Row(
          children: [
            Expanded(child: _field(const Key('schedulesLunarYear'), _year, '年 1900-2100')),
            Expanded(child: _field(const Key('schedulesLunarMonth'), _month, '月 1-12')),
            Expanded(child: _field(const Key('schedulesLunarDay'), _day, '日 1-30')),
          ],
        ),
        if (ref.watch(schedulesControllerProvider).lunarError)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              '农历日期超出 1900–2100 或月日非法',
              key: Key('schedulesLunarError'),
              style: TextStyle(color: Colors.red),
            ),
          ),
        FilledButton(
          key: const Key('schedulesAdd'),
          onPressed: _add,
          child: const Text('添加日程'),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  List<Widget> _body(SchedulesState state) {
    final widgets = <Widget>[
      if (state.badge == ChatBadge.error) _errorLine(state.errorCode),
    ];
    if (!canReadSchedules(state.role)) {
      // 为什么单独给文案：GUEST 看不到列表时整块消失，会被当成屏坏了。
      widgets.add(const Text('当前角色看不到日程列表'));
      return widgets;
    }
    if (state.items.isEmpty) {
      widgets.add(const Text('还没有日程', key: Key('schedulesEmpty')));
      return widgets;
    }
    widgets.add(
      Column(
        key: const Key('schedulesList'),
        children: [for (final item in state.items) _tile(item)],
      ),
    );
    return widgets;
  }

  Widget _errorLine(int? code) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        code == null ? '出错了' : '出错了（错误码 $code），可以重试',
        key: const Key('schedulesError'),
        style: const TextStyle(color: Colors.red),
      ),
    );
  }

  Widget _tile(ScheduleItem item) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(item.title),
      subtitle: Text(item.startsAt),
      trailing: item.lunar ? const Text('农历') : null,
    );
  }
}
