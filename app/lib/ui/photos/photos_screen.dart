// 相册屏：时间线网格 + 多选 + 五态角标（手册 C4.6）。
// 只渲染元数据，不加载图片字节：浏览器/移动端的图片选择与缓存后续单独接入。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/api_failure.dart';
import '../../data/list_gateway.dart';
import '../../state/auth_controller.dart';
import '../../state/chat_state.dart';
import '../../state/list_gateway_provider.dart';
import '../../state/photos_state.dart';

const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '同步中',
  ChatBadge.offline: '离线，稍后重试',
  ChatBadge.gap: '数据缺口，请下拉刷新',
  ChatBadge.error: '出错了',
};

class PhotosScreen extends ConsumerStatefulWidget {
  const PhotosScreen({super.key, this.role = PhotoRole.guest});

  final PhotoRole role;

  @override
  ConsumerState<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends ConsumerState<PhotosScreen> {
  PhotosViewState _state = initialPhotosState();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _state = photosReduce(_state, PhotosSetRole(widget.role));
    // 控制器文件不在本轮可改范围；屏幕暂持状态，reducer 仍是纯函数，测试直接打它。
    _load();
  }

  @override
  void didUpdateWidget(covariant PhotosScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.role != widget.role) {
      setState(() {
        _state = photosReduce(_state, PhotosSetRole(widget.role));
      });
    }
  }

  String _token() {
    return ref.read(authControllerProvider.notifier).session?.sessionToken ??
        '';
  }

  Future<void> _load() async {
    try {
      final rows = await ref.read(listGatewayProvider).list(
            'photos',
            token: _token(),
            arrayKey: 'photos',
          );
      if (!mounted) {
        return;
      }
      setState(() {
        _state = photosReduce(
          _state,
          PhotosHydrate([for (final row in rows) UiPhoto.fromMap(row)]),
        );
        _loaded = true;
      });
    } on ApiFailure catch (failure) {
      if (!mounted) {
        return;
      }
      setState(() {
        _state = photosReduce(_state, PhotosError(failure.code));
        _loaded = true;
      });
    } catch (_) {
      // 非契约错误（解析失败/传输中断）没有 code，走 TS 的兜底离线分支。
      if (!mounted) {
        return;
      }
      setState(() {
        _state = photosReduce(_state, const PhotosOffline());
        _loaded = true;
      });
    }
  }

  void _toggle(String id) {
    setState(() {
      _state = photosReduce(_state, PhotosToggleSelect(id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final retryable =
        state.badge == ChatBadge.offline || state.badge == ChatBadge.gap;
    return Scaffold(
      appBar: AppBar(
        title: const Text('📸 家庭相册'),
        actions: [
          Center(
            child: Text(
              _badgeText[state.badge] ?? '',
              key: const Key('photosBadge'),
            ),
          ),
          if (retryable)
            TextButton(
              key: const Key('photosRetry'),
              onPressed: _load,
              child: const Text('重试'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _body(state),
    );
  }

  Widget _body(PhotosViewState state) {
    if (!canReadPhotos(state.role)) {
      return const Center(
        child: Text('当前角色无权查看相册', key: Key('photosDenied')),
      );
    }
    if (!_loaded) {
      return const Center(child: CircularProgressIndicator());
    }
    final photos = visiblePhotos(state);
    // 列表为空且角标不是已同步 → 展示错误态；已有数据时保留网格，角标单独提示陈旧。
    if (photos.isEmpty && state.badge != ChatBadge.synced) {
      return Center(child: _errorPanel(state));
    }
    if (photos.isEmpty) {
      return const Center(child: Text('还没有照片', key: Key('photosEmpty')));
    }
    return _grid(state, timeline(photos));
  }

  Widget _errorPanel(PhotosViewState state) {
    return Column(
      key: const Key('photosError'),
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('相册加载失败'),
        if (state.errorCode != null)
          Text('错误码 ${state.errorCode}', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('photosErrorRetry'),
          onPressed: _load,
          child: const Text('重试'),
        ),
      ],
    );
  }

  Widget _grid(PhotosViewState state, List<TimelineSection> sections) {
    return ListView(
      key: const Key('photosGrid'),
      padding: const EdgeInsets.all(12),
      children: [
        if (state.selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '已选 ${state.selected.length} 张',
              key: const Key('photosSelectionCount'),
            ),
          ),
        for (final section in sections) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              section.date,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final photo in section.items)
                _PhotoTile(
                  photo: photo,
                  selected: state.selected.contains(photo.id),
                  onTap: () => _toggle(photo.id),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.selected,
    required this.onTap,
  });

  final UiPhoto photo;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 150,
      child: InkWell(
        key: Key('photoTile-${photo.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 150,
              height: 110,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? scheme.primaryContainer
                    : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: selected
                    ? Border.all(color: scheme.primary, width: 2)
                    : null,
              ),
              child: Icon(
                selected ? Icons.check_circle : Icons.photo_outlined,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(photo.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              _metaLine(photo),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// 时间只取 HH:mm；captureTime 缺时间部分时退回原串，尺寸未知就不写。
String _metaLine(UiPhoto photo) {
  final time = photo.captureTime.length >= 16
      ? photo.captureTime.substring(11, 16)
      : photo.captureTime;
  if (photo.sizeBytes <= 0) {
    return time;
  }
  final kb = photo.sizeBytes / 1024;
  final size = kb >= 1024
      ? '${(kb / 1024).toStringAsFixed(1)} MB'
      : '${kb.toStringAsFixed(0)} KB';
  return time.isEmpty ? size : '$time · $size';
}
