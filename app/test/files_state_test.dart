// 文件状态机单测：逐分支对应 ui/src/screens/files/reducer.test.ts。
import 'package:flutter_test/flutter_test.dart';
import 'package:relax_app/state/chat_state.dart' show ChatBadge;
import 'package:relax_app/state/files_state.dart';

const _file = UiFile(id: 'f1', name: 'a.png', size: 100, mime: 'image/png');
const _task = UploadTask(
  id: 'u1',
  name: 'a.png',
  uploaded: 0,
  total: 100,
  status: UploadStatus.uploading,
);

void main() {
  group('filesReduce 能力控制', () {
    test('read_files 全员含 GUEST，upload_files 不含 CHILD/GUEST', () {
      expect(canReadFiles(FilesRole.guest), isTrue);
      expect(canUploadFiles(FilesRole.member), isTrue);
      expect(canUploadFiles(FilesRole.child), isFalse);
      expect(canUploadFiles(FilesRole.guest), isFalse);
    });

    test('clear_recycle_bin 仅 OWNER，restore_any_file OWNER/ADMIN', () {
      expect(canClearRecycle(FilesRole.owner), isTrue);
      expect(canClearRecycle(FilesRole.admin), isFalse);
      expect(canRestoreAny(FilesRole.admin), isTrue);
      expect(canRestoreAny(FilesRole.member), isFalse);
    });

    test('未知角色串回落到 GUEST', () {
      expect(FilesRole.fromWire('OWNER'), FilesRole.owner);
      expect(FilesRole.fromWire('SOMETHING'), FilesRole.guest);
    });
  });

  group('filesReduce 上传与断点续传', () {
    test('hydrate 载入文件列表并清错误', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesMarkError(5001),
      );
      state = filesReduce(state, const FilesHydrate([_file]));
      expect(state.items.single.id, 'f1');
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });

    test('uploadStart 置 pending，progress 只更新指定任务', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      expect(state.badge, ChatBadge.pending);
      state = filesReduce(
        state,
        const FilesUploadStart(UploadTask(
          id: 'u2',
          name: 'b.png',
          uploaded: 0,
          total: 100,
          status: UploadStatus.uploading,
        )),
      );
      state = filesReduce(state, const FilesUploadProgress('u1', 60));
      expect(state.uploads.firstWhere((t) => t.id == 'u1').uploaded, 60);
      expect(state.uploads.firstWhere((t) => t.id == 'u2').uploaded, 0);
    });

    test('uploadStart 同 id 替换旧任务，不产生重复行', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      state = filesReduce(
        state,
        const FilesUploadStart(UploadTask(
          id: 'u1',
          name: 'a.png',
          uploaded: 10,
          total: 100,
          status: UploadStatus.uploading,
        )),
      );
      expect(state.uploads, hasLength(1));
      expect(state.uploads.single.uploaded, 10);
    });

    test('UPLOAD_INTERRUPTED 置 interrupted 可续传，badge=pending', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      state = filesReduce(state, const FilesUploadInterrupted('u1'));
      expect(state.uploads.single.status, UploadStatus.interrupted);
      expect(state.badge, ChatBadge.pending);
      expect(state.errorCode, FilesErrorCode.uploadInterrupted);
    });

    test('uploadDone 完成、补满进度并回到 synced', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      state = filesReduce(state, const FilesUploadDone('u1'));
      expect(state.uploads.single.status, UploadStatus.done);
      expect(state.uploads.single.uploaded, 100);
      expect(state.badge, ChatBadge.synced);
    });

    test('uploadFailed 按错误码分类角标', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      state = filesReduce(state, const FilesUploadFailed('u1', 2006));
      expect(state.uploads.single.status, UploadStatus.failed);
      expect(state.badge, ChatBadge.error);
      state = filesReduce(
        state,
        const FilesUploadFailed('u1', FilesErrorCode.serverUnreachable),
      );
      expect(state.badge, ChatBadge.offline);
    });

    test('removeUpload 清理任务', () {
      var state = filesReduce(
        const FilesViewState(),
        const FilesUploadStart(_task),
      );
      state = filesReduce(state, const FilesRemoveUpload('u1'));
      expect(state.uploads, isEmpty);
    });

    test('recycleLoaded 载入回收站且不动文件列表', () {
      final state = filesReduce(
        const FilesViewState(items: [_file]),
        const FilesRecycleLoaded([_file]),
      );
      expect(state.recycle, hasLength(1));
      expect(state.items, hasLength(1));
    });

    test('进度换算对 total=0 安全', () {
      const zero = UploadTask(
        id: 'z',
        name: 'z',
        uploaded: 0,
        total: 0,
        status: UploadStatus.uploading,
      );
      expect(zero.progress, 0);
    });
  });

  group('filesReduce 五态角标', () {
    test('网络类错误 → offline（按 code）', () {
      for (final code in [
        FilesErrorCode.serverUnreachable,
        FilesErrorCode.tlsUntrusted,
        FilesErrorCode.contractMismatch,
      ]) {
        final state = filesReduce(
          const FilesViewState(),
          FilesMarkError(code),
        );
        expect(state.badge, ChatBadge.offline, reason: 'code=$code');
        expect(state.errorCode, code);
      }
    });

    test('游标过期 → gap，其余 → error，3005 → pending', () {
      expect(
        filesReduce(
          const FilesViewState(),
          const FilesMarkError(FilesErrorCode.cursorExpired),
        ).badge,
        ChatBadge.gap,
      );
      expect(
        filesReduce(const FilesViewState(), const FilesMarkError(5001)).badge,
        ChatBadge.error,
      );
      expect(filesBadgeForFailure(FilesErrorCode.uploadInterrupted),
          ChatBadge.pending);
    });

    test('offline/gap/synced 动作', () {
      var state = filesReduce(const FilesViewState(), const FilesOffline());
      expect(state.badge, ChatBadge.offline);
      state = filesReduce(state, const FilesGap());
      expect(state.badge, ChatBadge.gap);
      state = filesReduce(state, const FilesMarkError(5001));
      state = filesReduce(state, const FilesSynced());
      expect(state.badge, ChatBadge.synced);
      expect(state.errorCode, isNull);
    });
  });
}
