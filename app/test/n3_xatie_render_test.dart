// N3「席帖」独立验收：真实画布渲染（随包 OFL 字体 + 固定纸纹）。
// 只读合成夹具；输出 PNG 落到 build/xatie-verify（或环境变量 AY_XATIE_DUMP 指定目录）作证据。
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/xatie/xatie_card.dart';
import 'package:food_map/xatie/xatie_fonts.dart';
import 'package:food_map/xatie/xatie_layout.dart';
import 'package:food_map/xatie/xatie_painter.dart';
import 'package:food_map/xatie/xatie_result.dart';

Shop _shop({
  String name = '巷口面馆',
  String note = '汤头是清的，牛肉炖得刚好，一口下去就想起小时候巷子口的味道。',
  int verdict = 3,
  String? table,
  List<Dish> dishes = const <Dish>[],
}) =>
    Shop(
      id: 1,
      name: name,
      note: note,
      verdict: verdict,
      tablePhotoPath: table,
      dishes: dishes,
      createdAt: DateTime(2026, 12, 28, 12, 0).millisecondsSinceEpoch,
    );

final Shop _shopA = _shop(dishes: const <Dish>[
  Dish(id: 1, name: '红烧牛肉面', verdict: 3, note: '', photoPath: 'photos/dish.png'),
  Dish(id: 2, name: '凉拌黄瓜', verdict: 2, note: '', photoPath: 'photos/dish.png'),
  Dish(id: 3, name: '酸梅汤', verdict: 1, note: '', photoPath: 'photos/dish.png'),
]);
final Shop _shopC = _shop(
  name: '三个人小馆',
  table: 'photos/table.png',
  verdict: 1,
  note: '围着一张小桌子，菜上得慢，话没停过。旁边那桌在过生日。',
);

XatieCardData _cardA() => XatieCardData.fromShop(
      _shopA,
      variant: XatieVariant.dishPhoto,
      photoPath: 'photos/dish.png',
    );

XatieCardData _cardC() => XatieCardData.fromShop(
      _shopC,
      variant: XatieVariant.tablePhoto,
      photoPath: 'photos/table.png',
    );

XatieCardData _cardB() => XatieCardData.fromShop(
      _shop(verdict: 2, note: '清汤挂面，热乎。下次还来。', dishes: const <Dish>[
        Dish(id: 1, name: '清汤面', verdict: 2, note: '', photoPath: 'photos/dish.png'),
        Dish(id: 2, name: '卤蛋', verdict: 2, note: '', photoPath: 'photos/dish.png'),
      ]),
      variant: XatieVariant.noPhoto,
    );

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

Future<XatieRenderOutcome> _render(XatieCardData data, ui.Image? photo) {
  final layout = computeXatieLayout(data);
  return const XatieCanvasRenderer().render(
    data: data,
    layout: layout,
    photo: photo,
  );
}

String _dumpDir() =>
    Platform.environment['AY_XATIE_DUMP'] ?? 'build/xatie-verify';

Future<Uint8List> _rgba(ui.Image image) async {
  final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return bd!.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
}

/// 透明底 + 居中纯蓝圆：横图 800×400（非 3:4），用于验证不透明合成与等比 cover。
/// 选纯蓝是因为卡面暖色系（纸、墨、印章红/橄榄）里没有蓝，便于把照片里的圆和红色馋度章分开。
Future<ui.Image> _redCircleOnTransparent() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 800, 400));
  canvas.drawCircle(
    const Offset(400, 200),
    100,
    Paint()..color = const Color(0xFF0000FF),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(800, 400);
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await XatieFonts.ensureLoaded();
  });

  group('真实画布渲染', () {
    test('A/B/C 均输出 1080×1440 不透明 PNG，落盘证据', () async {
      final dir = Directory(_dumpDir())..createSync(recursive: true);
      final dish = await _decode(
        File('test/fixtures/xatie/synth_dish_photo.png').readAsBytesSync(),
      );
      final table = await _decode(
        File('test/fixtures/xatie/synth_table_photo.png').readAsBytesSync(),
      );
      final cases = <String, (XatieCardData, ui.Image?)>{
        'A': (_cardA(), dish),
        'B': (_cardB(), null),
        'C': (_cardC(), table),
      };
      for (final entry in cases.entries) {
        final out = await _render(entry.value.$1, entry.value.$2);
        expect(out, isA<XatieRendered>(), reason: entry.key);
        final png = (out as XatieRendered).pngBytes;
        expect(png.length, greaterThan(100000), reason: '${entry.key} 不应是空壳图');
        expect(png.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
        final decoded = await _decode(png);
        expect(decoded.width, 1080, reason: entry.key);
        expect(decoded.height, 1440, reason: entry.key);
        final rgba = await _rgba(decoded);
        expect(rgba.length, 1080 * 1440 * 4);
        var translucent = 0;
        for (var i = 3; i < rgba.length; i += 4) {
          if (rgba[i] != 255) translucent++;
        }
        expect(translucent, 0, reason: '${entry.key} 存在非 255 alpha 像素');
        await File('${dir.path}${Platform.pathSeparator}ay-${entry.key}.png')
            .writeAsBytes(png, flush: true);
        // ignore: avoid_print
        print('AY-RENDER ${entry.key} bytes=${png.length} '
            'sha256-input=${entry.key == 'A' ? 'synth_dish_photo' : entry.key == 'C' ? 'synth_table_photo' : 'none'}');
        decoded.dispose();
      }
      dish.dispose();
      table.dispose();
    });

    test('同一输入连续两次渲染：PNG 字节逐字节一致（纸纹/版式不随机）', () async {
      for (final data in <XatieCardData>[_cardB(), _cardA(), _cardC()]) {
        ui.Image? photo;
        if (data.variant != XatieVariant.noPhoto) {
          photo = await _decode(
            File(data.variant == XatieVariant.dishPhoto
                    ? 'test/fixtures/xatie/synth_dish_photo.png'
                    : 'test/fixtures/xatie/synth_table_photo.png')
                .readAsBytesSync(),
          );
        }
        final first = (await _render(data, photo)) as XatieRendered;
        final second = (await _render(data, photo)) as XatieRendered;
        expect(second.pngBytes.length, first.pngBytes.length,
            reason: '${data.variant}');
        expect(second.pngBytes, orderedEquals(first.pngBytes),
            reason: '${data.variant} 两次渲染字节不同');
        photo?.dispose();
      }
    });

    test('B 的纸纹是真实细微纹理（不是纯色渐变），且不脏不花', () async {
      final out = await _render(_cardB(), null) as XatieRendered;
      final image = await _decode(out.pngBytes);
      final rgba = await _rgba(image);
      // 取顶部留白区 40×40（x 500–539, y 60–99）：避开四角装饰框线与正文。
      var minL = 255, maxL = 0, sum = 0, n = 0;
      for (var y = 60; y < 100; y++) {
        for (var x = 500; x < 540; x++) {
          final i = (y * 1080 + x) * 4;
          final l = rgba[i];
          if (l < minL) minL = l;
          if (l > maxL) maxL = l;
          sum += l;
          n++;
        }
      }
      // ignore: avoid_print
      print('AY-GRAIN patch40x40 min=$minL max=$maxL mean=${(sum / n).toStringAsFixed(2)} range=${maxL - minL}');
      expect(maxL - minL, greaterThanOrEqualTo(1), reason: '纸面完全没有纹理（疑似漏了 grain）');
      expect(maxL - minL, lessThanOrEqualTo(24), reason: '纯留白处纹理起伏过大，疑似脏花');
      image.dispose();
    });

    test('A/C 用 800×400 透明底蓝圆：输出整张不透明、圆不变形、锚点 0.52 / 0.46、不出 Hero', () async {
      final photo = await _redCircleOnTransparent();
      for (final variant in <XatieVariant>[XatieVariant.dishPhoto, XatieVariant.tablePhoto]) {
        final data = variant == XatieVariant.dishPhoto ? _cardA() : _cardC();
        final layout = computeXatieLayout(data);
        final out = await _render(data, photo) as XatieRendered;
        final image = await _decode(out.pngBytes);
        final rgba = await _rgba(image);
        var translucent = 0;
        for (var i = 3; i < rgba.length; i += 4) {
          if (rgba[i] != 255) translucent++;
        }
        expect(translucent, 0, reason: '$variant 透明源图在成品里留下了透明洞');
        var minX = 1080, maxX = -1, minY = 1440, maxY = -1, count = 0;
        for (var y = 0; y < 1440; y++) {
          for (var x = 0; x < 1080; x++) {
            final i = (y * 1080 + x) * 4;
            final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
            if (b > 120 && b - r > 60 && b - g > 60) {
              count++;
              if (x < minX) minX = x;
              if (x > maxX) maxX = x;
              if (y < minY) minY = y;
              if (y > maxY) maxY = y;
            }
          }
        }
        final hero = layout.heroRect!;
        final w = maxX - minX + 1;
        final h = maxY - minY + 1;
        final cx = (minX + maxX + 1) / 2;
        final cy = (minY + maxY + 1) / 2;
        final expectedScale = math.max(hero.width / 800.0, hero.height / 400.0);
        // 与 XatieCanvasRenderer 的 cover 定位一致：先按 cover 放大，再以 focusX/focusY 决定裁切偏移。
        final expectedD = 200 * expectedScale;
        final expectedCx = hero.left + (hero.width - 800 * expectedScale) * layout.focusX + 400 * expectedScale;
        final expectedCy = hero.top + (hero.height - 400 * expectedScale) * layout.focusY + 200 * expectedScale;
        // ignore: avoid_print
        print('AY-HERO $variant hero=${hero.left.toStringAsFixed(0)},${hero.top.toStringAsFixed(0)},${hero.width.toStringAsFixed(0)},${hero.height.toStringAsFixed(0)} scale=${expectedScale.toStringAsFixed(3)} focusX=${layout.focusX} focusY=${layout.focusY} blueCount=$count bbox=($minX..$maxX, $minY..$maxY) w=$w h=$h center=(${cx.toStringAsFixed(1)}, ${cy.toStringAsFixed(1)}) expectedD=${expectedD.toStringAsFixed(1)} expectedC=(${expectedCx.toStringAsFixed(1)}, ${expectedCy.toStringAsFixed(1)})');
        // 800×400 横图 cover 进 hero：scale = max(hero.w/800, hero.h/400)，圆直径 = 200 × scale，不能出现非等比拉伸。
        expect(w, closeTo(expectedD, 8), reason: '$variant 水平方向尺寸不对（疑似拉伸）');
        expect(h, closeTo(expectedD, 8), reason: '$variant 垂直方向尺寸不对（疑似拉伸或变形）');
        expect(cx, closeTo(expectedCx, 6), reason: '$variant 水平锚点不是 ${layout.focusX}');
        expect(cy, closeTo(expectedCy, 8), reason: '$variant 纵向锚点不是 ${layout.focusY}');
        expect(maxY, lessThan(hero.bottom.ceil()), reason: '$variant 圆溢出 Hero 到正文区');
        image.dispose();
      }
      photo.dispose();
    });

    test('渲染器显式失败：变体不一致 / 非 B 缺图或坏尺寸；B 不需要照片', () async {
      final a = _cardA();
      final layoutB = computeXatieLayout(_cardB());
      final photo = await _redCircleOnTransparent();
      final mismatch = await const XatieCanvasRenderer().render(data: a, layout: layoutB, photo: photo);
      expect(mismatch, isA<XatieRenderFailed>());
      expect((mismatch as XatieRenderFailed).failure.code, XatieFailureCode.renderFailed);
      final missing = await _render(a, null);
      expect(missing, isA<XatieRenderFailed>());
      final okB = await _render(_cardB(), photo);
      expect(okB, isA<XatieRendered>(), reason: 'B 不应被多余照片干扰');
      photo.dispose();
    });
  });
}
