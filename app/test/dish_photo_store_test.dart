import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:food_map/data/dish_photo_store.dart';

class _RecordingPhotoStore implements DishPhotoStore {
  final List<String> present = <String>[];
  final List<String> deleted = <String>[];
  final String? failOn;

  _RecordingPhotoStore({this.failOn});

  @override
  Future<String?> pickFromGallery() async => null;

  @override
  Future<String?> pickTablePhotoFromGallery() async => null;

  @override
  String? localPath(String? relativePath) => relativePath;

  @override
  Future<void> delete(String relativePath) async {
    deleted.add(relativePath);
    if (relativePath == failOn) throw const FileSystemException('disk busy');
    present.remove(relativePath);
  }
}

void main() {
  late Directory tempDir;
  late File sourceA;
  late File sourceB;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('food_map_photo_test_');
    sourceA = File('test/fixtures/dish_a.png').absolute;
    sourceB = File('test/fixtures/dish_b.png').absolute;
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('选图复制进应用文档目录，保留原图，连续两张不互相覆盖', () async {
    final queue = <XFile?>[XFile(sourceA.path), XFile(sourceB.path)];
    final store = FileDishPhotoStore(
      documentsDirectory: tempDir,
      picker: () async => queue.removeAt(0),
    );

    final first = await store.pickFromGallery();
    final second = await store.pickFromGallery();

    expect(first, startsWith('photos/dish_'));
    expect(first, endsWith('.png'));
    expect(second, startsWith('photos/dish_'));
    expect(second, endsWith('.png'));
    expect(second, isNot(first));
    expect(await sourceA.exists(), isTrue);
    expect(await sourceB.exists(), isTrue);

    final firstFile = File(store.localPath(first)!);
    final secondFile = File(store.localPath(second)!);
    expect(await firstFile.readAsBytes(), await sourceA.readAsBytes());
    expect(await secondFile.readAsBytes(), await sourceB.readAsBytes());
    expect(firstFile.parent.path, store.photosDirectory.path);
  });

  test('取消返回 null 不建文件；未知后缀按 jpg 存', () async {
    final unknown = sourceA.copySync(
      '${tempDir.path}${Platform.pathSeparator}upload.HEIC2',
    );
    final queue = <XFile?>[null, XFile(unknown.path)];
    final store = FileDishPhotoStore(
      documentsDirectory: tempDir,
      picker: () async => queue.removeAt(0),
    );

    expect(await store.pickFromGallery(), isNull);
    expect(await store.photosDirectory.exists(), isFalse);

    final saved = await store.pickFromGallery();
    expect(saved, startsWith('photos/dish_'));
    expect(saved, endsWith('.jpg'));
    expect(
      await File(store.localPath(saved)!).readAsBytes(),
      await sourceA.readAsBytes(),
    );
  });

  test('同席照与菜品照片分开起名，同一处落盘，连续选不互相覆盖', () async {
    final queue = <XFile?>[XFile(sourceA.path), XFile(sourceB.path)];
    final store = FileDishPhotoStore(
      documentsDirectory: tempDir,
      picker: () async => queue.removeAt(0),
    );

    final dish = (await store.pickFromGallery())!;
    final table = (await store.pickTablePhotoFromGallery())!;

    expect(dish, startsWith('photos/dish_'));
    expect(table, startsWith('photos/table_'));
    expect(table, isNot(dish));
    expect(
      File(store.localPath(table)!).parent.path,
      store.photosDirectory.path,
    );
    expect(
      await File(store.localPath(dish)!).readAsBytes(),
      await sourceA.readAsBytes(),
    );
    expect(
      await File(store.localPath(table)!).readAsBytes(),
      await sourceB.readAsBytes(),
    );
    expect(await sourceA.exists(), isTrue);
    expect(await sourceB.exists(), isTrue);
  });

  test('取消选同席照返回 null，不建目录也不留文件', () async {
    final store = FileDishPhotoStore(
      documentsDirectory: tempDir,
      picker: () async => null,
    );

    expect(await store.pickTablePhotoFromGallery(), isNull);
    expect(await store.photosDirectory.exists(), isFalse);
  });

  test('只解析自己 photos 目录下的安全相对路径，越界与绝对路径都不认', () async {
    final store = FileDishPhotoStore(documentsDirectory: tempDir);

    expect(store.localPath(null), isNull);
    expect(store.localPath(''), isNull);
    expect(store.localPath('dish.png'), isNull);
    expect(store.localPath('/photos/dish.png'), isNull);
    expect(store.localPath('photos/../secret.jpg'), isNull);
    expect(store.localPath(r'photos\..\secret.jpg'), isNull);
    expect(store.localPath('photos/sub/dish.png'), isNull);
    expect(store.localPath('photos/..'), isNull);
    expect(store.localPath('photos/C:secret.png'), isNull);
    expect(store.localPath('other/dish.png'), isNull);

    final safe = store.localPath('photos/dish_1.png');
    expect(safe, isNotNull);
    expect(File(safe!).parent.path, store.photosDirectory.path);
    expect(File(safe).uri.pathSegments.last, 'dish_1.png');
  });

  test('删除会真删落盘文件；重复删不报错；拒绝不安全路径', () async {
    final store = FileDishPhotoStore(
      documentsDirectory: tempDir,
      picker: () async => XFile(sourceA.path),
    );
    final saved = (await store.pickFromGallery())!;
    final file = File(store.localPath(saved)!);
    expect(await file.exists(), isTrue);

    await store.delete(saved);
    expect(await file.exists(), isFalse);
    await store.delete(saved);

    await expectLater(store.delete('../outside.jpg'), throwsArgumentError);
    await expectLater(
      store.delete('photos/../../outside.jpg'),
      throwsArgumentError,
    );
    // 路径被拒绝时，应用目录外的文件一根汗毛都不动。
    final outside = File(
      '${tempDir.parent.path}${Platform.pathSeparator}outside.jpg',
    );
    expect(await outside.exists(), isFalse);
  });

  test('清理多个路径去重；单个失败不拦后面的；空 store 安全', () async {
    final store = _RecordingPhotoStore(
      failOn: 'photos/b.jpg',
    )..present.addAll(<String>['photos/a.jpg', 'photos/b.jpg', 'photos/c.jpg']);

    await deleteDishPhotos(store, <String?>[
      'photos/a.jpg',
      'photos/a.jpg',
      'photos/b.jpg',
      null,
      'photos/c.jpg',
    ]);
    expect(store.deleted, <String>[
      'photos/a.jpg',
      'photos/b.jpg',
      'photos/c.jpg',
    ]);
    expect(store.present, <String>['photos/b.jpg']);

    await deleteDishPhotos(null, <String?>['photos/a.jpg']);
  });
}
