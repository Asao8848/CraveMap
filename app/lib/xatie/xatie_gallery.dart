import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'xatie_platform.dart';
import 'xatie_png.dart';
import 'xatie_result.dart';

typedef XatieTempRootProvider = Future<Directory> Function();

/// 存图：先把成品 PNG 写进应用临时目录并读回核对，再交给原生写入相册。
class XatieGallerySaver {
  XatieGallerySaver({
    XatiePlatform? platform,
    XatieTempRootProvider? tempRootProvider,
  })  : _platform = platform ?? MethodChannelXatiePlatform(),
        _tempRootProvider = tempRootProvider ?? getTemporaryDirectory;

  final XatiePlatform _platform;
  final XatieTempRootProvider _tempRootProvider;

  static int _sequence = 0;

  static final RegExp _displayNamePattern =
      RegExp(r'^席帖-[0-9]{8}-[0-9]{6}\.png$');

  Future<XatieSaveOutcome> save(
    Uint8List png, {
    required String displayName,
  }) async {
    if (!_validPng(png, displayName)) {
      return const XatieSaveFailed(
        XatieFailure(XatieFailureCode.invalidImage),
      );
    }

    File? part;
    File? ready;
    final Directory root;
    try {
      root = await _tempRootProvider();
    } catch (_) {
      return const XatieSaveFailed(
        XatieFailure(XatieFailureCode.tempWriteFailed),
      );
    }
    final dir = Directory(p.join(root.path, 'xatie_tmp'));
    return _withDirectoryLock(_lockKey(dir), () async {
      try {
        try {
          await _resetDirectory(dir);
          final seq = ++_sequence;
          part = File(p.join(dir.path, 'draft_$seq.part'));
          ready = File(p.join(dir.path, 'draft_$seq.png'));
          await part!.writeAsBytes(png, flush: true);
          if (await part!.length() != png.length) {
            return const XatieSaveFailed(
              XatieFailure(XatieFailureCode.tempWriteFailed),
            );
          }
          await part!.rename(ready!.path);
          part = null;
          final readBack = await ready!.readAsBytes();
          if (!_sameBytes(readBack, png)) {
            return const XatieSaveFailed(
              XatieFailure(XatieFailureCode.tempWriteFailed),
            );
          }
        } catch (_) {
          return const XatieSaveFailed(
            XatieFailure(XatieFailureCode.tempWriteFailed),
          );
        }

        try {
          final result = await _platform.saveImage(
            path: ready!.path,
            displayName: displayName,
          );
          switch (result) {
            case XatiePlatformSaveSuccess(displayName: final resultName):
              return XatieSaveSuccess(
                displayName: (resultName == null || resultName.isEmpty)
                    ? displayName
                    : resultName,
              );
            case XatiePlatformSaveFailure(:final failure):
              return XatieSaveFailed(failure);
          }
        } catch (_) {
          return const XatieSaveFailed(
            XatieFailure(XatieFailureCode.saveFailed),
          );
        }
      } finally {
        await _cleanup(<File?>[part, ready], 'save_cleanup');
      }
    });
  }
}

/// 分享：临时副本必须有成品校验，交给系统分享后无论结果都删除副本。
class XatieSharer {
  XatieSharer({
    XatiePlatform? platform,
    XatieTempRootProvider? tempRootProvider,
  })  : _platform = platform ?? MethodChannelXatiePlatform(),
        _tempRootProvider = tempRootProvider ?? getTemporaryDirectory;

  final XatiePlatform _platform;
  final XatieTempRootProvider _tempRootProvider;

  static int _sequence = 0;

  Future<XatieShareOutcome> share(
    Uint8List png, {
    required String displayName,
  }) async {
    if (!_validPng(png, displayName)) {
      return const XatieShareFailed(
        XatieFailure(XatieFailureCode.invalidImage),
      );
    }

    File? part;
    File? ready;
    final Directory root;
    try {
      root = await _tempRootProvider();
    } catch (_) {
      return const XatieShareFailed(
        XatieFailure(XatieFailureCode.tempWriteFailed),
      );
    }
    final dir = Directory(p.join(root.path, 'xatie_share'));
    return _withDirectoryLock(_lockKey(dir), () async {
      try {
        try {
          await _resetDirectory(dir);
          final seq = ++_sequence;
          part = File(p.join(dir.path, 'share_$seq.part'));
          ready = File(p.join(dir.path, displayName));
          await part!.writeAsBytes(png, flush: true);
          if (await part!.length() != png.length) {
            return const XatieShareFailed(
              XatieFailure(XatieFailureCode.tempWriteFailed),
            );
          }
          await part!.rename(ready!.path);
          part = null;
          final readBack = await ready!.readAsBytes();
          if (!_sameBytes(readBack, png)) {
            return const XatieShareFailed(
              XatieFailure(XatieFailureCode.tempWriteFailed),
            );
          }
        } catch (_) {
          return const XatieShareFailed(
            XatieFailure(XatieFailureCode.tempWriteFailed),
          );
        }

        try {
          final result = await _platform.shareImage(path: ready!.path);
          switch (result) {
            case XatiePlatformShared():
              return const XatieShareSucceeded();
            case XatiePlatformShareCancelled():
              return const XatieShareCancelled();
            case XatiePlatformShareFailure(:final failure):
              return XatieShareFailed(failure);
          }
        } catch (_) {
          return const XatieShareFailed(
            XatieFailure(XatieFailureCode.shareFailed),
          );
        }
      } finally {
        await _cleanup(<File?>[part, ready], 'share_cleanup');
      }
    });
  }
}

bool _validPng(Uint8List png, String displayName) {
  if (!XatieGallerySaver._displayNamePattern.hasMatch(displayName)) {
    return false;
  }
  return isValidXatiePng(png);
}

/// 按临时目录串行化：同一目录同一时刻只有一单在途，重置目录不会删到别人的文件。
/// 键是规范化后的绝对目录路径；不同目录（如 xatie_tmp 与 xatie_share）互不阻塞。
final Map<String, Future<void>> _directoryLocks = <String, Future<void>>{};

String _lockKey(Directory dir) {
  final normalized = p.normalize(p.absolute(dir.path));
  return Platform.isWindows ? normalized.toLowerCase() : normalized;
}

Future<T> _withDirectoryLock<T>(
  String key,
  Future<T> Function() action,
) async {
  final previous = _directoryLocks[key];
  final completer = Completer<void>();
  final tail = completer.future;
  _directoryLocks[key] = tail;
  if (previous != null) {
    try {
      await previous;
    } catch (_) {
      // 前一单的收尾异常不能卡住后面的队列。
    }
  }
  try {
    return await action();
  } finally {
    completer.complete();
    if (identical(_directoryLocks[key], tail)) {
      _directoryLocks.remove(key);
    }
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> _resetDirectory(Directory dir) async {
  if (await dir.exists()) {
    await dir.delete(recursive: true);
  }
  await dir.create(recursive: true);
}

Future<void> _cleanup(List<File?> files, String event) async {
  try {
    for (final file in files) {
      if (file != null && await file.exists()) {
        await file.delete();
      }
    }
  } catch (_) {
    if (kDebugMode) debugPrint('[xatie] $event');
  }
}
