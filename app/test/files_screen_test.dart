// 文件屏 widget test：列表 / 空态 / 错误态 / 离线重试 / 上传进度条。
// 数据层用本文件内的 ListSource 替身，不触网也不 mock 服务端。
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:relax_app/data/list_gateway.dart';
import 'package:relax_app/state/files_state.dart';
import 'package:relax_app/state/list_gateway_provider.dart';
import 'package:relax_app/ui/files/files_screen.dart';

class _StubFiles implements ListSource {
  _StubFiles({this.rows = const [], this.failCode});

  final List<Map<String, dynamic>> rows;
  final int? failCode;
  int calls = 0;

  @override
  Future<List<Map<String, dynamic>>> list(
    String resource, {
    required String token,
    required String arrayKey,
  }) async {
    calls++;
    if (failCode != null) {
      throw ApiFailure(failCode!, 'STUB');
    }
    return rows;
  }
}

Future<ProviderContainer> _pump(WidgetTester tester, ListSource source) async {
  final container = ProviderContainer(
    overrides: [listGatewayProvider.overrideWithValue(source)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: FilesScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('列表渲染名字与大小', (tester) async {
    final source = _StubFiles(rows: [
      {'id': 'f1', 'name': 'a.png', 'size': 100, 'mime': 'image/png'},
      {'id': 'f2', 'name': 'b.pdf', 'size': 2048, 'mime': 'application/pdf'},
    ]);
    await _pump(tester, source);
    expect(source.calls, 1);
    expect(find.byKey(const Key('filesList')), findsOneWidget);
    expect(find.text('a.png'), findsOneWidget);
    expect(find.text('100 B · image/png'), findsOneWidget);
    expect(find.text('2.0 KB · application/pdf'), findsOneWidget);
    expect(find.text('已同步'), findsOneWidget);
  });

  testWidgets('空列表显示空态', (tester) async {
    await _pump(tester, _StubFiles());
    expect(find.byKey(const Key('filesEmpty')), findsOneWidget);
    expect(find.byKey(const Key('filesList')), findsNothing);
  });

  testWidgets('契约错误码显示错误态', (tester) async {
    await _pump(tester, _StubFiles(failCode: 5001));
    expect(find.byKey(const Key('filesError')), findsOneWidget);
    expect(find.text('出错了'), findsOneWidget);
    expect(find.textContaining('5001'), findsOneWidget);
  });

  testWidgets('形状错误按离线处理，重试重新拉取', (tester) async {
    final source = _StubFiles(failCode: -1);
    await _pump(tester, source);
    expect(find.text('离线，稍后重试'), findsOneWidget);
    expect(find.byKey(const Key('filesRetry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('filesRetry')));
    await tester.pumpAndSettle();
    expect(source.calls, 2);
  });

  testWidgets('上传进度条由 uploaded/total 驱动', (tester) async {
    final container = await _pump(tester, _StubFiles());
    final controller = container.read(filesControllerProvider.notifier);
    controller.dispatch(const FilesSetRole(FilesRole.member));
    controller.dispatch(const FilesUploadStart(UploadTask(
      id: 'u1',
      name: 'a.png',
      uploaded: 0,
      total: 100,
      status: UploadStatus.uploading,
    )));
    controller.dispatch(const FilesUploadProgress('u1', 40));
    await tester.pump();

    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const Key('filesProgress')),
    );
    expect(bar.value, closeTo(0.4, 0.0001));
    expect(find.text('40/100 B'), findsOneWidget);
    expect(find.text('同步中（断点续传）'), findsOneWidget);
  });

  testWidgets('上传中断保留进度并可续传', (tester) async {
    final container = await _pump(tester, _StubFiles());
    final controller = container.read(filesControllerProvider.notifier);
    controller.dispatch(const FilesSetRole(FilesRole.member));
    controller.dispatch(const FilesUploadStart(UploadTask(
      id: 'u1',
      name: 'a.png',
      uploaded: 70,
      total: 100,
      status: UploadStatus.uploading,
    )));
    controller.dispatch(const FilesUploadInterrupted('u1'));
    await tester.pump();

    expect(find.text('已中断（可续传）'), findsOneWidget);
    expect(find.text('同步中（断点续传）'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const Key('filesProgress')),
    );
    expect(bar.value, closeTo(0.7, 0.0001));
  });

  testWidgets('访客看不到上传区，回收站有内容时显示', (tester) async {
    final container = await _pump(tester, _StubFiles());
    final controller = container.read(filesControllerProvider.notifier);
    controller.dispatch(const FilesRecycleLoaded([
      UiFile(id: 'r1', name: 'old.txt', size: 1, mime: 'text/plain'),
    ]));
    await tester.pump();

    expect(find.byKey(const Key('filesProgress')), findsNothing);
    expect(find.textContaining('回收站'), findsOneWidget);
    expect(find.text('old.txt'), findsOneWidget);
  });
}
