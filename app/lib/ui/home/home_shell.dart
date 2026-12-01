// 九屏外壳：抽屉导航 + IndexedStack。
// 用 IndexedStack 而不是每次重建，是为了切屏时保留各屏已加载的列表与滚动位置；
// 单屏数据仍由各自的 controller 持有，外壳不替它们做缓存。
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/auth_controller.dart';
import '../../state/auth_state.dart';
import '../../state/photos_state.dart' show PhotoRole;
import '../../state/routines_state.dart' show Role;
import '../../state/schedules_state.dart' show ScheduleRole, scheduleRoleProvider;
import '../announcements/announcements_screen.dart';
import '../auth/auth_screen.dart';
import '../chat/chat_screen.dart';
import '../files/files_screen.dart';
import '../news/news_screen.dart';
import '../photos/photos_screen.dart';
import '../routines/routines_screen.dart';
import '../schedules/schedules_screen.dart';
import '../settings/settings_screen.dart';
import '../settings/status_screen.dart';

/// 登录闸门：未登录留在认证屏，成功后整体换成九屏外壳。
/// 放在这里而不是 main.dart，是因为它只依赖认证状态，和外壳同生命周期。
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // watch 状态而非 session 字段：reset() 会推进 stage，界面据此回到登录。
    final stage = ref.watch(authControllerProvider).stage;
    final session = ref.read(authControllerProvider.notifier).session;
    if (stage == AuthStage.done && session != null) {
      return const HomeShell();
    }
    return const AuthScreen();
  }
}

class _NavEntry {
  const _NavEntry(this.label, this.icon);

  final String label;
  final IconData icon;
}

const List<_NavEntry> _entries = <_NavEntry>[
  _NavEntry('聊天', Icons.forum_outlined),
  _NavEntry('公告', Icons.campaign_outlined),
  _NavEntry('新闻', Icons.newspaper_outlined),
  _NavEntry('相册', Icons.photo_library_outlined),
  _NavEntry('文件', Icons.folder_outlined),
  _NavEntry('日程', Icons.event_outlined),
  _NavEntry('习惯', Icons.repeat_outlined),
  _NavEntry('设置', Icons.settings_outlined),
  _NavEntry('状态', Icons.monitor_heart_outlined),
];

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final wireRole = _wireRole();
    return Scaffold(
      key: const Key('homeShell'),
      appBar: AppBar(
        title: Text(_entries[_index].label, key: const Key('homeTitle')),
        leading: Builder(
          builder: (inner) => IconButton(
            key: const Key('homeMenu'),
            icon: const Icon(Icons.menu),
            tooltip: '九屏导航',
            onPressed: () => Scaffold.of(inner).openDrawer(),
          ),
        ),
      ),
      drawer: Drawer(
        child: ListView(
          padding: EdgeInsets.zero,
          children: <Widget>[
            DrawerHeader(
              child: Center(
                child: Text(
                  _entries[_index].label,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            for (var i = 0; i < _entries.length; i++)
              ListTile(
                key: Key('homeNav_$i'),
                leading: Icon(_entries[i].icon),
                title: Text(_entries[i].label),
                selected: i == _index,
                onTap: () {
                  setState(() => _index = i);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          for (var i = 0; i < _entries.length; i++) _screen(i, wireRole),
        ],
      ),
    );
  }

  /// 角色只认契约里的五个大写值；未知值降级 GUEST，与服务端拒绝越权的方向一致。
  String _wireRole() {
    final role = ref.read(authControllerProvider.notifier).session?.role;
    const known = <String>{'OWNER', 'ADMIN', 'MEMBER', 'CHILD', 'GUEST'};
    final upper = (role ?? 'GUEST').toUpperCase();
    return known.contains(upper) ? upper : 'GUEST';
  }

  Widget _screen(int index, String wire) {
    switch (index) {
      case 0:
        return const ChatScreen();
      case 1:
        return const AnnouncementsScreen();
      case 2:
        return NewsScreen(role: wire);
      case 3:
        return PhotosScreen(role: _photoRole(wire));
      case 4:
        return const FilesScreen();
      case 5:
        // 日程屏从 provider 读角色（等价于 React 的 useEffect dispatch setRole），
        // 外壳只覆盖这一个 provider，不影响其它屏各自的注入方式。
        return ProviderScope(
          overrides: [
            scheduleRoleProvider.overrideWithValue(_scheduleRole(wire)),
          ],
          child: const SchedulesScreen(),
        );
      case 6:
        return RoutinesScreen(role: _routinesRole(wire));
      case 7:
        return const SettingsScreen();
      default:
        return const StatusScreen();
    }
  }

  PhotoRole _photoRole(String wire) => PhotoRole.values.firstWhere(
        (role) => role.name.toUpperCase() == wire,
        orElse: () => PhotoRole.guest,
      );

  Role _routinesRole(String wire) => Role.values.firstWhere(
        (role) => role.name.toUpperCase() == wire,
        orElse: () => Role.guest,
      );

  ScheduleRole _scheduleRole(String wire) => ScheduleRole.values.firstWhere(
        (role) => role.name.toUpperCase() == wire,
        orElse: () => ScheduleRole.guest,
      );
}
