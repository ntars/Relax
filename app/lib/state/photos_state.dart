// 相册状态机：与 ui/src/screens/photos/reducer.ts 逐分支等价（手册 C4.6 / 5.9）。
// 角标直接复用聊天屏的 ChatBadge，避免同一个五态概念在界面里出现两套枚举。
import 'chat_state.dart';

/// 角色能力表在 Dart 侧还没有生成物，先按 contracts/capabilities.json 手抄。
enum PhotoRole { owner, admin, member, child, guest }

const Set<PhotoRole> _readPhotos = {
  PhotoRole.owner,
  PhotoRole.admin,
  PhotoRole.member,
  PhotoRole.child,
  PhotoRole.guest,
};

/// 相册维护沿用 upload_files：手册没单列相册能力。
const Set<PhotoRole> _uploadFiles = {
  PhotoRole.owner,
  PhotoRole.admin,
  PhotoRole.member,
};

class UiPhoto {
  const UiPhoto({
    required this.id,
    required this.name,
    required this.captureTime,
    required this.mime,
    required this.fileId,
    this.sizeBytes = 0,
  });

  /// 服务端照片列表是 snake_case，旧 Tauri 命令给的是 camelCase；
  /// 两种都收，屏幕只认这个入口，避免调用方各自猜字段名。
  factory UiPhoto.fromMap(Map<String, dynamic> map) {
    final id = _text(map['id']);
    final size = map['size'];
    return UiPhoto(
      id: id,
      name: _text(map['name']),
      captureTime: _text(
        map['captureTime'] ?? map['capture_time'] ?? map['created_at'],
      ),
      mime: _text(map['mime']),
      fileId: _text(map['fileId'] ?? map['file_id'] ?? id),
      sizeBytes: size is num ? size.toInt() : 0,
    );
  }

  final String id;
  final String name;
  final String captureTime;
  final String mime;
  final String fileId;

  /// 列表契约暂未含尺寸；服务端原样带 size 时才展示，缺省 0 表示未知。
  final int sizeBytes;
}

String _text(Object? value) => value == null ? '' : '$value';

class UiAlbum {
  const UiAlbum({required this.id, required this.name, required this.count});

  factory UiAlbum.fromMap(Map<String, dynamic> map) {
    final count = map['count'];
    return UiAlbum(
      id: _text(map['id']),
      name: _text(map['name']),
      count: count is num ? count.toInt() : 0,
    );
  }

  final String id;
  final String name;
  final int count;
}

/// 时间线段：date 取 captureTime 的前 10 位（YYYY-MM-DD）。
class TimelineSection {
  const TimelineSection({required this.date, required this.items});

  final String date;
  final List<UiPhoto> items;
}

class PhotosViewState {
  const PhotosViewState({
    this.items = const [],
    this.albums = const [],
    this.selected = const [],
    this.role = PhotoRole.guest,
    this.activeAlbumId,
    this.badge = ChatBadge.synced,
    this.errorCode,
  });

  final List<UiPhoto> items;
  final List<UiAlbum> albums;
  final List<String> selected;
  final PhotoRole role;
  final String? activeAlbumId;
  final ChatBadge badge;
  final int? errorCode;

  PhotosViewState copyWith({
    List<UiPhoto>? items,
    List<UiAlbum>? albums,
    List<String>? selected,
    PhotoRole? role,
    String? activeAlbumId,
    bool clearAlbum = false,
    ChatBadge? badge,
    int? errorCode,
    bool clearError = false,
  }) {
    return PhotosViewState(
      items: items ?? this.items,
      albums: albums ?? this.albums,
      selected: selected ?? this.selected,
      role: role ?? this.role,
      activeAlbumId: clearAlbum ? null : (activeAlbumId ?? this.activeAlbumId),
      badge: badge ?? this.badge,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
    );
  }
}

sealed class PhotosAction {
  const PhotosAction();
}

class PhotosHydrate extends PhotosAction {
  const PhotosHydrate(this.items);
  final List<UiPhoto> items;
}

class PhotosAlbumsLoaded extends PhotosAction {
  const PhotosAlbumsLoaded(this.albums);
  final List<UiAlbum> albums;
}

class PhotosSetRole extends PhotosAction {
  const PhotosSetRole(this.role);
  final PhotoRole role;
}

class PhotosSelectAlbum extends PhotosAction {
  const PhotosSelectAlbum(this.albumId);
  final String? albumId;
}

class PhotosToggleSelect extends PhotosAction {
  const PhotosToggleSelect(this.id);
  final String id;
}

class PhotosClearSelection extends PhotosAction {
  const PhotosClearSelection();
}

class PhotosAddedToAlbum extends PhotosAction {
  const PhotosAddedToAlbum();
}

class PhotosOffline extends PhotosAction {
  const PhotosOffline();
}

class PhotosGap extends PhotosAction {
  const PhotosGap();
}

class PhotosError extends PhotosAction {
  const PhotosError(this.code);
  final int code;
}

class PhotosSynced extends PhotosAction {
  const PhotosSynced();
}

PhotosViewState initialPhotosState() => const PhotosViewState();

bool canReadPhotos(PhotoRole role) => _readPhotos.contains(role);

bool canManageAlbums(PhotoRole role) => _uploadFiles.contains(role);

/// 按日期分组；组内时间降序，组间日期降序（字符串序与 TS 的 localeCompare 同解）。
List<TimelineSection> timeline(List<UiPhoto> items) {
  final groups = <String, List<UiPhoto>>{};
  for (final photo in items) {
    final date = photo.captureTime.length >= 10
        ? photo.captureTime.substring(0, 10)
        : photo.captureTime;
    (groups[date] ??= <UiPhoto>[]).add(photo);
  }
  final dates = groups.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final date in dates)
      TimelineSection(
        date: date,
        items: List.unmodifiable(
          groups[date]!..sort((a, b) => b.captureTime.compareTo(a.captureTime)),
        ),
      ),
  ];
}

/// 相册成员关系由服务端按 albumId 返回；真正的 album 端点落地前与 TS 保持一致：
/// 用 id 包含相册 id 做临时过滤，加入相册后靠重新 hydrate 刷新。
List<UiPhoto> visiblePhotos(PhotosViewState state) {
  final albumId = state.activeAlbumId;
  if (albumId == null) {
    return state.items;
  }
  return [
    for (final photo in state.items)
      if (photo.id.contains(albumId)) photo,
  ];
}

PhotosViewState photosReduce(PhotosViewState state, PhotosAction action) {
  switch (action) {
    case PhotosHydrate(items: final items):
      return state.copyWith(
        items: List.unmodifiable(items),
        badge: ChatBadge.synced,
        clearError: true,
      );
    case PhotosAlbumsLoaded(albums: final albums):
      return state.copyWith(albums: List.unmodifiable(albums));
    case PhotosSetRole(role: final role):
      return state.copyWith(role: role);
    case PhotosSelectAlbum(albumId: final albumId):
      return albumId == null
          ? state.copyWith(clearAlbum: true)
          : state.copyWith(activeAlbumId: albumId);
    case PhotosToggleSelect(id: final id):
      return state.copyWith(
        selected: state.selected.contains(id)
            ? [
                for (final x in state.selected)
                  if (x != id) x,
              ]
            : [...state.selected, id],
      );
    case PhotosClearSelection():
      return state.copyWith(selected: const []);
    case PhotosAddedToAlbum():
      return state.copyWith(selected: const [], badge: ChatBadge.synced);
    case PhotosOffline():
      return state.copyWith(badge: ChatBadge.offline);
    case PhotosGap():
      return state.copyWith(badge: ChatBadge.gap);
    case PhotosError(code: final code):
      // 分支只认 code 的 name（badgeForFailure），不在这里写数字字面量比较。
      return state.copyWith(badge: badgeForFailure(code), errorCode: code);
    case PhotosSynced():
      return state.copyWith(badge: ChatBadge.synced, clearError: true);
  }
}
