import 'package:flutter/services.dart';

import 'xatie_result.dart';

/// 原生存图/分享通道的 Dart 侧接口，方便预览页与自检替换实现。
abstract interface class XatiePlatform {
  Future<XatiePlatformSaveResult> saveImage({
    required String path,
    required String displayName,
  });

  Future<XatiePlatformShareResult> shareImage({required String path});
}

/// 与 Android `XatieBridge` 通信的固定通道；不把原生异常原文带给界面。
class MethodChannelXatiePlatform implements XatiePlatform {
  MethodChannelXatiePlatform({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('food_map/xatie');

  final MethodChannel _channel;

  @override
  Future<XatiePlatformSaveResult> saveImage({
    required String path,
    required String displayName,
  }) async {
    try {
      final result = await _channel.invokeMethod<Object?>(
        'saveImage',
        <String, Object?>{'path': path, 'displayName': displayName},
      );
      if (result is String && result.isNotEmpty) {
        return XatiePlatformSaveSuccess(result);
      }
      if (result is Map) {
        final value = result['displayName'];
        if (value is String && value.isNotEmpty) {
          return XatiePlatformSaveSuccess(value);
        }
      }
      return const XatiePlatformSaveFailure(
        XatieFailure(XatieFailureCode.saveFailed),
      );
    } on MissingPluginException {
      return const XatiePlatformSaveFailure(
        XatieFailure(XatieFailureCode.platformUnavailable),
      );
    } on PlatformException catch (error) {
      return XatiePlatformSaveFailure(XatieFailure(_saveCode(error.code)));
    } catch (_) {
      return const XatiePlatformSaveFailure(
        XatieFailure(XatieFailureCode.saveFailed),
      );
    }
  }

  @override
  Future<XatiePlatformShareResult> shareImage({required String path}) async {
    try {
      final result = await _channel.invokeMethod<Object?>(
        'shareImage',
        <String, Object?>{'path': path},
      );
      if (result == 'shared') return const XatiePlatformShared();
      if (result == 'cancelled') return const XatiePlatformShareCancelled();
      return const XatiePlatformShareFailure(
        XatieFailure(XatieFailureCode.shareFailed),
      );
    } on MissingPluginException {
      return const XatiePlatformShareFailure(
        XatieFailure(XatieFailureCode.platformUnavailable),
      );
    } on PlatformException catch (error) {
      return XatiePlatformShareFailure(
        XatieFailure(_shareCode(error.code)),
      );
    } catch (_) {
      return const XatiePlatformShareFailure(
        XatieFailure(XatieFailureCode.shareFailed),
      );
    }
  }

  static XatieFailureCode _saveCode(String code) {
    switch (code) {
      case 'busy':
        return XatieFailureCode.saveBusy;
      case 'unsupported':
        return XatieFailureCode.saveUnsupported;
      case 'bad_args':
        return XatieFailureCode.saveBadArgs;
      case 'write_failed':
        return XatieFailureCode.saveWriteFailed;
      case 'unavailable':
        return XatieFailureCode.saveUnavailable;
      case 'unknown_method':
        return XatieFailureCode.unknownMethod;
      default:
        return XatieFailureCode.saveFailed;
    }
  }

  static XatieFailureCode _shareCode(String code) {
    switch (code) {
      case 'busy':
        return XatieFailureCode.shareBusy;
      case 'bad_args':
        return XatieFailureCode.shareBadArgs;
      case 'unavailable':
        return XatieFailureCode.shareUnavailable;
      case 'unknown_method':
        return XatieFailureCode.unknownMethod;
      default:
        return XatieFailureCode.shareFailed;
    }
  }
}
