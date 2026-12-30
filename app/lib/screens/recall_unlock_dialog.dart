import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../core/recall_motion.dart';
import '../core/recall_palette.dart';
import '../core/theme.dart';

/// 满十家解锁弹窗：十印成册。五条文案沿用旧锁，装饰全部走绘制。
class RecallUnlockDialog extends StatefulWidget {
  const RecallUnlockDialog({
    super.key,
    required this.motion,
  });

  final RecallMotion motion;

  @override
  State<RecallUnlockDialog> createState() => _RecallUnlockDialogState();
}

class _RecallUnlockDialogState extends State<RecallUnlockDialog>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  late final DateTime _startedAt;
  bool _ready = false;
  bool _finished = false;

  int get _totalMs => widget.motion.unlockDuration.inMilliseconds;
  int get _readyMs => widget.motion.unlockReadyAt.inMilliseconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startedAt = DateTime.now();
    final total = widget.motion.enabled && _totalMs > 0 ? _totalMs : 0;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total),
    );
    if (total == 0) {
      _controller.value = 1;
      _finished = true;
      _ready = true;
    } else {
      _controller.addListener(_onTick);
      _controller.forward(from: 0);
    }
  }

  void _onTick() {
    final elapsed = _controller.value * _totalMs;
    final ready = !widget.motion.enabled || elapsed >= _readyMs;
    if (ready != _ready && mounted) {
      setState(() => _ready = ready);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!widget.motion.enabled || _totalMs <= 0 || _finished) return;
    final wall = DateTime.now().difference(_startedAt).inMilliseconds;
    if (wall >= _totalMs) {
      _fastForward();
    } else if (wall > 0) {
      _controller.value = (wall / _totalMs).clamp(0.0, 1.0);
    }
  }

  void _fastForward() {
    if (_finished) return;
    _controller.value = 1;
    _finished = true;
    _ready = true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_onTick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _totalMs > 0 ? _totalMs : 1120;
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? _) {
        final elapsed = _controller.value * total;
        final card = _seg(elapsed, 40, 300, Curves.easeOutCubic);
        final scrim = _seg(elapsed, 0, 220, Curves.easeOut);
        final kicker = _seg(elapsed, 260, 500, Curves.easeOutCubic);
        final title = _seg(elapsed, 310, 590, Curves.easeOutCubic);
        final body = _seg(elapsed, 380, 640, Curves.easeOutCubic);
        final guide = _seg(elapsed, 760, 920, Curves.easeOutCubic);
        final actions = _seg(elapsed, 880, 1060, Curves.easeOutCubic);

        final Widget dialog = AlertDialog(
          key: const ValueKey<String>('recall-unlock-dialog'),
          backgroundColor: RecallPalette.dialogMid,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(32),
          ),
          contentPadding: EdgeInsets.zero,
          actionsPadding: EdgeInsets.zero,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          content: Container(
            width: 320,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  RecallPalette.dialogTop,
                  RecallPalette.dialogMid,
                  RecallPalette.dialogBottom,
                ],
                stops: <double>[0, 0.56, 1],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const SizedBox(height: 8),
                Center(
                  child: SizedBox(
                    width: 184,
                    height: 176,
                    child: CustomPaint(
                      painter: _SealBadgePainter(elapsed: elapsed),
                    ),
                  ),
                ),
                Opacity(
                  opacity: kicker,
                  child: SizedBox(
                    height: 22,
                    child: CustomPaint(
                      painter: _KickerPainter(
                        text: '十家，攒满了',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Opacity(
                  opacity: title,
                  child: Transform.translate(
                    offset: Offset(0, 10 * (1 - title)),
                    child: Text(
                      '回味，开了',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: kDisplayFont,
                        fontSize: 33,
                        height: 1.28,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.8,
                        color: RecallPalette.dialogTitle,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Opacity(
                    opacity: body,
                    child: Transform.translate(
                      offset: Offset(0, 8 * (1 - body)),
                      child: Text(
                        '攒满十家，吃过的那些顿，就能回头翻了。',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: 'NotoSerifSC',
                          fontSize: 14,
                          height: 1.74,
                          color: RecallPalette.dialogBody,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Opacity(
                    opacity: guide,
                    child: Transform.translate(
                      offset: Offset(0, 10 * (1 - guide)),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              RecallPalette.guideTop,
                              RecallPalette.guideBottom,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: RecallPalette.guideBorder,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: <Widget>[
                            const Expanded(
                              child: Text(
                                '以后想翻，去「全部」页右上角，点「回味」。',
                                style: TextStyle(
                                  fontFamily: 'NotoSerifSC',
                                  fontSize: 13,
                                  height: 1.68,
                                  color: RecallPalette.guideInk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 92,
                              height: 52,
                              child: CustomPaint(
                                painter: _MiniHeaderPainter(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: Opacity(
                    opacity: actions,
                    child: Transform.translate(
                      offset: Offset(0, 8 * (1 - actions)),
                      child: Row(
                        children: <Widget>[
                          SizedBox(
                            width: 84,
                            child: TextButton(
                              key: const ValueKey<String>(
                                'recall-unlock-know',
                              ),
                              onPressed: () {
                                if (!_ready) return;
                                Navigator.of(context).pop(false);
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: RecallPalette.knowInk,
                                minimumSize: const Size.fromHeight(50),
                                padding: EdgeInsets.zero,
                                textStyle: const TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w500,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text('知道了'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: <Color>[
                                    RecallPalette.miniTagTop,
                                    RecallPalette.miniTagBottom,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: const <BoxShadow>[
                                  BoxShadow(
                                    color: Color(0x33B5552F),
                                    blurRadius: 14,
                                    offset: Offset(0, 5),
                                  ),
                                ],
                              ),
                              child: FilledButton(
                                key: const ValueKey<String>(
                                  'recall-unlock-go',
                                ),
                                onPressed: () {
                                  if (!_ready) return;
                                  Navigator.of(context).pop(true);
                                },
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  foregroundColor: RecallPalette.goInk,
                                  minimumSize: const Size.fromHeight(50),
                                  padding: EdgeInsets.zero,
                                  textStyle: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: const Text('去翻翻'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final Widget animatedDialog = Opacity(
          opacity: card,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - card)),
            child: Transform.scale(
              scale: 0.94 + 0.06 * card,
              child: dialog,
            ),
          ),
        );

        return SizedBox.expand(
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Positioned.fill(
                child: IgnorePointer(
                  child: ColoredBox(
                    color: RecallPalette.dialogScrim.withValues(
                      alpha: 0.42 * scrim,
                    ),
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _ready ? null : _fastForward,
                child: animatedDialog,
              ),
            ],
          ),
        );
      },
    );
  }
}

double _seg(double elapsed, num start, num end, Curve curve) {
  if (end <= start) return elapsed >= end ? 1 : 0;
  final t = ((elapsed - start) / (end - start)).clamp(0.0, 1.0);
  return curve.transform(t);
}

double _rawSeg(double elapsed, num start, num end) {
  if (end <= start) return elapsed >= end ? 1 : 0;
  return ((elapsed - start) / (end - start)).clamp(0.0, 1.0);
}

class _SealBadgePainter extends CustomPainter {
  _SealBadgePainter({required this.elapsed});

  final double elapsed;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final halo = _seg(elapsed, 560, 980, Curves.easeOutCubic);
    final ripple = _seg(elapsed, 570, 950, Curves.easeOutCubic);
    final big = _seg(
      elapsed,
      560,
      820,
      const Cubic(0.22, 1.32, 0.36, 1),
    );
    final bigOpacity = _rawSeg(elapsed, 560, 740);

    // 暖光：560–980ms，.35 → 1.12 → 1，opacity 0 → 1 → .8。
    if (halo > 0) {
      final double hs;
      if (halo < 0.55) {
        hs = 0.35 + (1.12 - 0.35) * Curves.easeOut.transform(halo / 0.55);
      } else {
        hs = 1.12 - 0.12 * Curves.easeOut.transform((halo - 0.55) / 0.45);
      }
      final double ho;
      if (halo < 0.55) {
        ho = halo / 0.55;
      } else {
        ho = 1.0 - 0.2 * ((halo - 0.55) / 0.45);
      }
      final rect = Rect.fromCircle(center: center, radius: 74 * hs);
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          74 * hs,
          <Color>[
            const Color(0xFFE9995F).withValues(alpha: 0.42 * ho),
            const Color(0xFFE9995F).withValues(alpha: 0.16 * ho),
            const Color(0xFFE9995F).withValues(alpha: 0),
          ],
          <double>[0, 0.55, 1],
        );
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: rect.width * 1.15,
          height: rect.height,
        ),
        paint,
      );
    }

    // 外圈虚线 + 内细环。
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = const Color(0xFFD7B9A2).withValues(alpha: 0.75);
    const dashCount = 44;
    const ringRadius = 78.0;
    for (var i = 0; i < dashCount; i++) {
      final a = i * 2 * math.pi / dashCount;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: ringRadius),
        a,
        0.055,
        false,
        ringPaint,
      );
    }
    canvas.drawCircle(
      center,
      49,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0xFFD7B9A2).withValues(alpha: 0.45),
    );

    // 涟漪：570–950ms，.9 → 2.05，opacity .62 → 0。
    if (ripple > 0 && ripple < 1) {
      final scale = 0.9 + (2.05 - 0.9) * ripple;
      canvas.drawCircle(
        center,
        30 * scale,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = const Color(0xFFE5A06D).withValues(
            alpha: 0.62 * (1 - ripple),
          ),
      );
    }

    // 十印：i 起 30 + i*41，各 160ms，.55 → 1.2 → 1。
    for (var i = 0; i < 10; i++) {
      final start = 30 + i * 41;
      final p = _rawSeg(elapsed, start, start + 160);
      final double scale;
      if (p < 0.6) {
        scale = 0.55 + (1.2 - 0.55) * Curves.easeOutCubic.transform(p / 0.6);
      } else {
        scale = 1.2 - 0.2 * Curves.easeOutCubic.transform((p - 0.6) / 0.4);
      }
      final opacity = 0.35 + 0.65 * Curves.easeOut.transform(p);
      final lit = Curves.easeOut.transform(p);
      final angle = -math.pi / 2 + i * 2 * math.pi / 10;
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * 64;

      final Color bg = Color.lerp(
        RecallPalette.miniSealIdleBg,
        RecallPalette.miniSealLitTop,
        lit,
      )!;
      final Color border = Color.lerp(
        RecallPalette.miniSealIdleBorder,
        RecallPalette.miniSealLitBorder,
        lit,
      )!;
      final Color ink = Color.lerp(
        RecallPalette.miniSealIdleInk,
        RecallPalette.miniSealLitInk,
        lit,
      )!;

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(angle + math.pi / 2);
      canvas.scale(scale);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 26, height: 26),
        const Radius.circular(8),
      );
      canvas.drawRRect(
        rect,
        Paint()..color = bg.withValues(alpha: opacity),
      );
      if (lit > 0.55) {
        canvas.drawRRect(
          rect,
          Paint()
            ..shader = ui.Gradient.linear(
              const Offset(-13, -13),
              const Offset(13, 13),
              <Color>[
                RecallPalette.miniSealLitTop.withValues(alpha: opacity),
                RecallPalette.miniSealLitMid.withValues(alpha: opacity),
                RecallPalette.miniSealLitBottom.withValues(alpha: opacity),
              ],
              const <double>[0, 0.5, 1],
            ),
        );
      }
      canvas.drawRRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = border.withValues(alpha: opacity),
      );
      _drawCenteredText(
        canvas,
        const <String>['一', '二', '三', '四', '五', '六', '七', '八', '九', '十'][i],
        Offset.zero,
        TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 12.5,
          height: 1,
          fontWeight: FontWeight.w600,
          color: ink.withValues(alpha: opacity),
        ),
      );
      canvas.restore();
    }

    // 大印：560–820ms，rotate −16°→−4°，scale 1.55→1，opacity 0→1。
    if (bigOpacity > 0) {
      final angle = (-16 + 12 * big) * math.pi / 180;
      final scale = 1.55 - 0.55 * big;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);
      canvas.scale(scale);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: 78, height: 78),
        const Radius.circular(19),
      );
      canvas.drawRRect(
        rect.shift(const Offset(0, 4)),
        Paint()
          ..color = const Color(0xFF8B3C26).withValues(alpha: 0.22 * bigOpacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
      );
      canvas.drawRRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(-39, -39),
            const Offset(39, 39),
            <Color>[
              RecallPalette.oracleTop.withValues(alpha: bigOpacity),
              RecallPalette.oracleMid.withValues(alpha: bigOpacity),
              RecallPalette.oracleBottom.withValues(alpha: bigOpacity),
            ],
            const <double>[0, 0.5, 1],
          ),
      );
      canvas.drawRRect(
        rect.deflate(5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = const Color(0xFFFFE8D4).withValues(alpha: 0.42 * bigOpacity),
      );
      _drawCenteredText(
        canvas,
        '回',
        const Offset(0, -15),
        TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 28,
          height: 1,
          fontWeight: FontWeight.w600,
          color: const Color(0xFFFFF6EA).withValues(alpha: bigOpacity),
        ),
      );
      _drawCenteredText(
        canvas,
        '味',
        const Offset(0, 16),
        TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 28,
          height: 1,
          fontWeight: FontWeight.w600,
          color: const Color(0xFFFFF6EA).withValues(alpha: bigOpacity),
        ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _SealBadgePainter oldDelegate) =>
      oldDelegate.elapsed != elapsed;
}

class _KickerPainter extends CustomPainter {
  _KickerPainter({required this.text});

  final String text;

  @override
  void paint(Canvas canvas, Size size) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 12.5,
          height: 1.3,
          fontWeight: FontWeight.w600,
          letterSpacing: 3.4,
          color: RecallPalette.dialogKicker,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = (size.width - painter.width) / 2;
    final dy = (size.height - painter.height) / 2;
    painter.paint(canvas, Offset(dx, dy));

    final y = size.height / 2;
    final gap = 12.0;
    final leftEnd = dx - gap;
    if (leftEnd > 16) {
      final paint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(12, y),
          Offset(leftEnd, y),
          <Color>[
            RecallPalette.dialogKicker.withValues(alpha: 0),
            RecallPalette.dialogKicker.withValues(alpha: 0.45),
          ],
        )
        ..strokeWidth = 1;
      canvas.drawLine(Offset(12, y), Offset(leftEnd, y), paint);
    }
    final rightStart = dx + painter.width + gap;
    if (rightStart < size.width - 16) {
      final paint = Paint()
        ..shader = ui.Gradient.linear(
          Offset(rightStart, y),
          Offset(size.width - 12, y),
          <Color>[
            RecallPalette.dialogKicker.withValues(alpha: 0.45),
            RecallPalette.dialogKicker.withValues(alpha: 0),
          ],
        )
        ..strokeWidth = 1;
      canvas.drawLine(
        Offset(rightStart, y),
        Offset(size.width - 12, y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _KickerPainter oldDelegate) =>
      oldDelegate.text != text;
}

class _MiniHeaderPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = RRect.fromRectAndRadius(
      Rect.fromLTWH(0.5, 0.5, w - 1, h - 1),
      const Radius.circular(11),
    );
    canvas.drawRRect(
      r,
      Paint()..color = const Color(0xFFFFFBF6).withValues(alpha: 0.78),
    );
    canvas.drawRRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFFECD8C4),
    );

    // 「我的馋单」小字。
    final tp = TextPainter(
      text: const TextSpan(
        text: '我的馋单',
        style: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 8.5,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: Color(0xFF8A7468),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(7, 7));

    // 齿轮线稿。
    final gx = w - 38.0;
    final gy = 14.0;
    final gear = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFB9A493);
    canvas.drawCircle(Offset(gx, gy), 4.2, gear);
    canvas.drawCircle(Offset(gx, gy), 1.5, gear);
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawLine(
        Offset(gx + math.cos(a) * 4.2, gy + math.sin(a) * 4.2),
        Offset(gx + math.cos(a) * 5.8, gy + math.sin(a) * 5.8),
        gear,
      );
    }

    // 小签「回味」：橘色渐变，白字由 TextPainter 绘制。
    final tagRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(w - 28.0, 27.0, 22.0, 14.0),
      const Radius.circular(5),
    );
    canvas.drawRRect(
      tagRect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(w - 28, 27),
          Offset(w - 6, 41),
          const <Color>[
            RecallPalette.miniTagTop,
            RecallPalette.miniTagBottom,
          ],
        ),
    );
    final tagText = TextPainter(
      text: const TextSpan(
        text: '回味',
        style: TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 7.5,
          height: 1.0,
          fontWeight: FontWeight.w600,
          color: Color(0xFFFFF8EF),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tagText.paint(
      canvas,
      Offset(w - 28 + (22 - tagText.width) / 2, 27 + (14 - tagText.height) / 2),
    );

    // 小签下方指示线。
    canvas.drawLine(
      const Offset(8, 46),
      Offset(w - 30, 46),
      Paint()
        ..strokeWidth = 1
        ..color = const Color(0xFFE8D6C4),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

void _drawCenteredText(
  Canvas canvas,
  String text,
  Offset center,
  TextStyle style,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(
    canvas,
    center - Offset(painter.width / 2, painter.height / 2),
  );
}
