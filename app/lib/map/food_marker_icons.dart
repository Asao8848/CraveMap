import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// 店标记是一枚「小碗热气」美食签：上半是暖橙圆徽章和店名，
/// 下面留一个小尖角指向店铺坐标。它比默认蓝水滴更像这家店自己的标记。
///
/// 尺寸都用逻辑像素写，真正出图时再乘设备像素比；高德原生层拿到的是
/// PNG 的物理像素，所以这里必须按屏幕密度出图，不能只画一张一倍的图。
abstract final class FoodMarkerArt {
  static const double _shopFramePad = 8;
  static const double _shopTop = 4;
  static const double _shopPillHeight = 46;
  static const double _shopTailHeight = 8.5;
  static const double _shopBadgeSize = 34;
  static const double _shopSideInset = 6;
  static const double _shopGap = 8;
  static const double _shopRightInset = 16;
  static const double _shopFontSize = 16.5;
  static const double _shopMaxTextWidth = 148;
  static const double _shopCanvasHeight = 61;

  static const double _meCenterY = 26;
  static const double _meLabelHeight = 22;
  static const double _meLabelTop = 52.5;
  static const double _meCanvasHeight = 76;

  static const Color _ink = Color(0xFF3E2C23);
  static const Color _paper = Color(0xFFFFFCF6);
  static const Color _terracottaLine = Color(0xFFE1B493);
  static const Color _teal = Color(0xFF177C84);
  static const Color _tealDeep = Color(0xFF10636E);

  /// 生成一枚店铺标记。返回直接可供原生层解码的 PNG 字节。
  static Future<Uint8List> shop(String rawName, {required double pixelRatio}) {
    final name = rawName.trim().isEmpty ? '没起名的小店' : rawName.trim();
    final ratio = pixelRatio.isFinite && pixelRatio > 0 ? pixelRatio : 1.0;
    final labelPainter = TextPainter(
      text: TextSpan(
        text: name,
        style: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: _shopFontSize,
          fontWeight: FontWeight.w600,
          height: 1.12,
          letterSpacing: 0.15,
          color: _ink,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: _shopMaxTextWidth);

    final pillWidth =
        _shopSideInset +
        _shopBadgeSize +
        _shopGap +
        labelPainter.width +
        _shopRightInset;
    final logicalWidth = pillWidth + _shopFramePad * 2;
    final physicalWidth = (logicalWidth * ratio).ceil();
    final physicalHeight = (_shopCanvasHeight * ratio).ceil();

    return _rasterize(physicalWidth, physicalHeight, ratio, (ui.Canvas canvas) {
      final pillLeft = _shopFramePad;
      final pillTop = _shopTop;
      final pillRect = Rect.fromLTWH(
        pillLeft,
        pillTop,
        pillWidth,
        _shopPillHeight,
      );
      final pill = RRect.fromRectAndRadius(
        pillRect,
        const Radius.circular(_shopPillHeight / 2),
      );
      final centerX = logicalWidth / 2;
      final pillBottom = pillTop + _shopPillHeight;

      // 很轻的暖棕软影，让标签从浅色底图上浮起来，又不发黑。
      for (final layer in const <(double, double, double)>[
        (3.2, 3.4, 0.045),
        (2.1, 2.7, 0.055),
        (1.1, 2.1, 0.065),
      ]) {
        canvas.drawRRect(
          pill.shift(Offset(0, layer.$2)).inflate(layer.$1),
          Paint()..color = _ink.withValues(alpha: layer.$3),
        );
      }

      // 小尖角先画，胶囊盖住接缝，整体像一张指向锅里的小食签。
      final tail = ui.Path()
        ..moveTo(centerX - 6.8, pillBottom - 1.5)
        ..lineTo(centerX - 0.9, pillBottom + _shopTailHeight - 1.2)
        ..quadraticBezierTo(
          centerX,
          pillBottom + _shopTailHeight + 0.5,
          centerX + 0.9,
          pillBottom + _shopTailHeight - 1.2,
        )
        ..lineTo(centerX + 6.8, pillBottom - 1.5)
        ..close();
      canvas.drawPath(tail, Paint()..color = _paper);
      canvas.drawPath(
        tail,
        Paint()
          ..color = _terracottaLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..strokeJoin = StrokeJoin.round,
      );

      canvas.drawRRect(pill, Paint()..color = _paper);
      canvas.drawRRect(
        pill,
        Paint()
          ..color = _terracottaLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35,
      );

      final badgeCenter = Offset(
        pillLeft + _shopSideInset + _shopBadgeSize / 2,
        pillTop + _shopPillHeight / 2,
      );
      final badgeRect = Rect.fromCircle(
        center: badgeCenter,
        radius: _shopBadgeSize / 2 + 1.8,
      );
      canvas.drawOval(
        badgeRect.shift(const Offset(0, 1.3)),
        Paint()..color = const Color(0x2AD97848),
      );
      final badgePaint = Paint()
        ..shader = ui.Gradient.linear(
          badgeCenter + const Offset(-10, -13),
          badgeCenter + const Offset(11, 14),
          const <Color>[Color(0xFFF3A169), Color(0xFFD96E3E)],
        );
      canvas.drawCircle(badgeCenter, _shopBadgeSize / 2, badgePaint);
      _paintSteamingBowl(canvas, badgeCenter);

      labelPainter.paint(
        canvas,
        Offset(
          pillLeft + _shopSideInset + _shopBadgeSize + _shopGap,
          pillTop + (_shopPillHeight - labelPainter.height) / 2,
        ),
      );
      labelPainter.dispose();
    });
  }

  /// 生成「我的位置」：青绿色定位圆点与外圈光晕，和暖橙的美食签分开。
  static Future<Uint8List> myLocation({required double pixelRatio}) {
    final ratio = pixelRatio.isFinite && pixelRatio > 0 ? pixelRatio : 1.0;
    final labelPainter = TextPainter(
      text: const TextSpan(
        text: '我的位置',
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          height: 1.05,
          letterSpacing: 0.2,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final labelWidth = labelPainter.width + 22;
    final logicalWidth = labelWidth < 82 ? 82.0 : labelWidth + 12;
    final physicalWidth = (logicalWidth * ratio).ceil();
    final physicalHeight = (_meCanvasHeight * ratio).ceil();

    return _rasterize(physicalWidth, physicalHeight, ratio, (ui.Canvas canvas) {
      final centerX = logicalWidth / 2;
      const centerY = _meCenterY;
      final center = Offset(centerX, centerY);

      // 柔和定位光晕：只铺很淡的青，不盖住周围的店名和路名。
      canvas.drawCircle(
        center,
        25.5,
        Paint()
          ..shader = ui.Gradient.radial(
            center,
            25.5,
            const <Color>[
              Color(0x4A16858D),
              Color(0x2116858D),
              Color(0x0016858D),
            ],
            const <double>[0.0, 0.56, 1.0],
          ),
      );
      canvas.drawCircle(
        center,
        20.2,
        Paint()
          ..color = _teal.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );

      // 白色托盘 + 青绿实心点 + 中间一点白，像地图上的定位准星。
      for (final layer in const <(double, double, double)>[
        (2.1, 2.2, 0.055),
        (1.1, 1.8, 0.075),
      ]) {
        canvas.drawCircle(
          center + Offset(0, layer.$2),
          14.5 + layer.$1,
          Paint()..color = _ink.withValues(alpha: layer.$3),
        );
      }
      canvas.drawCircle(center, 14.5, Paint()..color = Colors.white);
      canvas.drawCircle(
        center,
        10.0,
        Paint()
          ..shader = ui.Gradient.linear(
            center + const Offset(-6, -7),
            center + const Offset(7, 8),
            const <Color>[Color(0xFF39B8B1), _tealDeep],
          ),
      );
      canvas.drawCircle(
        center,
        2.8,
        Paint()..color = Colors.white.withValues(alpha: 0.96),
      );

      final labelRect = Rect.fromLTWH(
        centerX - labelWidth / 2,
        _meLabelTop,
        labelWidth,
        _meLabelHeight,
      );
      final labelRRect = RRect.fromRectAndRadius(
        labelRect,
        const Radius.circular(_meLabelHeight / 2),
      );
      for (final layer in const <(double, double)>[(1.4, 1.8), (0.6, 1.3)]) {
        canvas.drawRRect(
          labelRRect.shift(Offset(0, layer.$2)).inflate(layer.$1),
          Paint()..color = const Color(0x2A0E4E57),
        );
      }
      canvas.drawRRect(labelRRect, Paint()..color = _teal);
      labelPainter.paint(
        canvas,
        Offset(
          centerX - labelPainter.width / 2,
          _meLabelTop + (_meLabelHeight - labelPainter.height) / 2,
        ),
      );
      labelPainter.dispose();
    });
  }

  /// 暖橙圆徽章里的白色小饭碗和三缕热气。
  static void _paintSteamingBowl(ui.Canvas canvas, Offset center) {
    final bx = center.dx;
    final by = center.dy;
    final white = Paint()..color = const Color(0xFFFFFBF3);
    final bowl = ui.Path()
      ..moveTo(bx - 9.4, by + 0.9)
      ..lineTo(bx + 9.4, by + 0.9)
      ..cubicTo(bx + 9.1, by + 7.4, bx + 4.2, by + 11.1, bx, by + 11.1)
      ..cubicTo(bx - 4.2, by + 11.1, bx - 9.1, by + 7.4, bx - 9.4, by + 0.9)
      ..close();
    canvas.drawPath(bowl, white);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(bx, by + 11.6), width: 6.4, height: 1.8),
        const Radius.circular(1),
      ),
      white,
    );
    final steam = Paint()
      ..color = const Color(0xFFFFFBF3)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round;
    final left = ui.Path()
      ..moveTo(bx - 5.2, by - 1.7)
      ..cubicTo(bx - 7.6, by - 4.3, bx - 3.1, by - 5.6, bx - 4.8, by - 8.8);
    final middle = ui.Path()
      ..moveTo(bx - 0.2, by - 1.7)
      ..cubicTo(bx - 2.4, by - 4.7, bx + 1.9, by - 5.8, bx + 0.0, by - 10.2);
    final right = ui.Path()
      ..moveTo(bx + 4.8, by - 1.7)
      ..cubicTo(bx + 2.7, by - 4.4, bx + 7.1, by - 5.8, bx + 5.1, by - 8.8);
    canvas
      ..drawPath(left, steam)
      ..drawPath(middle, steam)
      ..drawPath(right, steam);
  }

  static Future<Uint8List> _rasterize(
    int width,
    int height,
    double ratio,
    void Function(ui.Canvas canvas) paint,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );
    canvas.scale(ratio);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('地图标记出图失败');
      }
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}
