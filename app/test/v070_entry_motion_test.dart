// v0.7.0 回味页入场动效验收（A27 / V52 入口分镜）。
// 全 app 黑盒：从「全部」页点「回味」小签进入，逐帧采样与终态帧比对。
// 观感不在此判定，只验可自动判定的时域/拦截/终态契约；只用合成数据与内存库。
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

List<Shop> _shops() => <Shop>[
      Shop(
        id: 1,
        name: '合成动效甲店',
        verdict: 3,
        note: '合成笔记甲',
        createdAt: DateTime(2026, 12, 30, 12).millisecondsSinceEpoch,
        dishes: const <Dish>[Dish(id: 1, name: '合成菜甲')],
      ),
      Shop(
        id: 2,
        name: '合成动效乙店',
        verdict: 2,
        note: '合成笔记乙',
        createdAt: DateTime(2026, 12, 29, 12).millisecondsSinceEpoch,
        dishes: const <Dish>[Dish(id: 2, name: '合成菜乙')],
      ),
    ];

String _shownShop(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_k('recall-shop-name'))).data!;

Future<GlobalKey> _pumpApp(
  WidgetTester tester, {
  required bool reduced,
}) async {
  final rootKey = GlobalKey();
  await tester.binding.setSurfaceSize(const Size(900, 1500));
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
        store: MemoryShopStore(_shops()),
        recallUnlockStore: MemoryRecallUnlockStore(unlocked: true),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_k('nav-all')));
  await tester.pumpAndSettle();
  expect(find.byKey(_k('recall-entry-button')), findsOneWidget);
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

/// 逐像素比 RGB，任一通道差 > [tolerance] 计为不同；返回不同像素数。
int _diffPixels(Uint8List a, Uint8List b, {int tolerance = 10}) {
  if (a.length != b.length) return -1;
  var count = 0;
  for (var i = 0; i + 3 < a.length; i += 4) {
    final dr = (a[i] - b[i]).abs();
    final dg = (a[i + 1] - b[i + 1]).abs();
    final db = (a[i + 2] - b[i + 2]).abs();
    if (dr > tolerance || dg > tolerance || db > tolerance) count++;
  }
  return count;
}

Future<void> _tapEntry(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('recall-entry-button')));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.7.0 回味页入场动效', () {
    testWidgets('A27 入场：首帧真数据在树；动画中遮罩拦误触；≤600ms 落定可点；落定后翻页生效', (
      tester,
    ) async {
      final rootKey = await _pumpApp(tester, reduced: false);
      await _tapEntry(tester);
      await tester.pump(); // t0
      expect(find.byType(RecallPage), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 50)); // t50
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);
      expect(
        <String>['合成动效甲店', '合成动效乙店'],
        contains(_shownShop(tester)),
        reason: '50ms 首屏应已是真实合成店数据，不是空壳/占位',
      );
      final next = find.byKey(_k('recall-next-button'));
      final xatie = find.byKey(_k('recall-xatie-button'));
      expect(next, findsOneWidget);
      expect(xatie, findsOneWidget);
      expect(next.hitTestable(), findsNothing,
          reason: '50ms 入场未落定，遮罩层应拦住按钮误触');
      expect(xatie.hitTestable(), findsNothing,
          reason: '50ms 入场未落定，遮罩层应拦住按钮误触');

      await tester.pump(const Duration(milliseconds: 50)); // t100
      final f100 = await _grab(tester, rootKey);
      await tester.pump(const Duration(milliseconds: 200)); // t300
      final f300 = await _grab(tester, rootKey);
      expect(next.hitTestable(), findsNothing,
          reason: '300ms 仍在入场动画中，遮罩层应仍在拦');

      await tester.pump(const Duration(milliseconds: 300)); // t600
      expect(tester.takeException(), isNull, reason: '入场过程不得抛异常');
      final f600 = await _grab(tester, rootKey);
      expect(next.hitTestable(), findsOneWidget,
          reason: '入场到点（≤600ms 上限）遮罩必清、next 必可点');
      expect(xatie.hitTestable(), findsOneWidget,
          reason: '入场到点（≤600ms 上限）遮罩必清、xatie 必可点');

      await tester.pump(const Duration(milliseconds: 160)); // t760
      final f760 = await _grab(tester, rootKey);
      expect(f100.length, f760.length);
      expect(_diffPixels(f100, f760), greaterThan(200),
          reason: 't=100 与终态帧应有可见差异（动效真的在播）');
      expect(_diffPixels(f300, f760), greaterThan(20),
          reason: 't=300 与终态帧应仍有差异（不是瞬切）');
      expect(_diffPixels(f600, f760), lessThanOrEqualTo(10),
          reason: 't=600 应与终态一致（≤600ms 落定、无循环动画）');

      final before = _shownShop(tester);
      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(_shownShop(tester), isNot(before),
          reason: '落定后点「再翻一个」应切到另一家合成店');
      expect(tester.takeException(), isNull);
    });

    testWidgets('A27 入场遮罩：动画中点在按钮位置上也不生效；落定后同一点击生效', (
      tester,
    ) async {
      await _pumpApp(tester, reduced: false);
      await _tapEntry(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80)); // t80
      final next = find.byKey(_k('recall-next-button'));
      expect(next, findsOneWidget);
      final before = _shownShop(tester);
      await tester.tap(next, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_shownShop(tester), before,
          reason: '入场中点在 next 上的触摸应被遮罩吞掉，不得翻页');
      await tester.pump(const Duration(milliseconds: 600)); // t≈696
      expect(next.hitTestable(), findsOneWidget);
      expect(_shownShop(tester), before, reason: '前次误触不得排队到落定后执行');
      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(_shownShop(tester), isNot(before),
          reason: '落定后同一按钮点击应生效');
      expect(tester.takeException(), isNull);
    });

    testWidgets('A27 减弱动态：直达终态（首帧即与终态一致、按钮立即可点）', (tester) async {
      final rootKey = await _pumpApp(tester, reduced: true);
      await _tapEntry(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      final next = find.byKey(_k('recall-next-button'));
      final xatie = find.byKey(_k('recall-xatie-button'));
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);
      expect(next.hitTestable(), findsOneWidget,
          reason: '减弱动态下无遮罩拦阻，按钮立即可点');
      expect(xatie.hitTestable(), findsOneWidget,
          reason: '减弱动态下无遮罩拦阻，按钮立即可点');
      final fEarly = await _grab(tester, rootKey);
      await tester.pump(const Duration(milliseconds: 400));
      final fLate = await _grab(tester, rootKey);
      expect(_diffPixels(fEarly, fLate), lessThanOrEqualTo(10),
          reason: '减弱动态应直达终态，无 1s 级动效残留');

      final before = _shownShop(tester);
      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(_shownShop(tester), isNot(before));
    });

    testWidgets('A27 半程返回：不抛异常、不残留遮罩/路由；再次进入重新播且只叠一层', (
      tester,
    ) async {
      await _pumpApp(tester, reduced: false);
      await _tapEntry(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byType(RecallPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(tester.takeException(), isNull, reason: '半程返回不得抛异常');
      expect(find.byType(RecallPage), findsNothing,
          reason: '返回后回味页应完全退出');
      expect(find.byKey(_k('recall-entry-button')), findsOneWidget,
          reason: '返回后应回到「全部」页');

      // 再次进入：每次进入重播一次，只叠一层。
      await _tapEntry(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(RecallPage), findsOneWidget);
      final next = find.byKey(_k('recall-next-button'));
      expect(next.hitTestable(), findsNothing,
          reason: '再次进入 50ms 时应重新处于入场中，遮罩拦误触');
      await tester.pump(const Duration(milliseconds: 560));
      expect(next.hitTestable(), findsOneWidget,
          reason: '再次进入到点应落定可点');
      expect(tester.takeException(), isNull);
    });
  });
}
