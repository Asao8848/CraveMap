import 'package:flutter/services.dart' show MethodChannel;

/// 系统文件界面：导出时把备份包交给用户选好的位置，导入时让用户挑一个 zip。
///
/// 走原生 SAF（Storage Access Framework），不申请存储权限，也不上传。
abstract interface class BackupFileGateway {
  /// 让用户选一个备份 zip。原生侧会把内容复制进应用缓存目录并返回本地路径；
  /// 用户取消返回 null。
  Future<String?> pickBackupZip();

  /// 让用户选保存位置并把 [sourcePath] 写过去；返回是否真的写成了。
  /// 用户取消返回 false，不抛错。
  Future<bool> saveBackupZip({
    required String sourcePath,
    required String suggestedName,
  });
}

class BackupException implements Exception {
  const BackupException(this.message);

  /// 给用户看的一句话，不含路径、店名、照片名或 Key。
  final String message;

  @override
  String toString() => message;
}

/// 真正调 Android 原生通道的实现；测试里可以换成假的 gateway。
class MethodChannelBackupFileGateway implements BackupFileGateway {
  const MethodChannelBackupFileGateway();

  static const MethodChannel _channel = MethodChannel('food_map/backup_files');

  @override
  Future<String?> pickBackupZip() async {
    try {
      final path = await _channel.invokeMethod<String>('pickBackupFile');
      if (path == null || path.isEmpty) return null;
      return path;
    } catch (_) {
      throw const BackupException('没能打开系统文件选择，稍后再试一次。');
    }
  }

  @override
  Future<bool> saveBackupZip({
    required String sourcePath,
    required String suggestedName,
  }) async {
    try {
      final saved = await _channel.invokeMethod<bool>(
        'saveBackupFile',
        <String, Object?>{'sourcePath': sourcePath, 'suggestedName': suggestedName},
      );
      return saved ?? false;
    } catch (_) {
      throw const BackupException('没能打开系统保存位置，备份没导出。');
    }
  }
}
