// 相册状态机单测：对应 ui/src/screens/photos/reducer.test.ts 的全部分支。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart';
import 'package:relax_app/state/photos_state.dart';

const _p1 = UiPhoto(
  id: 'p1',
  name: 'a.jpg',
  captureTime: '2026-01-02T10:00:00Z',
  mime: 'image/jpeg',
  fileId: 'f1',
);
const _p2 = UiPhoto(
  id: 'p2',
  name: 'b.jpg',
  captureTime: '2026-01-02T08:00:00Z',
  mime: 'image/jpeg',
  fileId: 'f2',
);
const _p3 = UiPhoto(
  id: 'p3',
  name: 'c.jpg',
  captureTime: '2025-12-31T20:00:00Z',
  mime: 'image/jpeg',
  fileId: 'f3',
);
const _album = UiAlbum(id: 'alb1', name: '旅行', count: 2);

void main() {
  group('能力控制', () {
    test('read_photos 全角色含 GUEST', () {
      for (final role in PhotoRole.values) {
        expect(canReadPhotos(role), isTrue, reason: 'role=$role');
      }
    });

    test('加入相册沿用 upload_files，不含 CHILD/GUEST', () {
      expect(canManageAlbums(PhotoRole.owner), isTrue);
      expect(canManageAlbums(PhotoRole.admin), isTrue);
      expect(canManageAlbums(PhotoRole.member), isTrue);
      expect(canManageAlbums(PhotoRole.child), isFalse);
      expect(canManageAlbums(PhotoRole.guest), isFalse);
    });
  });

  group('timeline', () {
    test('按日期分组，组内时间降序，组间日期降序', () {
      final sections = timeline([_p1, _p2, _p3]);
      expect(sections.map((s) => s.date), ['2026-01-02', '2025-12-31']);
      expect(sections[0].items.map((x) => x.id), ['p1', 'p2']);
      expect(sections[1].items.map((x) => x.id), ['p3']);
    });

    test('空列表返回空时间线', () {
      expect(timeline(const []), isEmpty);
    });
  });

  group('多选与相册', () {
    test('hydrate 与 albumsLoaded', () {
      var s = photosReduce(
        initialPhotosState(),
        const PhotosHydrate([_p1, _p2, _p3]),
      );
      expect(s.items, hasLength(3));
      s = photosReduce(s, const PhotosAlbumsLoaded([_album]));
      expect(s.albums.single.name, '旅行');
      expect(s.albums.single.count, 2);
    });

    test('toggleSelect 多选切换，clearSelection 清空', () {
      var s = photosReduce(
        initialPhotosState(),
        const PhotosToggleSelect('p1'),
      );
      s = photosReduce(s, const PhotosToggleSelect('p2'));
      expect(s.selected, ['p1', 'p2']);
      s = photosReduce(s, const PhotosToggleSelect('p1'));
      expect(s.selected, ['p2']);
      s = photosReduce(s, const PhotosClearSelection());
      expect(s.selected, isEmpty);
    });

    test('addedToAlbum 清空选中并回 synced', () {
      var s = photosReduce(
        initialPhotosState(),
        const PhotosToggleSelect('p1'),
      );
      s = photosReduce(s, const PhotosError(ChatErrorCode.serverUnreachable));
      s = photosReduce(s, const PhotosAddedToAlbum());
      expect(s.selected, isEmpty);
      expect(s.badge, ChatBadge.synced);
    });

    test('selectAlbum 过滤，null 恢复全部', () {
      var s = photosReduce(initialPhotosState(), const PhotosHydrate([_p1]));
      s = photosReduce(s, const PhotosSelectAlbum('alb1'));
      expect(s.activeAlbumId, 'alb1');
      expect(visiblePhotos(s), isEmpty);
      s = photosReduce(s, const PhotosSelectAlbum(null));
      expect(s.activeAlbumId, isNull);
      expect(visiblePhotos(s), hasLength(1));
    });

    test('visiblePhotos 命中 id 含相册 id 的项', () {
      const p4 = UiPhoto(
        id: 'alb1-p4',
        name: 'd.jpg',
        captureTime: '2026-01-03T09:00:00Z',
        mime: 'image/jpeg',
        fileId: 'f4',
      );
      final s = photosReduce(
        photosReduce(initialPhotosState(), const PhotosHydrate([_p1, p4])),
        const PhotosSelectAlbum('alb1'),
      );
      expect(visiblePhotos(s).single.id, 'alb1-p4');
    });
  });

  group('五态角标', () {
    test('网络类错误 3001/3002/3003 → offline', () {
      for (final code in [
        ChatErrorCode.serverUnreachable,
        ChatErrorCode.tlsUntrusted,
        ChatErrorCode.contractMismatch,
      ]) {
        final s = photosReduce(initialPhotosState(), PhotosError(code));
        expect(s.badge, ChatBadge.offline, reason: 'code=$code');
        expect(s.errorCode, code);
      }
    });

    test('游标过期 3004 → gap，其余 → error', () {
      expect(
        photosReduce(initialPhotosState(), const PhotosError(3004)).badge,
        ChatBadge.gap,
      );
      expect(
        photosReduce(initialPhotosState(), const PhotosError(5001)).badge,
        ChatBadge.error,
      );
    });

    test('offline/gap/synced 动作，synced 清掉错误码', () {
      var s = photosReduce(initialPhotosState(), const PhotosOffline());
      expect(s.badge, ChatBadge.offline);
      s = photosReduce(s, const PhotosGap());
      expect(s.badge, ChatBadge.gap);
      s = photosReduce(s, const PhotosError(5001));
      s = photosReduce(s, const PhotosSynced());
      expect(s.badge, ChatBadge.synced);
      expect(s.errorCode, isNull);
    });

    test('hydrate 回 synced 并清错误码', () {
      var s = photosReduce(initialPhotosState(), const PhotosError(5001));
      s = photosReduce(s, const PhotosHydrate([_p1]));
      expect(s.badge, ChatBadge.synced);
      expect(s.errorCode, isNull);
    });

    test('初始为已同步且无照片', () {
      final s = initialPhotosState();
      expect(s.badge, ChatBadge.synced);
      expect(s.items, isEmpty);
      expect(s.albums, isEmpty);
      expect(s.selected, isEmpty);
      expect(s.role, PhotoRole.guest);
      expect(s.errorCode, isNull);
    });
  });

  group('UiPhoto.fromMap', () {
    test('收 snake_case 并保留尺寸', () {
      final photo = UiPhoto.fromMap(const {
        'id': 'p9',
        'name': 'e.jpg',
        'capture_time': '2026-02-01T07:30:00Z',
        'size': 2048,
      });
      expect(photo.captureTime, '2026-02-01T07:30:00Z');
      expect(photo.fileId, 'p9');
      expect(photo.sizeBytes, 2048);
    });

    test('收 camelCase；缺字段给空串而不是崩', () {
      final photo = UiPhoto.fromMap(const {
        'id': 'p10',
        'name': 'f.jpg',
        'captureTime': '2026-02-02T00:00:00Z',
        'mime': 'image/png',
        'fileId': 'f10',
      });
      expect(photo.mime, 'image/png');
      expect(photo.fileId, 'f10');
      expect(photo.sizeBytes, 0);
      expect(UiPhoto.fromMap(const {}).name, '');
    });
  });
}
