// 文件屏状态机：与 ui/src/screens/files/reducer.ts 逐分支等价（手册 C4.5 / 3.7 / 7.4）。
// 能力来自契约里的角色表；错误只按 code 的 name 分支，不比较三位数字字面量。
// 上传只记元数据进度（分片数由 Rust 侧保证），界面层不碰字节。
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api_failure.dart';
import '../data/list_gateway.dart';
import 'auth_controller.dart';
import 'list_gateway_provider.dart';
import 'chat_state.dart' show ChatBadge, badgeForFailure;

/// 与 ui/src/gen/error-codes.ts 同值；Dart 侧还没有生成物，先手抄这三个。
class FilesErrorCode {
  const FilesErrorCode._();

  static const int serverUnreachable = 3001;
  static const int tlsUntrusted = 3002;
  static const int contractMismatch = 3003;
  static const int cursorExpired = 3004;
  static const int uploadInterrupted = 3005;
}

/// 角色用枚举承载，避免界面里散落字符串比较；[wire] 是契约里的原样取值。
enum FilesRole {
  owner('OWNER'),
  admin('ADMIN'),
  member('MEMBER'),
  child('CHILD'),
  guest('GUEST');

  const FilesRole(this.wire);

  final String wire;

  static FilesRole fromWire(String wire) {
    for (final role in values) {
      if (role.wire == wire) return role;
    }
    return FilesRole.guest;
  }
}

// 契约 CAPABILITIES 里与文件屏相关的五项。
const Map<String, Set<FilesRole>> _capabilities = {
  'read_files': {
    FilesRole.owner,
    FilesRole.admin,
    FilesRole.member,
    FilesRole.child,
    FilesRole.guest,
  },
  'upload_files': {FilesRole.owner, FilesRole.admin, FilesRole.member},
  'clear_recycle_bin': {FilesRole.owner},
  'restore_any_file': {FilesRole.owner, FilesRole.admin},
};

bool _can(String capability, FilesRole role) =>
    _capabilities[capability]?.contains(role) ?? false;

bool canReadFiles(FilesRole role) => _can('read_files', role);

bool canUploadFiles(FilesRole role) => _can('upload_files', role);

bool canClearRecycle(FilesRole role) => _can('clear_recycle_bin', role);

bool canRestoreAny(FilesRole role) => _can('restore_any_file', role);

/// 文件元数据；界面只读这四个字段，不持有本地路径。
class UiFile {
  const UiFile({
    required this.id,
    required this.name,
    required this.size,
    required this.mime,
  });

  final String id;
  final String name;
  final int size;
  final String mime;
}

enum UploadStatus { idle, uploading, interrupted, done, failed }

/// 上传任务：interrupted 表示缺片可续传，uploaded/total 驱动进度条。
class UploadTask {
  const UploadTask({
    required this.id,
    required this.name,
    required this.uploaded,
    required this.total,
    required this.status,
  });

  final String id;
  final String name;
  final int uploaded;
  final int total;
  final UploadStatus status;

  /// total 为 0 时按 0 处理，避免进度条出现 NaN。
  double get progress {
    if (total <= 0) return 0;
    final ratio = uploaded / total;
    return ratio < 0 ? 0 : (ratio > 1 ? 1 : ratio);
  }

  UploadTask copyWith({int? uploaded, UploadStatus? status}) => UploadTask(
        id: id,
        name: name,
        uploaded: uploaded ?? this.uploaded,
        total: total,
        status: status ?? this.status,
      );
}

class FilesViewState {
  const FilesViewState({
    this.items = const [],
    this.recycle = const [],
    this.uploads = const [],
    this.role = FilesRole.guest,
    this.badge = ChatBadge.synced,
    this.errorCode,
  });

  final List<UiFile> items;
  final List<UiFile> recycle;
  final List<UploadTask> uploads;
  final FilesRole role;
  final ChatBadge badge;
  final int? errorCode;

  FilesViewState copyWith({
    List<UiFile>? items,
    List<UiFile>? recycle,
    List<UploadTask>? uploads,
    FilesRole? role,
    ChatBadge? badge,
    bool clearError = false,
  }) {
    return FilesViewState(
      items: items ?? this.items,
      recycle: recycle ?? this.recycle,
      uploads: uploads ?? this.uploads,
      role: role ?? this.role,
      badge: badge ?? this.badge,
      errorCode: clearError ? null : errorCode,
    );
  }

  FilesViewState withError(int code) {
    return FilesViewState(
      items: items,
      recycle: recycle,
      uploads: uploads,
      role: role,
      badge: badge,
      errorCode: code,
    );
  }
}

sealed class FilesAction {
  const FilesAction();
}

class FilesHydrate extends FilesAction {
  const FilesHydrate(this.items);
  final List<UiFile> items;
}

class FilesSetRole extends FilesAction {
  const FilesSetRole(this.role);
  final FilesRole role;
}

class FilesRecycleLoaded extends FilesAction {
  const FilesRecycleLoaded(this.items);
  final List<UiFile> items;
}

class FilesUploadStart extends FilesAction {
  const FilesUploadStart(this.task);
  final UploadTask task;
}

class FilesUploadProgress extends FilesAction {
  const FilesUploadProgress(this.id, this.uploaded);
  final String id;
  final int uploaded;
}

class FilesUploadInterrupted extends FilesAction {
  const FilesUploadInterrupted(this.id);
  final String id;
}

class FilesUploadDone extends FilesAction {
  const FilesUploadDone(this.id);
  final String id;
}

class FilesUploadFailed extends FilesAction {
  const FilesUploadFailed(this.id, this.code);
  final String id;
  final int code;
}

class FilesRemoveUpload extends FilesAction {
  const FilesRemoveUpload(this.id);
  final String id;
}

class FilesOffline extends FilesAction {
  const FilesOffline();
}

class FilesGap extends FilesAction {
  const FilesGap();
}

class FilesMarkError extends FilesAction {
  const FilesMarkError(this.code);
  final int code;
}

class FilesSynced extends FilesAction {
  const FilesSynced();
}

/// 3005 可续传，属「同步中」；其余沿用聊天屏同一套分类，避免两处角标漂移。
ChatBadge filesBadgeForFailure(int code) {
  if (code == FilesErrorCode.uploadInterrupted) return ChatBadge.pending;
  return badgeForFailure(code);
}

List<UploadTask> _patchUpload(
  List<UploadTask> uploads,
  String id,
  UploadTask Function(UploadTask task) patch,
) {
  return [
    for (final task in uploads) task.id == id ? patch(task) : task,
  ];
}

FilesViewState filesReduce(FilesViewState state, FilesAction action) {
  return switch (action) {
    FilesHydrate(items: final items) => state.copyWith(
        items: List.unmodifiable(items),
        badge: ChatBadge.synced,
        clearError: true,
      ),
    FilesSetRole(role: final role) => state.copyWith(role: role),
    FilesRecycleLoaded(items: final items) =>
      state.copyWith(recycle: List.unmodifiable(items)),
    FilesUploadStart(task: final task) => _startUpload(state, task),
    FilesUploadProgress(id: final id, uploaded: final uploaded) =>
      _patchUploadState(state, id, (task) => task.copyWith(uploaded: uploaded)),
    FilesUploadInterrupted(id: final id) => _interruptUpload(state, id),
    FilesUploadDone(id: final id) => _doneUpload(state, id),
    FilesUploadFailed(id: final id, code: final code) =>
      _failUpload(state, id, code),
    FilesRemoveUpload(id: final id) => state.copyWith(
        uploads: [
          for (final task in state.uploads)
            if (task.id != id) task,
        ],
      ),
    FilesOffline() => state.copyWith(badge: ChatBadge.offline),
    FilesGap() => state.copyWith(badge: ChatBadge.gap),
    FilesMarkError(code: final code) =>
      state.copyWith(badge: filesBadgeForFailure(code)).withError(code),
    FilesSynced() => state.copyWith(badge: ChatBadge.synced, clearError: true),
  };
}

FilesViewState _patchUploadState(
  FilesViewState state,
  String id,
  UploadTask Function(UploadTask task) patch,
) {
  return state.copyWith(uploads: _patchUpload(state.uploads, id, patch));
}

FilesViewState _startUpload(FilesViewState state, UploadTask task) {
  // 同 id 旧任务先剔除：重复上传同一文件时只保留最新一次。
  return state.copyWith(
    uploads: [
      ...state.uploads.where((t) => t.id != task.id),
      task,
    ],
    badge: ChatBadge.pending,
  );
}

FilesViewState _interruptUpload(FilesViewState state, String id) {
  return _patchUploadState(
    state,
    id,
    (task) => task.copyWith(status: UploadStatus.interrupted),
  )
      .copyWith(badge: ChatBadge.pending)
      .withError(FilesErrorCode.uploadInterrupted);
}

FilesViewState _doneUpload(FilesViewState state, String id) {
  return _patchUploadState(
    state,
    id,
    (task) => task.copyWith(status: UploadStatus.done, uploaded: task.total),
  ).copyWith(badge: ChatBadge.synced);
}

FilesViewState _failUpload(FilesViewState state, String id, int code) {
  return _patchUploadState(
    state,
    id,
    (task) => task.copyWith(status: UploadStatus.failed),
  )
      .copyWith(badge: filesBadgeForFailure(code))
      .withError(code);
}

UiFile _fileFromJson(Map<String, dynamic> raw) {
  return UiFile(
    id: raw['id']?.toString() ?? '',
    name: raw['name']?.toString() ?? '',
    size: (raw['size'] as num?)?.toInt() ?? 0,
    mime: raw['mime']?.toString() ?? 'application/octet-stream',
  );
}

final filesControllerProvider =
    NotifierProvider<FilesController, FilesViewState>(FilesController.new);

/// 把纯函数接到数据层：读角色、拉列表、把失败码翻译成角标动作。
class FilesController extends Notifier<FilesViewState> {
  @override
  FilesViewState build() {
    return FilesViewState(role: _sessionRole());
  }

  FilesRole _sessionRole() {
    final session = ref.read(authControllerProvider.notifier).session;
    return FilesRole.fromWire(session?.role ?? 'GUEST');
  }

  String _token() {
    return ref.read(authControllerProvider.notifier).session?.sessionToken ?? '';
  }

  /// 供界面转发动作，也便于测试直接摆出上传进度。
  void dispatch(FilesAction action) {
    state = filesReduce(state, action);
  }

  /// 会话可能晚于控制器建立，进入屏时重新对齐一次角色。
  void syncRole() {
    dispatch(FilesSetRole(_sessionRole()));
  }

  /// resource 与 arrayKey 都是 'files'：服务端按同名键返回数组。
  Future<void> load() async {
    try {
      final rows = await ref.read(listGatewayProvider).list(
            'files',
            token: _token(),
            arrayKey: 'files',
          );
      dispatch(FilesHydrate([for (final row in rows) _fileFromJson(row)]));
    } on ApiFailure catch (failure) {
      // 形状错误被解析成 -1（非契约码），按网络中断处理，与 TS 的 errorCodeOf 为 null 等价。
      if (failure.code < 0) {
        dispatch(const FilesOffline());
      } else {
        dispatch(FilesMarkError(failure.code));
      }
    }
  }

  Future<void> refresh() async {
    syncRole();
    await load();
  }
}
