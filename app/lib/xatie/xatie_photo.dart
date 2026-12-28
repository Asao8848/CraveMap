import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;

import 'xatie_result.dart';

/// 只读照片来源：拿到可用图或明确的不可用原因，不修改照片目录。
abstract interface class XatiePhotoSource {
  Future<XatiePhotoResult> load(String? reference);
}

/// 没有服务注入时的空实现：任何引用都按缺图处理。
class XatieEmptyPhotoSource implements XatiePhotoSource {
  const XatieEmptyPhotoSource();

  @override
  Future<XatiePhotoResult> load(String? reference) async =>
      const XatiePhotoResult.absent(XatieFailure(XatieFailureCode.photoMissing));
}

/// 从应用私有 `photos/` 目录读取单张照片；任何越界或坏图都降级为 absent。
class XatieFilePhotoSource implements XatiePhotoSource {
  const XatieFilePhotoSource({required this.photosDirectory});

  final String photosDirectory;

  static const String _prefix = 'photos/';

  @override
  Future<XatiePhotoResult> load(String? reference) async {
    final name = _safeFileName(reference);
    if (name == null) {
      return const XatiePhotoResult.absent(
        XatieFailure(XatieFailureCode.photoInvalidPath),
      );
    }

    try {
      final root = Directory(photosDirectory);
      if (!await root.exists()) {
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoMissing),
        );
      }
      final canonicalRoot = await root.resolveSymbolicLinks();
      final candidate = File(p.join(canonicalRoot, name));
      final resolved = await candidate.resolveSymbolicLinks();
      if (p.dirname(resolved) != canonicalRoot) {
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoOutsidePhotos),
        );
      }
      final file = File(resolved);
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoMissing),
        );
      }
      if (stat.size <= 0) {
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoEmpty),
        );
      }
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoEmpty),
        );
      }
      return await _decode(bytes);
    } on FileSystemException {
      return const XatiePhotoResult.absent(
        XatieFailure(XatieFailureCode.photoMissing),
      );
    }
  }

  static String? _safeFileName(String? reference) {
    final normalized = reference?.trim();
    if (normalized == null || !normalized.startsWith(_prefix)) return null;
    final name = normalized.substring(_prefix.length);
    if (name.isEmpty || name == '.' || name == '..' || name.contains('..')) {
      return null;
    }
    for (final unit in name.codeUnits) {
      if (unit < 0x20 || unit == 0x7F) return null;
    }
    if (name.contains('/') ||
        name.contains(r'\') ||
        name.contains(':') ||
        name.contains('*') ||
        name.contains('?') ||
        name.contains('"') ||
        name.contains('<') ||
        name.contains('>') ||
        name.contains('|')) {
      return null;
    }
    return name;
  }

  static Future<XatiePhotoResult> _decode(Uint8List bytes) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      image = frame.image;
      if (image.width <= 0 || image.height <= 0) {
        image.dispose();
        return const XatiePhotoResult.absent(
          XatieFailure(XatieFailureCode.photoDecode),
        );
      }
      return XatiePhotoResult.ready(image);
    } catch (_) {
      image?.dispose();
      return const XatiePhotoResult.absent(
        XatieFailure(XatieFailureCode.photoDecode),
      );
    } finally {
      codec?.dispose();
    }
  }
}
