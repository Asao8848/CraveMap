// v0.7.0 十印成册解锁弹窗验收（V58–V64 可自动判定部分）。
// 全 app 黑盒：9 家合成店起步，记录第 10 家触发弹窗，逐帧采样弹窗区域。
// 文案与控件类型沿用旧锁：AlertDialog 内恰 5 个 Text、五条文案逐字按序。
// 观感（十印像不像印章、光晕顺不顺眼）不在此判定，归真机·项目所有者。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/core/recall_unlock_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/app.dart';
import 'package:food_map/screens/recall_page.dart';

import 'support/fakes.dart';

ValueKey<String> _k(String value) => ValueKey<String>(value);

const double _imgScale = 0.5;
const double _logicalWidth = 900;

const List<String> _expectedCopy = <String>[
  '回味，开了',
  '攒满十家，吃过的那些顿，就能回头翻了。',
  '以后想翻，去「全部」页右上角，点「回味」。',
  '知道了',
  '去翻翻',
];

final Finder _dialog = find.byKey(_k('recall-unlock-dialog'));

List<Shop> _nineShops() => List<Shop>.generate(
      9,
      (int i) => Shop(
        id: i + 1,
        name: '合成店${i + 1}',
        verdict: 3,
        note: '合成笔记${i + 1}',
        createdAt: DateTime(2026, 12, 1 + i, 12).millisecondsSinceEpoch,
      ),
      growable: false,
    );

Future<void> _advance(WidgetTester tester, int ms) async {
  await tester.pump(Duration(milliseconds: ms));
}

/// 建到第 10 家，逐 5ms 泵到解锁弹窗出现为止；返回出现该弹窗的全局 key。
Future<GlobalKey> _createTenthAndWaitForDialog(
  WidgetTester tester, {
  required bool reduced,
}) async {
  final rootKey = GlobalKey();
  await tester.binding.setSurfaceSize(const Size(_logicalWidth, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  if (reduced) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  } else {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: rootKey,
      child: FoodMapApp(
        store: MemoryShopStore(_nineShops()),
        recallUnlockStore: MemoryRecallUnlockStore(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_k('nav-all')));
  await tester.pumpAndSettle();
  expect(find.byKey(_k('recall-entry-button')), findsNothing,
      reason: '9 家未解锁时不应有回味入口');

  await tester.tap(find.byKey(_k('nav-add')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(_k('shop-name-field')), '合成第十家');
  await tester.enterText(find.byKey(_k('dish-name-field-0')), '合成菜');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.tap(find.byKey(_k('save-shop-button')));

  var waited = 0;
  while (_dialog.evaluate().isEmpty && waited < 3000) {
    await tester.pump(const Duration(milliseconds: 5));
    waited += 5;
  }
  expect(_dialog, findsOneWidget, reason: '第 10 家保存后应弹出解锁弹窗');
  return rootKey;
}

Future<Uint8List> _grab(WidgetTester tester, GlobalKey rootKey) async {
  final bytes = await tester.runAsync(() async {
    final boundary =
        rootKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _imgScale);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

Rect _dialogCardRect(WidgetTester tester) {
  final material = find
      .descendant(of: _dialog, matching: find.byType(Material))
      .first;
  return tester.getRect(material);
}

/// 只比弹窗卡片外扩区域内的像素，避开 SnackBar／光标等无关动画。
int _diffInRegion(
  Uint8List a,
  Uint8List b,
  Rect logicalRegion, {
  int tolerance = 6,
}) {
  if (a.length != b.length) return -1;
  const int width = 450; // 900 * 0.5
  const int height = 750; // 1500 * 0.5
  final int x0 = (logicalRegion.left * _imgScale).floor().clamp(0, width);
  final int x1 = (logicalRegion.right * _imgScale).ceil().clamp(0, width);
  final int y0 = (logicalRegion.top * _imgScale).floor().clamp(0, height);
  final int y1 = (logicalRegion.bottom * _imgScale).ceil().clamp(0, height);
  var count = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = (y * width + x) * 4;
      final dr = (a[i] - b[i]).abs();
      final dg = (a[i + 1] - b[i + 1]).abs();
      final db = (a[i + 2] - b[i + 2]).abs();
      if (dr > tolerance || dg > tolerance || db > tolerance) count++;
    }
  }
  return count;
}

void _expectLockedCopy(WidgetTester tester) {
  final texts = tester
      .widgetList<Text>(
        find.descendant(of: _dialog, matching: find.byType(Text)),
      )
      .map((Text t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .toList(growable: false);
  expect(texts, _expectedCopy,
      reason: '弹窗五条文案与顺序沿用旧锁，不得增删改拆');
  expect(
    find.descendant(of: _dialog, matching: find.byType(RichText)),
    findsNWidgets(5),
    reason: '弹窗内恰 5 个文字节点（Text/RichText）；新增字样只能走绘制/形状',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.7.0 十印成册解锁弹窗', () {
    testWidgets('V58–V63 弹窗约 1 秒落定：五条文案全程在树且不变；曾动、950ms 仍在动、1200ms 已停；≥1000ms 按钮可点', (
      tester,
    ) async {
      final rootKey = await _createTenthAndWaitForDialog(
        tester,
        reduced: false,
      );
      _expectLockedCopy(tester);
      final region = _dialogCardRect(tester).inflate(40);
      final f0 = await _grab(tester, rootKey);

      await _advance(tester, 50);
      _expectLockedCopy(tester);
      await _advance(tester, 200); // t=250
      _expectLockedCopy(tester);
      final f250 = await _grab(tester, rootKey);
      await _advance(tester, 500); // t=750
      _expectLockedCopy(tester);
      final f750 = await _grab(tester, rootKey);
      await _advance(tester, 200); // t=950
      _expectLockedCopy(tester);
      final f950 = await _grab(tester, rootKey);
      await _advance(tester, 250); // t=1200
      _expectLockedCopy(tester);
      final f1200 = await _grab(tester, rootKey);
      await _advance(tester, 120); // t=1320
      _expectLockedCopy(tester);
      final f1320 = await _grab(tester, rootKey);

      expect(tester.takeException(), isNull);
      expect(_diffInRegion(f0, f1320, region), greaterThan(150),
          reason: '弹窗应确有入场动效（首帧与终帧在弹窗区域有可见差异）');
      expect(_diffInRegion(f250, f1320, region), greaterThan(100),
          reason: '250ms 应仍在中段动效，与终态明显不同');
      expect(_diffInRegion(f750, f1320, region), greaterThan(15),
          reason: '750ms 应仍在动效后段（大印/光晕/指路/小签/按钮行），不是提前静帧');
      expect(_diffInRegion(f950, f1320, region), greaterThan(0),
          reason: '950ms 仍在收尾（按钮行 880–1060、小签 800–1120），不应提前停住');
      expect(_diffInRegion(f1200, f1320, region, tolerance: 4),
          lessThanOrEqualTo(12),
          reason: '约 1 秒（≤1200ms 上限）应收住成静帧，不得拖尾/循环');

      expect(find.byKey(_k('recall-unlock-go')).hitTestable(), findsOneWidget,
          reason: '到点后「去翻翻」应可点');
      expect(find.byKey(_k('recall-unlock-know')).hitTestable(), findsOneWidget,
          reason: '到点后「知道了」应可点');
      expect(_dialog, findsOneWidget);
    });

    testWidgets('V59 动效中不抢跑：950ms 点「去翻翻」不触发不排队；到点后再点才进入', (
      tester,
    ) async {
      await _createTenthAndWaitForDialog(tester, reduced: false);
      await _advance(tester, 50);
      await _advance(tester, 200);
      await _advance(tester, 300);
      await _advance(tester, 200);
      await _advance(tester, 200); // t=950
      expect(_dialog, findsOneWidget);

      await tester.tap(
        find.byKey(_k('recall-unlock-go')),
        warnIfMissed: false,
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(_dialog, findsOneWidget,
          reason: '950ms 未到就绪点，点「去翻翻」不得关闭弹窗');
      expect(find.byType(RecallPage), findsNothing,
          reason: '950ms 点「去翻翻」不得进入回味页');

      await _advance(tester, 250); // t≈1216
      expect(_dialog, findsOneWidget,
          reason: '动效中那一下不得排队到落定后自动关窗');
      expect(find.byType(RecallPage), findsNothing,
          reason: '动效中那一下不得排队到落定后自动进回味页');
      expect(find.byKey(_k('recall-unlock-go')).hitTestable(), findsOneWidget);

      await tester.tap(find.byKey(_k('recall-unlock-go')));
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing, reason: '到点后点「去翻翻」应关闭弹窗');
      expect(find.byType(RecallPage), findsOneWidget,
          reason: '到点后点「去翻翻」应进入回味页');
      expect(tester.takeException(), isNull);
    });

    testWidgets('V60 到点即就绪：约 1000ms（采样 1010ms）点「去翻翻」即进入回味', (
      tester,
    ) async {
      await _createTenthAndWaitForDialog(tester, reduced: false);
      await _advance(tester, 50);
      await _advance(tester, 200);
      await _advance(tester, 300);
      await _advance(tester, 200);
      await _advance(tester, 200);
      await _advance(tester, 60); // t=1010
      expect(_dialog, findsOneWidget);
      expect(find.byKey(_k('recall-unlock-go')).hitTestable(), findsOneWidget,
          reason: '按钮 ≥1000ms 应就绪可点');
      await tester.tap(find.byKey(_k('recall-unlock-go')));
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(find.byType(RecallPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('V64 减弱动态：弹窗首帧即终态、无残留动效、按钮立即可点', (
      tester,
    ) async {
      final rootKey = await _createTenthAndWaitForDialog(
        tester,
        reduced: true,
      );
      _expectLockedCopy(tester);
      final region = _dialogCardRect(tester).inflate(40);
      await tester.pump(const Duration(milliseconds: 16));
      final fEarly = await _grab(tester, rootKey);
      expect(find.byKey(_k('recall-unlock-go')).hitTestable(), findsOneWidget,
          reason: '减弱动态下弹窗出现即应可点');
      await tester.pump(const Duration(milliseconds: 400));
      final fLate = await _grab(tester, rootKey);
      expect(_diffInRegion(fEarly, fLate, region, tolerance: 4),
          lessThanOrEqualTo(12),
          reason: '减弱动态应直达终态，无 1s 级动效残留');
      await tester.tap(find.byKey(_k('recall-unlock-go')));
      await tester.pumpAndSettle();
      expect(_dialog, findsNothing);
      expect(find.byType(RecallPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('V61 系统返回：动效中返回直接关闭弹窗、留在全部页、不重弹', (
      tester,
    ) async {
      await _createTenthAndWaitForDialog(tester, reduced: false);
      await _advance(tester, 50);
      await _advance(tester, 150); // t=200
      expect(_dialog, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull);
      expect(_dialog, findsNothing, reason: '系统返回应直接关闭弹窗');
      expect(find.byType(RecallPage), findsNothing, reason: '返回关闭不应进入回味页');
      expect(find.byKey(_k('recall-entry-button')), findsOneWidget,
          reason: '关闭后留在「全部」页，解锁已生效入口在');
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(_dialog, findsNothing, reason: '已关闭的弹窗不得自己重弹/循环');
    });
  });
}
