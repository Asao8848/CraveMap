import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'xatie_card.dart';
import 'xatie_layout.dart';
import 'xatie_result.dart';
import 'xatie_tokens.dart';

/// 把已算好的版式和可选照片画成整张 PNG 字节。
abstract interface class XatieRenderer {
  Future<XatieRenderOutcome> render({
    required XatieCardData data,
    required XatieLayout layout,
    ui.Image? photo,
  });
}

/// 1080×1440 固定画布渲染器；不读系统字体、时间、随机数或外部图片。
class XatieCanvasRenderer implements XatieRenderer {
  const XatieCanvasRenderer();

  static const double _w = XatieTokens.canvasWidth;
  static const double _h = XatieTokens.canvasHeight;

  @override
  Future<XatieRenderOutcome> render({
    required XatieCardData data,
    required XatieLayout layout,
    ui.Image? photo,
  }) async {
    if (data.variant != layout.variant) {
      return const XatieRenderFailed(
        XatieFailure(XatieFailureCode.renderFailed),
      );
    }
    if (data.variant != XatieVariant.noPhoto) {
      if (photo == null ||
          photo.width <= 0 ||
          photo.height <= 0 ||
          layout.heroRect == null) {
        return const XatieRenderFailed(
          XatieFailure(XatieFailureCode.renderFailed),
        );
      }
    }

    ui.Picture? picture;
    ui.Image? rendered;
    try {
      final grain = await _XatiePaperGrain.instance();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        const Rect.fromLTWH(0, 0, _w, _h),
      );
      _paintPaper(canvas);
      if (data.variant == XatieVariant.noPhoto) {
        _paintNoPhotoOrnaments(canvas);
      } else {
        _paintHero(canvas, layout, photo!);
      }
      _paintRules(canvas, layout);
      _paintFooterBadge(canvas, layout.footer);
      _paintTextRuns(canvas, layout);
      _paintVerticalCells(canvas, layout);
      final seal = layout.seal;
      if (seal != null) _paintSeal(canvas, seal);
      _paintGrain(canvas, grain);

      picture = recorder.endRecording();
      rendered = await picture.toImage(_w.toInt(), _h.toInt());
      final byteData = await rendered.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) {
        return const XatieRenderFailed(
          XatieFailure(XatieFailureCode.encodeFailed),
        );
      }
      final bytes = Uint8List.fromList(
        byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
      );
      if (bytes.isEmpty) {
        return const XatieRenderFailed(
          XatieFailure(XatieFailureCode.encodeFailed),
        );
      }
      return XatieRendered(bytes);
    } catch (_) {
      return const XatieRenderFailed(
        XatieFailure(XatieFailureCode.renderFailed),
      );
    } finally {
      rendered?.dispose();
      picture?.dispose();
    }
  }

  static void _paintPaper(Canvas canvas) {
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        const Offset(0, _h),
        const <Color>[
          XatieColors.paperStart,
          XatieColors.paperMid,
          XatieColors.paperEnd,
        ],
        const <double>[0, .55, 1],
      );
    canvas.drawRect(const Rect.fromLTWH(0, 0, _w, _h), paint);
  }

  static void _paintGrain(Canvas canvas, ui.Image grain) {
    final paint = Paint()
      ..blendMode = BlendMode.multiply
      ..color = const Color.fromARGB(28, 255, 255, 255)
      ..filterQuality = FilterQuality.none
      ..isAntiAlias = false;
    canvas.drawImageRect(
      grain,
      Rect.fromLTWH(0, 0, grain.width.toDouble(), grain.height.toDouble()),
      const Rect.fromLTWH(0, 0, _w, _h),
      paint,
    );
  }

  static void _paintNoPhotoOrnaments(Canvas canvas) {
    // 暖色月晕：直径 610，圆心在左上角 (36%, 32%)。
    const glowLeft =
        _w + XatieGeometry.bGlowOverhangRight - XatieGeometry.bGlowDiameter;
    final glowCenter = Offset(
      glowLeft + XatieGeometry.bGlowDiameter * XatieGeometry.bGlowCenterX,
      XatieGeometry.bGlowTop +
          XatieGeometry.bGlowDiameter * XatieGeometry.bGlowCenterY,
    );
    final glowRadius =
        XatieGeometry.bGlowDiameter * XatieGeometry.bGlowRadiusFactor;
    final glowRect = Rect.fromCircle(
      center: glowCenter,
      radius: XatieGeometry.bGlowDiameter / 2,
    );
    final glowPaint = Paint()
      ..shader = ui.Gradient.radial(
        glowCenter,
        glowRadius,
        <Color>[
          XatieColors.warmGlow.withValues(alpha: .22),
          XatieColors.warmGlow.withValues(alpha: .07),
          XatieColors.warmGlow.withValues(alpha: 0),
        ],
        const <double>[0, .58, .70],
      );
    canvas
      ..save()
      ..clipPath(Path()..addOval(glowRect))
      ..drawRect(glowRect, glowPaint)
      ..restore();

    // 细圆环：直径 190、描边 2，描边落在外径以内。
    final ringRect = Rect.fromLTWH(
      _w - XatieGeometry.bRingRight - XatieGeometry.bRingDiameter,
      XatieGeometry.bRingTop,
      XatieGeometry.bRingDiameter,
      XatieGeometry.bRingDiameter,
    ).deflate(XatieGeometry.bRingStroke / 2);
    canvas.drawOval(
      ringRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = XatieGeometry.bRingStroke
        ..color = XatieColors.ringOlive,
    );

    // 直角双框；CSS 的 border 向内画，因此描边中心线内移半个线宽。
    final outer = const Rect.fromLTWH(0, 0, _w, _h).deflate(
      XatieGeometry.bFrameOuterInset + XatieGeometry.bFrameOuterWidth / 2,
    );
    canvas.drawRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = XatieGeometry.bFrameOuterWidth
        ..color = XatieColors.frameOuter,
    );
    final inner = const Rect.fromLTWH(0, 0, _w, _h).deflate(
      XatieGeometry.bFrameInnerInset + XatieGeometry.bFrameInnerWidth / 2,
    );
    canvas.drawRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = XatieGeometry.bFrameInnerWidth
        ..color = XatieColors.frameInner,
    );
  }

  static void _paintHero(
    Canvas canvas,
    XatieLayout layout,
    ui.Image photo,
  ) {
    final hero = layout.heroRect!;
    final iw = photo.width.toDouble();
    final ih = photo.height.toDouble();
    final scale = math.max(hero.width / iw, hero.height / ih);
    final drawnWidth = iw * scale;
    final drawnHeight = ih * scale;
    final dx = hero.left + (hero.width - drawnWidth) * layout.focusX;
    final dy = hero.top + (hero.height - drawnHeight) * layout.focusY;

    canvas
      ..save()
      ..clipRect(hero)
      ..drawImageRect(
        photo,
        Rect.fromLTWH(0, 0, iw, ih),
        Rect.fromLTWH(dx, dy, drawnWidth, drawnHeight),
        Paint()..filterQuality = FilterQuality.high,
      );
    final shadePaint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(hero.left, hero.top),
        Offset(hero.left, hero.bottom),
        <Color>[
          XatieColors.heroShade.withValues(alpha: .10),
          XatieColors.heroShadeClear,
          XatieColors.heroShadeClear,
          XatieColors.heroShade.withValues(alpha: .22),
        ],
        const <double>[0, .22, .68, 1],
      );
    canvas
      ..drawRect(hero, shadePaint)
      ..restore();
  }

  static void _paintRules(Canvas canvas, XatieLayout layout) {
    final titleRule = layout.titleRule;
    if (titleRule != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          titleRule,
          const Radius.circular(XatieGeometry.ruleRadius),
        ),
        Paint()..color = XatieColors.accent,
      );
    }
    final kickerRule = layout.kickerRule;
    if (kickerRule != null) {
      canvas.drawRect(
        kickerRule,
        Paint()..color = XatieColors.fineRule,
      );
    }
  }

  static void _paintFooterBadge(Canvas canvas, XatieFooterLayout footer) {
    final rect = footer.miniRect;
    final radius = Radius.circular(
      math.min(XatieGeometry.miniRadius, footer.miniSize / 2),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, radius),
      Paint()..color = XatieColors.footerRed,
    );
    final ringRect = rect.deflate(2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(ringRect, Radius.circular(radius.x - 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = XatieColors.footerRing,
    );
  }

  static void _paintTextRuns(Canvas canvas, XatieLayout layout) {
    for (final run in layout.textRuns) {
      _paintText(canvas, run.text, run.style, run.left, run.top);
    }
  }

  static void _paintVerticalCells(Canvas canvas, XatieLayout layout) {
    for (final cell in layout.verticalCells) {
      _paintText(canvas, cell.glyph, cell.style, cell.glyphLeft, cell.top);
    }
  }

  static void _paintText(
    Canvas canvas,
    String text,
    TextStyle style,
    double left,
    double top,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
    )..layout();
    painter.paint(canvas, Offset(left, top));
    painter.dispose();
  }

  static void _paintSeal(Canvas canvas, XatieSealLayout seal) {
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: seal.width,
      height: seal.height,
    );
    final radius = math.min(
      XatieGeometry.sealRadius,
      math.min(seal.width, seal.height) / 2,
    );
    canvas
      ..save()
      ..translate(seal.center.dx, seal.center.dy)
      ..rotate(seal.rotationDeg * math.pi / 180);

    final shadowRect = rect.shift(
      const Offset(0, XatieTypeQuotas.sealShadowOffsetY),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(shadowRect, Radius.circular(radius)),
      Paint()
        ..color = XatieColors.stampShadow
        ..maskFilter = const MaskFilter.blur(
          BlurStyle.normal,
          XatieTypeQuotas.sealShadowBlur / 2,
        ),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()..color = seal.fillColor,
    );

    final rimRect = rect.deflate(XatieTypeQuotas.sealRimInset);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rimRect,
        Radius.circular(
          math.max(0, radius - XatieTypeQuotas.sealRimInset),
        ),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = XatieTypeQuotas.sealRimStroke
        ..color = XatieColors.stampRim,
    );

    final inner = rect.deflate(
      XatieTypeQuotas.sealInnerInset + XatieTypeQuotas.sealInnerStroke / 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        inner,
        Radius.circular(
          math.max(
            0,
            XatieTypeQuotas.sealInnerRadius -
                XatieTypeQuotas.sealInnerStroke / 2,
          ),
        ),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = XatieTypeQuotas.sealInnerStroke
        ..color = seal.innerBorderColor,
    );

    final originX = -seal.width / 2;
    final originY = -seal.height / 2;
    for (final glyph in seal.glyphs) {
      _paintText(
        canvas,
        glyph.text,
        glyph.style,
        originX + glyph.left,
        originY + glyph.top,
      );
    }
    canvas.restore();
  }
}

/// 固定纸纹：固定种子的 xorshift32，同进程缓存、跨进程同字节生成。
abstract final class _XatiePaperGrain {
  static const int _width = 1080;
  static const int _height = 1440;
  static Future<ui.Image>? _pending;

  static Future<ui.Image> instance() {
    final existing = _pending;
    if (existing != null) return existing;
    final future = _create();
    _pending = future;
    return future;
  }

  static Future<ui.Image> _create() async {
    try {
      final pixels = Uint8List(_width * _height * 4);
      var state = 0x1F3D5B79;
      int next() {
        state ^= (state << 13) & 0xFFFFFFFF;
        state ^= state >> 17;
        state ^= (state << 5) & 0xFFFFFFFF;
        state &= 0xFFFFFFFF;
        return state;
      }

      // 纸面底色取 grainLight，逐像素做细颗粒压暗，alpha 始终不透明。
      var offset = 0;
      for (var y = 0; y < _height; y++) {
        for (var x = 0; x < _width; x++) {
          final d = next() % 15;
          pixels[offset++] = 255 - d;
          pixels[offset++] = 247 - d;
          pixels[offset++] = 232 - d;
          pixels[offset++] = 255;
        }
      }

      const darkR = 74;
      const darkG = 52;
      const darkB = 32;
      void blend(int x, int y, double strength) {
        if (x < 0 || x >= _width || y < 0 || y >= _height) return;
        final i = (y * _width + x) * 4;
        pixels[i] = (pixels[i] + (darkR - pixels[i]) * strength).round();
        pixels[i + 1] =
            (pixels[i + 1] + (darkG - pixels[i + 1]) * strength).round();
        pixels[i + 2] =
            (pixels[i + 2] + (darkB - pixels[i + 2]) * strength).round();
      }

      // 细纤维：以短横向/斜向暗纹为主，少量竖向；位置和强度全部来自固定序列。
      for (var f = 0; f < 9000; f++) {
        final startX = next() % _width;
        final startY = next() % _height;
        final length = 3 + next() % 11;
        final slope = next() % 5;
        final strength = .05 + (next() % 20) / 100;
        final dx = slope == 4 ? 0 : 1;
        final dy = slope == 2 ? 1 : (slope == 3 ? -1 : (slope == 4 ? 1 : 0));
        for (var step = 0; step < length; step++) {
          final fade = 1 - (step / length) * .35;
          blend(
            startX + dx * step,
            startY + dy * step,
            strength * fade,
          );
        }
      }
      // 稀疏深色纸屑，避免纹理只有方向性而没有颗粒。
      for (var s = 0; s < 4200; s++) {
        blend(
          next() % _width,
          next() % _height,
          .06 + (next() % 18) / 100,
        );
      }

      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        pixels,
        _width,
        _height,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      return await completer.future;
    } catch (_) {
      _pending = null;
      rethrow;
    }
  }
}
