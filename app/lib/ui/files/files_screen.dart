// 文件屏：列表 + 空态 + 错误态 + 五态角标 + 分片上传进度（对应 ui/src/screens/files/FilesScreen.tsx）。
// 界面只渲染元数据，不选文件也不传字节；真实传输留到 Rust 侧命令接入后。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/chat_state.dart' show ChatBadge;
import '../../state/files_state.dart';

const Map<ChatBadge, String> _badgeText = {
  ChatBadge.synced: '已同步',
  ChatBadge.pending: '同步中（断点续传）',
  ChatBadge.offline: '离线，稍后重试',
  ChatBadge.gap: '数据缺口，请下拉刷新',
  ChatBadge.error: '出错了',
};

const Map<UploadStatus, String> _uploadText = {
  UploadStatus.idle: '待上传',
  UploadStatus.uploading: '上传中',
  UploadStatus.interrupted: '已中断（可续传）',
  UploadStatus.done: '已完成',
  UploadStatus.failed: '失败',
};

class FilesScreen extends ConsumerStatefulWidget {
  const FilesScreen({super.key});

  @override
  ConsumerState<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends ConsumerState<FilesScreen> {
  @override
  void initState() {
    super.initState();
    // 首帧之后再拉：initState 里同步改 provider 会撞上构建中的监听。
    Future<void>.microtask(() {
      if (mounted) ref.read(filesControllerProvider.notifier).refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(filesControllerProvider);
    final canRetry =
        state.badge == ChatBadge.offline || state.badge == ChatBadge.gap;
    return Scaffold(
      appBar: AppBar(
        title: const Text('📂 文件 NAS'),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: Text(
                _badgeText[state.badge] ?? '',
                key: const Key('filesBadge'),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canRetry)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextButton(
                  key: const Key('filesRetry'),
                  onPressed: () =>
                      ref.read(filesControllerProvider.notifier).load(),
                  child: const Text('重试'),
                ),
              ),
            ),
          if (canUploadFiles(state.role)) _UploadPanel(state.uploads),
          if (state.badge == ChatBadge.error) _ErrorBanner(state.errorCode),
          Expanded(
            child: state.items.isEmpty
                ? const _EmptyView()
                : _FileList(items: state.items),
          ),
          if (canReadFiles(state.role) && state.recycle.isNotEmpty)
            _RecyclePanel(items: state.recycle),
        ],
      ),
    );
  }
}

class _UploadPanel extends StatelessWidget {
  const _UploadPanel(this.uploads);

  final List<UploadTask> uploads;

  UploadTask? get _active {
    for (final task in uploads) {
      if (task.status == UploadStatus.uploading ||
          task.status == UploadStatus.interrupted) {
        return task;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 进度条只由 reducer 的 uploaded/total 驱动，界面不自己插值。
          if (active != null) ...[
            Row(
              children: [
                Expanded(child: Text(active.name)),
                Text('${active.uploaded}/${active.total} B'),
              ],
            ),
            LinearProgressIndicator(
              key: const Key('filesProgress'),
              value: active.progress,
            ),
          ],
          for (final task in uploads)
            Row(
              children: [
                Expanded(child: Text(task.name)),
                Text(_uploadText[task.status] ?? ''),
              ],
            ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.code);

  final int? code;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('filesError'),
      color: Theme.of(context).colorScheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text('文件列表加载失败（${code ?? '未知'}）'),
    );
  }
}

class _EmptyView extends StatelessWidget {
  const _EmptyView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('还没有文件', key: Key('filesEmpty')),
    );
  }
}

class _FileList extends StatelessWidget {
  const _FileList({required this.items});

  final List<UiFile> items;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      key: const Key('filesList'),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return ListTile(
          leading: const Icon(Icons.insert_drive_file),
          title: Text(item.name),
          subtitle: Text('${_formatSize(item.size)} · ${item.mime}'),
        );
      },
    );
  }
}

class _RecyclePanel extends StatelessWidget {
  const _RecyclePanel({required this.items});

  final List<UiFile> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(maxHeight: 144),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('回收站（保留 30 天后自动清理）'),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, index) =>
                  ListTile(dense: true, title: Text(items[index].name)),
            ),
          ),
        ],
      ),
    );
  }
}

/// 旧屏直接展示字节数；这里换成人类可读单位，列宽更稳。
String _formatSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  return '${(mb / 1024).toStringAsFixed(1)} GB';
}
