import 'dart:io';
import 'dart:math';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 菜品照片、同席照的落盘与读取。数据库只存 `photos/<文件名>` 这样的相对路径，
/// 真正的图片留在应用文档目录里，不混进数据库文件。
abstract interface class DishPhotoStore {
  /// 从相册选一张图并复制进应用目录。取消返回 null，出错会抛出。
  Future<String?> pickFromGallery();

  /// 给整顿饭选一张同席照；和菜品照片走同一处存放，文件名单独起头。
  Future<String?> pickTablePhotoFromGallery();

  /// 把相对路径解析成本地绝对路径；不像自己存的照片就返回 null。
  String? localPath(String? relativePath);

  /// 删掉一张已经落盘的照片；文件本来就不在也不算错。
  Future<void> delete(String relativePath);
}

typedef PhotoFilePicker = Future<XFile?> Function();

class FileDishPhotoStore implements DishPhotoStore {
  FileDishPhotoStore({
    required this.documentsDirectory,
    PhotoFilePicker? picker,
    Random? random,
  }) : _picker = picker ?? _pickWithGallery,
       _random = random ?? Random();

  /// App 启动时用一次，照片放在应用文档目录的 `photos/` 下。
  static Future<FileDishPhotoStore> open({PhotoFilePicker? picker}) async {
    final documents = await getApplicationDocumentsDirectory();
    return FileDishPhotoStore(documentsDirectory: documents, picker: picker);
  }

  final Directory documentsDirectory;
  final PhotoFilePicker _picker;
  final Random _random;

  Directory get photosDirectory =>
      Directory(p.join(documentsDirectory.path, 'photos'));

  static Future<XFile?> _pickWithGallery() {
    return ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 88,
    );
  }

  @override
  Future<String?> pickFromGallery() => _pickAndStore('dish');

  @override
  Future<String?> pickTablePhotoFromGallery() => _pickAndStore('table');

  Future<String?> _pickAndStore(String prefix) async {
    final picked = await _picker();
    if (picked == null) return null;
    final directory = photosDirectory;
    await directory.create(recursive: true);
    final extension = _safeExtension(picked);
    File destination;
    String filename;
    do {
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final salt = _random.nextInt(1 << 30).toRadixString(16);
      filename = '${prefix}_${stamp}_$salt.$extension';
      destination = File(p.join(directory.path, filename));
    } while (await destination.exists());
    await File(picked.path).copy(destination.path);
    return 'photos/$filename';
  }

  String _safeExtension(XFile picked) {
    var extension = p.extension(picked.name).toLowerCase();
    if (extension.isEmpty) extension = p.extension(picked.path).toLowerCase();
    const allowed = <String>{
      '.jpg',
      '.jpeg',
      '.png',
      '.webp',
      '.gif',
      '.bmp',
      '.heic',
      '.heif',
    };
    return allowed.contains(extension) ? extension.substring(1) : 'jpg';
  }

  @override
  String? localPath(String? relativePath) {
    final normalized = relativePath?.trim().replaceAll('\\', '/');
    if (normalized == null || normalized.isEmpty) return null;
    final slash = normalized.indexOf('/');
    if (slash <= 0) return null;
    final folder = normalized.substring(0, slash);
    final filename = normalized.substring(slash + 1);
    if (folder != 'photos' ||
        filename.isEmpty ||
        filename == '.' ||
        filename == '..' ||
        filename.contains('/') ||
        filename.contains(':')) {
      return null;
    }
    return p.join(photosDirectory.path, filename);
  }

  @override
  Future<void> delete(String relativePath) async {
    final path = localPath(relativePath);
    if (path == null) {
      throw ArgumentError.value(
        relativePath,
        'relativePath',
        '照片必须存在 photos/ 下',
      );
    }
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}

/// 清掉不再被记录引用的照片（菜品照片与同席照）。
/// 删除文件是收尾动作，失败不该盖掉已经落库的结果。
Future<void> deleteDishPhotos(
  DishPhotoStore? store,
  Iterable<String?> relativePaths,
) async {
  if (store == null) return;
  for (final path in relativePaths.whereType<String>().toSet()) {
    try {
      await store.delete(path);
    } catch (_) {
      // 原记录已经改好或删掉，留下的一张旧文件不影响数据正确。
    }
  }
}
