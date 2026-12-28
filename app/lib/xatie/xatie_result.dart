import 'dart:typed_data';
import 'dart:ui' as ui;

import 'xatie_card.dart';
import 'xatie_layout.dart';

/// 席帖链路里所有失败原因的稳定枚举；界面只拿它对应的中文文案。
enum XatieFailureCode {
  photoInvalidPath,
  photoOutsidePhotos,
  photoMissing,
  photoEmpty,
  photoDecode,
  photoSource,
  fontUnavailable,
  renderFailed,
  encodeFailed,
  invalidImage,
  tempWriteFailed,
  saveBusy,
  saveUnsupported,
  saveBadArgs,
  saveWriteFailed,
  saveUnavailable,
  saveFailed,
  shareBusy,
  shareBadArgs,
  shareUnavailable,
  shareFailed,
  platformUnavailable,
  unknownMethod,
}

/// 失败只带稳定错误码和一句给人看的中文；不携带原始异常、路径或记录内容。
class XatieFailure {
  const XatieFailure(this.code);

  final XatieFailureCode code;

  String get message {
    switch (code) {
      case XatieFailureCode.photoInvalidPath:
      case XatieFailureCode.photoOutsidePhotos:
      case XatieFailureCode.photoMissing:
      case XatieFailureCode.photoEmpty:
      case XatieFailureCode.photoDecode:
        return '这张照片读不出来了';
      case XatieFailureCode.photoSource:
        return '这张照片没读出来，请重试';
      case XatieFailureCode.fontUnavailable:
        return '字体没加载出来，请重试';
      case XatieFailureCode.renderFailed:
      case XatieFailureCode.encodeFailed:
        return '这张席帖没画出来，请重试';
      case XatieFailureCode.invalidImage:
      case XatieFailureCode.saveBadArgs:
      case XatieFailureCode.shareBadArgs:
        return '这张席帖出了点问题，请重试';
      case XatieFailureCode.tempWriteFailed:
        return '手机存储暂时写不进去，请再试一次';
      case XatieFailureCode.saveBusy:
        return '正在存上一张，稍等一下';
      case XatieFailureCode.saveUnsupported:
        return '当前安卓版本暂不支持直接存图';
      case XatieFailureCode.saveWriteFailed:
      case XatieFailureCode.saveUnavailable:
      case XatieFailureCode.saveFailed:
        return '没能存进相册，请再试一次';
      case XatieFailureCode.shareBusy:
        return '正在分享上一张，稍等一下';
      case XatieFailureCode.shareUnavailable:
      case XatieFailureCode.shareFailed:
        return '系统分享没能打开，请再试一次';
      case XatieFailureCode.platformUnavailable:
      case XatieFailureCode.unknownMethod:
        return '这个功能现在用不了，请再试一次';
    }
  }
}

/// 读图结果：拿到已解码的图，或明确不可用。图片归调用方释放。
sealed class XatiePhotoResult {
  const XatiePhotoResult();

  const factory XatiePhotoResult.ready(ui.Image image) = XatiePhotoReady;
  const factory XatiePhotoResult.absent(XatieFailure failure) = XatiePhotoAbsent;
}

final class XatiePhotoReady extends XatiePhotoResult {
  const XatiePhotoReady(this.image);

  final ui.Image image;
}

final class XatiePhotoAbsent extends XatiePhotoResult {
  const XatiePhotoAbsent(this.failure);

  final XatieFailure failure;
}

/// 出卡结果：整张 PNG 已画好，或明确失败可重试。
sealed class XatiePrepareResult {
  const XatiePrepareResult();
}

final class XatiePrepared extends XatiePrepareResult {
  const XatiePrepared({
    required this.data,
    required this.pngBytes,
    required this.layout,
  });

  final XatieCardData data;
  final Uint8List pngBytes;
  final XatieLayout layout;
}

final class XatiePrepareFailed extends XatiePrepareResult {
  const XatiePrepareFailed(this.failure);

  final XatieFailure failure;
}

final class XatieRenderSuccess {
  const XatieRenderSuccess(this.pngBytes);

  final Uint8List pngBytes;
}

sealed class XatieRenderOutcome {
  const XatieRenderOutcome();
}

final class XatieRendered extends XatieRenderOutcome {
  const XatieRendered(this.pngBytes);

  final Uint8List pngBytes;
}

final class XatieRenderFailed extends XatieRenderOutcome {
  const XatieRenderFailed(this.failure);

  final XatieFailure failure;
}

/// 存图结果：成功带相册里的显示名；失败带中文原因。
sealed class XatieSaveOutcome {
  const XatieSaveOutcome();
}

final class XatieSaveSuccess extends XatieSaveOutcome {
  const XatieSaveSuccess({required this.displayName});

  final String displayName;
}

final class XatieSaveFailed extends XatieSaveOutcome {
  const XatieSaveFailed(this.failure);

  final XatieFailure failure;
}

/// 分享结果：成功、用户取消、失败三态分开；取消不算失败。
sealed class XatieShareOutcome {
  const XatieShareOutcome();
}

final class XatieShareSucceeded extends XatieShareOutcome {
  const XatieShareSucceeded();
}

final class XatieShareCancelled extends XatieShareOutcome {
  const XatieShareCancelled();
}

final class XatieShareFailed extends XatieShareOutcome {
  const XatieShareFailed(this.failure);

  final XatieFailure failure;
}

/// 原生通道的存图回执。
sealed class XatiePlatformSaveResult {
  const XatiePlatformSaveResult();
}

final class XatiePlatformSaveSuccess extends XatiePlatformSaveResult {
  const XatiePlatformSaveSuccess(this.displayName);

  final String? displayName;
}

final class XatiePlatformSaveFailure extends XatiePlatformSaveResult {
  const XatiePlatformSaveFailure(this.failure);

  final XatieFailure failure;
}

/// 原生通道的分享回执。
sealed class XatiePlatformShareResult {
  const XatiePlatformShareResult();
}

final class XatiePlatformShared extends XatiePlatformShareResult {
  const XatiePlatformShared();
}

final class XatiePlatformShareCancelled extends XatiePlatformShareResult {
  const XatiePlatformShareCancelled();
}

final class XatiePlatformShareFailure extends XatiePlatformShareResult {
  const XatiePlatformShareFailure(this.failure);

  final XatieFailure failure;
}
