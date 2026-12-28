import 'dart:ui' as ui;

import '../data/models.dart';
import 'xatie_card.dart';
import 'xatie_fonts.dart';
import 'xatie_gallery.dart';
import 'xatie_layout.dart';
import 'xatie_painter.dart';
import 'xatie_photo.dart';
import 'xatie_platform.dart';
import 'xatie_result.dart';

/// 席帖从选图到成品的编排；PNG 字节产出后预览、存图、分享共用同一份。
class XatieService {
  XatieService({
    XatiePlatform? platform,
    XatiePhotoSource? photoSource,
    XatieRenderer? renderer,
    XatieGallerySaver? saver,
    XatieSharer? sharer,
    XatieTempRootProvider? tempRootProvider,
    DateTime Function()? clock,
  })  : _photoSource = photoSource ?? const XatieEmptyPhotoSource(),
        _renderer = renderer ?? const XatieCanvasRenderer(),
        _saver = saver ??
            XatieGallerySaver(
              platform: platform,
              tempRootProvider: tempRootProvider,
            ),
        _sharer = sharer ??
            XatieSharer(
              platform: platform,
              tempRootProvider: tempRootProvider,
            ),
        _clock = clock ?? DateTime.now;

  final XatiePhotoSource _photoSource;
  final XatieRenderer _renderer;
  final XatieGallerySaver _saver;
  final XatieSharer _sharer;
  final DateTime Function() _clock;

  Future<XatiePrepareResult> prepare(Shop shop) async {
    try {
      await XatieFonts.ensureLoaded();
    } catch (_) {
      return const XatiePrepareFailed(
        XatieFailure(XatieFailureCode.fontUnavailable),
      );
    }

    final _SelectedPhoto? selected;
    try {
      selected = await _selectPhoto(shop);
    } catch (_) {
      return const XatiePrepareFailed(
        XatieFailure(XatieFailureCode.photoSource),
      );
    }

    final photo = selected?.image;
    try {
      final variant = selected?.variant ?? XatieVariant.noPhoto;
      final data = XatieCardData.fromShop(
        shop,
        variant: variant,
        photoPath: selected?.path,
      );
      final layout = computeXatieLayout(data);
      final XatieRenderOutcome outcome;
      try {
        outcome = await _renderer.render(
          data: data,
          layout: layout,
          photo: photo,
        );
      } catch (_) {
        return const XatiePrepareFailed(
          XatieFailure(XatieFailureCode.renderFailed),
        );
      }
      switch (outcome) {
        case XatieRendered(:final pngBytes):
          return XatiePrepared(
            data: data,
            pngBytes: pngBytes,
            layout: layout,
          );
        case XatieRenderFailed(:final failure):
          return XatiePrepareFailed(failure);
      }
    } catch (_) {
      return const XatiePrepareFailed(
        XatieFailure(XatieFailureCode.renderFailed),
      );
    } finally {
      photo?.dispose();
    }
  }

  Future<_SelectedPhoto?> _selectPhoto(Shop shop) async {
    final tableRef = shop.tablePhotoPath;
    if (tableRef != null && tableRef.trim().isNotEmpty) {
      final result = await _loadSafely(tableRef);
      if (result is XatiePhotoReady) {
        return _SelectedPhoto(
          XatieVariant.tablePhoto,
          tableRef.trim(),
          result.image,
        );
      }
    }
    for (final dish in shop.dishes) {
      final ref = dish.photoPath;
      if (ref == null || ref.trim().isEmpty) continue;
      final result = await _loadSafely(ref);
      if (result is XatiePhotoReady) {
        return _SelectedPhoto(
          XatieVariant.dishPhoto,
          ref.trim(),
          result.image,
        );
      }
    }
    return null;
  }

  /// 单张照片读取失败只按这张不可读处理，继续按优先级找下一张，不拖垮整次出帖。
  Future<XatiePhotoResult> _loadSafely(String ref) async {
    try {
      return await _photoSource.load(ref);
    } catch (_) {
      return const XatiePhotoResult.absent(
        XatieFailure(XatieFailureCode.photoDecode),
      );
    }
  }

  Future<XatieSaveOutcome> save(XatiePrepared prepared) async {
    final displayName = formatXatieFileName(_clock());
    try {
      return await _saver.save(prepared.pngBytes, displayName: displayName);
    } catch (_) {
      return const XatieSaveFailed(
        XatieFailure(XatieFailureCode.saveFailed),
      );
    }
  }

  Future<XatieShareOutcome> share(XatiePrepared prepared) async {
    final displayName = formatXatieFileName(_clock());
    try {
      return await _sharer.share(
        prepared.pngBytes,
        displayName: displayName,
      );
    } catch (_) {
      return const XatieShareFailed(
        XatieFailure(XatieFailureCode.shareFailed),
      );
    }
  }
}

class _SelectedPhoto {
  const _SelectedPhoto(this.variant, this.path, this.image);

  final XatieVariant variant;
  final String path;
  final ui.Image image;
}

/// 相册显示名/分享副本名：`席帖-yyyyMMdd-HHmmss.png`。
String formatXatieFileName(DateTime moment) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '席帖-${moment.year.toString().padLeft(4, '0')}'
      '${two(moment.month)}${two(moment.day)}-'
      '${two(moment.hour)}${two(moment.minute)}${two(moment.second)}.png';
}
