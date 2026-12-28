// N3「席帖」独立验收：店卡入口、预览页 widget 行为、反复进出。
// 全部内存 store 与替身注入；不触真机、不写真实记录。
// 默认通道用例只挂 mock 观察「不点就不调」，不向原生发任何真实请求。
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';
import 'package:food_map/core/map_consent_store.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/screens/shop_list_page.dart';
import 'package:food_map/screens/xatie_preview_page.dart';
import 'package:food_map/widgets/shop_card.dart';
import 'package:food_map/xatie/xatie_card.dart';
import 'package:food_map/xatie/xatie_fonts.dart';
import 'package:food_map/xatie/xatie_gallery.dart';
import 'package:food_map/xatie/xatie_layout.dart';
import 'package:food_map/xatie/xatie_painter.dart';
import 'package:food_map/xatie/xatie_photo.dart';
import 'package:food_map/xatie/xatie_result.dart';

import 'support/fakes.dart';

// ---------------------------------------------------------------------------
// 夹具与替身
// ---------------------------------------------------------------------------

Uint8List _fixture(String name) =>
    File('test/fixtures/xatie/$name').readAsBytesSync();

DateTime _fixedNow() => DateTime(2026, 12, 28, 14, 30, 0);

const String _expectedName = '席帖-20261228-143000.png';

Shop _shop({
  int id = 1,
  String name = '巷口面馆',
  int? verdict = 2,
  String? note = '清汤挂面，热乎。下次还来。',
  String? address,
  String? category,
  double? lat,
  double? lng,
  List<Dish> dishes = const <Dish>[],
  String? tablePhotoPath,
}) =>
    Shop(
      id: id,
      name: name,
      verdict: verdict,
      note: note,
      address: address,
      category: category,
      lat: lat,
      lng: lng,
      dishes: dishes,
      tablePhotoPath: tablePhotoPath,
      createdAt: DateTime(2026, 12, 28, 12, 0).millisecondsSinceEpoch,
    );

typedef _RenderFn = Future<XatieRenderOutcome> Function(
  XatieCardData data,
  XatieLayout layout,
  ui.Image? photo,
);

class _FakeRenderer implements XatieRenderer {
  _FakeRenderer(this.handler);

  _RenderFn handler;
  final List<XatieCardData> seen = <XatieCardData>[];
  int calls = 0;

  @override
  Future<XatieRenderOutcome> render({
    required XatieCardData data,
    required XatieLayout layout,
    ui.Image? photo,
  }) {
    calls++;
    seen.add(data);
    return handler(data, layout, photo);
  }
}

typedef _SaveFn = Future<XatieSaveOutcome> Function(
  Uint8List png,
  String displayName,
);

class _FakeSaver implements XatieGallerySaver {
  _FakeSaver([this.handler]);

  _SaveFn? handler;
  final List<Uint8List> pngs = <Uint8List>[];
  final List<String> names = <String>[];

  int get calls => names.length;

  @override
  Future<XatieSaveOutcome> save(
    Uint8List png, {
    required String displayName,
  }) {
    pngs.add(png);
    names.add(displayName);
    final h = handler;
    if (h == null) {
      return Future<XatieSaveOutcome>.value(
        XatieSaveSuccess(displayName: displayName),
      );
    }
    return h(png, displayName);
  }
}

typedef _ShareFn = Future<XatieShareOutcome> Function(
  Uint8List png,
  String displayName,
);

class _FakeSharer implements XatieSharer {
  _FakeSharer();

  _ShareFn? handler;
  final List<Uint8List> pngs = <Uint8List>[];
  final List<String> names = <String>[];

  int get calls => names.length;

  @override
  Future<XatieShareOutcome> share(
    Uint8List png, {
    required String displayName,
  }) {
    pngs.add(png);
    names.add(displayName);
    final h = handler;
    if (h == null) {
      return Future<XatieShareOutcome>.value(const XatieShareSucceeded());
    }
    return h(png, displayName);
  }
}

_FakeRenderer _okRenderer(Uint8List png) => _FakeRenderer(
  (XatieCardData data, XatieLayout layout, ui.Image? photo) async =>
      XatieRendered(png),
);

// ---------------------------------------------------------------------------
// 取控件与推进
// ---------------------------------------------------------------------------

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Future<void> _pumpFrames(
  WidgetTester tester, {
  int frames = 12,
  Duration step = const Duration(milliseconds: 100),
}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(step);
  }
}

MaterialApp _app(Widget home) => MaterialApp(theme: buildWarmTheme(), home: home);

Future<void> _pumpPreview(
  WidgetTester tester, {
  required Shop shop,
  required _FakeRenderer renderer,
  required _FakeSaver saver,
  required _FakeSharer sharer,
  Key key = const ValueKey<String>('preview-under-test'),
}) async {
  await tester.pumpWidget(
    _app(
      XatiePreviewPage(
        key: key,
        shop: shop,
        photoSource: const XatieEmptyPhotoSource(),
        renderer: renderer,
        saver: saver,
        sharer: sharer,
        now: _fixedNow,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FilledButton _saveButton(WidgetTester tester) =>
    tester.widget<FilledButton>(_key('xatie-save-button'));

OutlinedButton _shareButton(WidgetTester tester) =>
    tester.widget<OutlinedButton>(_key('xatie-share-button'));

String _feedbackText(WidgetTester tester) =>
    tester.widget<Text>(_key('xatie-feedback')).data ?? '';

Color? _feedbackColor(WidgetTester tester) =>
    tester.widget<Text>(_key('xatie-feedback')).style?.color;

Uint8List _shownImageBytes(WidgetTester tester) {
  final image = tester.widget<Image>(find.byType(Image));
  final provider = image.image;
  expect(provider, isA<MemoryImage>());
  return (provider as MemoryImage).bytes;
}

void main() {
  // 预览页的 prepare 真实依赖 FontLoader（引擎侧异步）与 Image.memory 解码。
  // 假时钟绑定下，setUpAll 在真实 zone 完成的字体 future 在测试 zone 里不会随 pump 推进，
  // 页面会一直停在加载态；这里改用 live 绑定走真实事件循环，不改生产代码。
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  late Uint8List pngA;
  late Uint8List pngB;

  setUpAll(() async {
    await XatieFonts.ensureLoaded();
    pngA = _fixture('valid_1080x1440.png');
    pngB = _fixture('synth_dish_photo.png');
  });

  // -------------------------------------------------------------------------
  group('ShopCard · 店卡「留一帖」入口（F-01 / F-03）', () {
    testWidgets('带 onXatie：留一帖恰一处、启用、带图标；编辑/删除/点卡本体各走原回调', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var edit = 0, delete = 0, xatie = 0;
      final shop = _shop(
        note: '汤头清爽。',
        address: '和平路 12 号',
        category: '面馆',
        dishes: const <Dish>[Dish(id: 1, name: '清汤面', verdict: 2)],
      );
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: ShopCard(
                key: const ValueKey<String>('card-under-test'),
                shop: shop,
                onEdit: () => edit++,
                onDelete: () => delete++,
                onXatie: () => xatie++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('留一帖'), findsOneWidget);
      final xatieFinder = _key('xatie-shop-1');
      expect(xatieFinder, findsOneWidget);
      final xatieButton = tester.widget<TextButton>(xatieFinder);
      expect(xatieButton.onPressed, isNotNull);
      expect(
        find.descendant(
          of: xatieFinder,
          matching: find.byIcon(Icons.confirmation_number_outlined),
        ),
        findsOneWidget,
      );
      expect(tester.widget<TextButton>(_key('edit-shop-1')).onPressed, isNotNull);
      expect(
        tester.widget<TextButton>(_key('delete-shop-1')).onPressed,
        isNotNull,
      );

      await tester.tap(xatieFinder);
      await tester.pump();
      expect(xatie, 1);
      expect(edit, 0, reason: '点留一帖不应同时触发整卡编辑');
      expect(delete, 0);

      await tester.tap(_key('edit-shop-1'));
      await tester.pump();
      expect(edit, 1);
      expect(xatie, 1);
      expect(delete, 0);

      await tester.tap(_key('delete-shop-1'));
      await tester.pump();
      expect(delete, 1);
      expect(edit, 1);
      expect(xatie, 1);

      // 点店名本体：仍是原来的整卡编辑。
      await tester.tap(find.text('巷口面馆'));
      await tester.pump();
      expect(edit, 2);
      expect(xatie, 1);
      expect(delete, 1);
    });

    testWidgets('不带 onXatie：不出留一帖，编辑与删除照旧', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var edit = 0, delete = 0;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: ShopCard(
                shop: _shop(note: null),
                onEdit: () => edit++,
                onDelete: () => delete++,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('留一帖'), findsNothing);
      expect(_key('xatie-shop-1'), findsNothing);
      expect(_key('edit-shop-1'), findsOneWidget);
      expect(_key('delete-shop-1'), findsOneWidget);
      await tester.tap(_key('edit-shop-1'));
      await tester.pump();
      await tester.tap(_key('delete-shop-1'));
      await tester.pump();
      expect(edit, 1);
      expect(delete, 1);
    });
  });

  // -------------------------------------------------------------------------
  group('入口接线 · 列表与地图（F-02）', () {
    testWidgets('列表店卡的留一帖：进入预览页，带的是对应那家店', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = MemoryShopStore(<Shop>[
        _shop(id: 1, name: '巷口面馆', note: '清汤挂面。'),
        _shop(id: 2, name: '街角咖啡', note: '拿铁不错。'),
      ]);
      addTearDown(() {
        expect(tester.takeException(), isNull);
      });
      await tester.pumpWidget(
        _app(Scaffold(body: ShopListPage(store: store))),
      );
      await tester.pumpAndSettle();

      expect(find.text('留一帖'), findsNWidgets(2));
      final entry = _key('xatie-shop-2');
      await tester.ensureVisible(entry);
      await tester.pump();
      await tester.tap(entry);
      // 预览页 loading 有无限动画，且会走真实渲染，不能 pumpAndSettle。
      await _pumpFrames(tester, frames: 12);

      final pageFinder = find.byType(XatiePreviewPage);
      expect(pageFinder, findsOneWidget);
      expect(tester.widget<XatiePreviewPage>(pageFinder).shop.id, 2);
      expect(tester.widget<XatiePreviewPage>(pageFinder).shop.name, '街角咖啡');

      // 释放页面，在途 prepare 因 mounted/token 自行退出。
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('地图标记 → 店卡 sheet 的留一帖：关 sheet 后进预览页，带的是对应那家店', (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final provider = FakeMapProvider();
      final store = MemoryShopStore(<Shop>[
        _shop(
          id: 1,
          name: '巷口牛肉面',
          lat: 31.2314,
          lng: 121.4737,
          address: '和平路 12 号',
          verdict: 3,
          dishes: const <Dish>[Dish(id: 1, name: '红烧牛肉面', verdict: 2)],
        ),
      ]);
      await tester.pumpWidget(
        FoodMapApp(
          store: store,
          mapProvider: provider,
          consentStore: MemoryMapConsentStore(true),
        ),
      );
      await tester.pumpAndSettle();
      addTearDown(() {
        expect(tester.takeException(), isNull);
      });

      await tester.tap(_key('fake-pin-1'));
      await tester.pumpAndSettle();
      expect(_key('edit-shop-1'), findsOneWidget);
      expect(_key('xatie-shop-1'), findsOneWidget);
      expect(find.text('留一帖'), findsOneWidget);

      await tester.tap(_key('xatie-shop-1'));
      // sheet 退回 + 路由推入 + 预览页真实渲染，全程有限次 pump。
      await _pumpFrames(tester, frames: 18);

      final pageFinder = find.byType(XatiePreviewPage);
      expect(pageFinder, findsOneWidget);
      expect(tester.widget<XatiePreviewPage>(pageFinder).shop.id, 1);
      expect(tester.widget<XatiePreviewPage>(pageFinder).shop.name, '巷口牛肉面');

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 预览与不自动动作（S-01 / S-02 / F-04）', () {
    testWidgets('空照片源出无照片 B 卡：显示成品字节、3:4、可操作；等 2 秒不自动存不发', (tester) async {
      final renderer = _okRenderer(pngA);
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: renderer,
        saver: saver,
        sharer: sharer,
      );

      expect(renderer.calls, 1);
      expect(renderer.seen.single.variant, XatieVariant.noPhoto);
      expect(find.text('留一帖'), findsOneWidget, reason: 'AppBar 标题');
      final aspect = tester.widget<AspectRatio>(find.byType(AspectRatio));
      expect(aspect.aspectRatio, closeTo(3 / 4, 1e-9));
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.fit, BoxFit.contain);
      expect(_shownImageBytes(tester), orderedEquals(pngA));
      expect(find.text('存图'), findsOneWidget);
      expect(find.text('分享'), findsOneWidget);
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('这张席帖没画出来，请重试'), findsNothing);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(renderer.calls, 1, reason: '预览不该自己反复重画');
      expect(saver.calls, 0, reason: '进来不应自动存相册');
      expect(sharer.calls, 0, reason: '进来不应自动外发');
    });

    testWidgets('不注入 saver/sharer（默认真实实现）：等 2 秒平台通道零调用', (tester) async {
      const channel = MethodChannel('food_map/xatie');
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final renderer = _okRenderer(pngA);
      await tester.pumpWidget(
        _app(
          XatiePreviewPage(
            key: const ValueKey<String>('default-saver-page'),
            shop: _shop(),
            photoSource: const XatieEmptyPhotoSource(),
            renderer: renderer,
            now: _fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(renderer.calls, 1);
      expect(_shownImageBytes(tester), orderedEquals(pngA));
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      expect(calls, isEmpty, reason: '默认通道在未点按钮时被调用了：$calls');
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 存图（S-03 / S-04 / S-05 / S-06）', () {
    testWidgets('存图在途：两按钮都禁用、只调一次、传的是预览同一份字节与规范显示名；成功出文案并恢复', (tester) async {
      final renderer = _okRenderer(pngA);
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: renderer,
        saver: saver,
        sharer: sharer,
      );

      final pending = Completer<XatieSaveOutcome>();
      saver.handler = (Uint8List png, String name) => pending.future;

      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      expect(saver.calls, 1);
      expect(saver.pngs.single, orderedEquals(pngA));
      expect(saver.names.single, _expectedName);
      expect(_saveButton(tester).onPressed, isNull, reason: '存图在途应禁用');
      expect(_shareButton(tester).onPressed, isNull, reason: '存图在途也应禁用分享');
      expect(sharer.calls, 0);

      // 在途时再点存图和分享：不应增加调用。
      await tester.tap(_key('xatie-save-button'));
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      expect(saver.calls, 1);
      expect(sharer.calls, 0);
      expect(_feedbackText(tester), isEmpty);

      pending.complete(const XatieSaveSuccess(displayName: _expectedName));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), '已存进相册。');
      expect(_feedbackColor(tester), AppColors.secondary);
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(sharer.calls, 0);
    });

    testWidgets('同一帧连点两次存图：只触发一次保存', (tester) async {
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: _okRenderer(pngA),
        saver: saver,
        sharer: sharer,
      );
      final pending = Completer<XatieSaveOutcome>();
      saver.handler = (Uint8List png, String name) => pending.future;

      await tester.tap(_key('xatie-save-button'));
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      expect(saver.calls, 1, reason: '连点两次只能存一次');

      pending.complete(const XatieSaveSuccess(displayName: _expectedName));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), '已存进相册。');
      expect(saver.calls, 1);
    });

    testWidgets('存图失败：红字提示不冒充成功，按钮恢复可重试；再失败（抛异常）同样兜底，最后重试成功', (tester) async {
      final saver = _FakeSaver(
        (Uint8List png, String name) async => const XatieSaveFailed(
          XatieFailure(XatieFailureCode.saveWriteFailed),
        ),
      );
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: _okRenderer(pngA),
        saver: saver,
        sharer: sharer,
      );

      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(saver.calls, 1);
      expect(_feedbackText(tester), '没能存进相册，请再试一次');
      expect(_feedbackColor(tester), AppColors.danger);
      expect(find.text('已存进相册。'), findsNothing);
      expect(_saveButton(tester).onPressed, isNotNull, reason: '失败后应能再试');
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(sharer.calls, 0);

      // 替身抛异常：Service 兜底成 saveFailed，界面照样给失败文案。
      saver.handler = (Uint8List png, String name) async =>
          throw StateError('ay-fake-save-boom');
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(saver.calls, 2);
      expect(_feedbackText(tester), '没能存进相册，请再试一次');
      expect(_feedbackColor(tester), AppColors.danger);
      expect(find.text('已存进相册。'), findsNothing);
      expect(_saveButton(tester).onPressed, isNotNull);

      // 再点一次，这次成功：旧的错误要被成功文案替换。
      saver.handler = (Uint8List png, String name) async =>
          XatieSaveSuccess(displayName: name);
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(saver.calls, 3);
      expect(_feedbackText(tester), '已存进相册。');
      expect(_feedbackColor(tester), AppColors.secondary);
      expect(find.text('没能存进相册，请再试一次'), findsNothing);
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 分享（S-07 / S-08）', () {
    testWidgets('分享在途：两按钮都禁用、连点只调一次；取消不算失败、不报错；失败红字，成功清空', (tester) async {
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: _okRenderer(pngA),
        saver: saver,
        sharer: sharer,
      );

      final pending = Completer<XatieShareOutcome>();
      sharer.handler = (Uint8List png, String name) => pending.future;
      await tester.tap(_key('xatie-share-button'));
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      expect(sharer.calls, 1, reason: '连点两次只能发起一次分享');
      expect(sharer.pngs.single, orderedEquals(pngA));
      expect(sharer.names.single, _expectedName);
      expect(_shareButton(tester).onPressed, isNull, reason: '分享在途应禁用');
      expect(_saveButton(tester).onPressed, isNull, reason: '分享在途也应禁用存图');
      expect(saver.calls, 0);

      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      expect(saver.calls, 0);

      // 用户取消系统分享：回到页面，无文案、不标红。
      pending.complete(const XatieShareCancelled());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), isEmpty);
      expect(_feedbackColor(tester), AppColors.secondary);
      expect(find.text('系统分享没能打开，请再试一次'), findsNothing);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(_saveButton(tester).onPressed, isNotNull);

      // 分享失败：红字提示，按钮恢复。
      sharer.handler = (Uint8List png, String name) async => const XatieShareFailed(
        XatieFailure(XatieFailureCode.shareUnavailable),
      );
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sharer.calls, 2);
      expect(_feedbackText(tester), '系统分享没能打开，请再试一次');
      expect(_feedbackColor(tester), AppColors.danger);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(_saveButton(tester).onPressed, isNotNull);

      // 再分享且成功：清掉失败文案。
      sharer.handler = (Uint8List png, String name) async =>
          const XatieShareSucceeded();
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(sharer.calls, 3);
      expect(_feedbackText(tester), isEmpty);
      expect(find.text('系统分享没能打开，请再试一次'), findsNothing);
      expect(saver.calls, 0, reason: '整个分享链路不应顺手存相册');
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 渲染失败与重试（D-07）', () {
    testWidgets('渲染显式失败：给原因与重试键、存/分享禁用；重试成功恢复成品', (tester) async {
      var fail = true;
      final renderer = _FakeRenderer(
        (XatieCardData data, XatieLayout layout, ui.Image? photo) async {
          if (fail) {
            return const XatieRenderFailed(
              XatieFailure(XatieFailureCode.renderFailed),
            );
          }
          return XatieRendered(pngA);
        },
      );
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: renderer,
        saver: saver,
        sharer: sharer,
      );

      expect(renderer.calls, 1);
      expect(find.text('这张席帖没画出来，请重试'), findsOneWidget);
      expect(_key('xatie-retry-button'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(_saveButton(tester).onPressed, isNull, reason: '无成品不能存');
      expect(_shareButton(tester).onPressed, isNull, reason: '无成品不能分享');
      await tester.tap(_key('xatie-save-button'));
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      expect(saver.calls, 0);
      expect(sharer.calls, 0);

      fail = false;
      await tester.tap(_key('xatie-retry-button'));
      await tester.pumpAndSettle();
      expect(renderer.calls, 2);
      expect(find.text('这张席帖没画出来，请重试'), findsNothing);
      expect(_key('xatie-retry-button'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(_shownImageBytes(tester), orderedEquals(pngA));
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);
      expect(saver.calls, 0);
      expect(sharer.calls, 0);
    });

    testWidgets('渲染器抛异常：被收成渲染失败，同文案 + 可重试，不把异常甩到界面', (tester) async {
      var boom = true;
      final renderer = _FakeRenderer(
        (XatieCardData data, XatieLayout layout, ui.Image? photo) async {
          if (boom) throw StateError('ay-fake-render-boom');
          return XatieRendered(pngA);
        },
      );
      final saver = _FakeSaver();
      await _pumpPreview(
        tester,
        shop: _shop(),
        renderer: renderer,
        saver: saver,
        sharer: _FakeSharer(),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('这张席帖没画出来，请重试'), findsOneWidget);
      expect(_key('xatie-retry-button'), findsOneWidget);
      expect(_saveButton(tester).onPressed, isNull);
      expect(_shareButton(tester).onPressed, isNull);

      boom = false;
      await tester.tap(_key('xatie-retry-button'));
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsOneWidget);
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 换店与在途回调（F-06）', () {
    testWidgets('同一 State 换店：按新店重画并清旧反馈；旧店在途的存图/分享回来不污染新店', (tester) async {
      final shopA = _shop(id: 1, name: '甲店', note: '甲店的笔记。');
      final shopB = _shop(id: 2, name: '乙店', note: '乙店的笔记。');
      final renderer = _FakeRenderer(
        (XatieCardData data, XatieLayout layout, ui.Image? photo) async =>
            XatieRendered(data.shopName == '甲店' ? pngA : pngB),
      );
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      const pageKey = ValueKey<String>('same-preview-state');

      await _pumpPreview(
        tester,
        key: pageKey,
        shop: shopA,
        renderer: renderer,
        saver: saver,
        sharer: sharer,
      );
      expect(renderer.seen.map((XatieCardData d) => d.shopName), <String>['甲店']);
      expect(_shownImageBytes(tester), orderedEquals(pngA));

      // 先制造一条旧店的成功反馈。
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), '已存进相册。');
      expect(saver.calls, 1);

      // 旧店存图在途，然后切到乙店。
      final pendingSave = Completer<XatieSaveOutcome>();
      saver.handler = (Uint8List png, String name) => pendingSave.future;
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      expect(saver.calls, 2);
      expect(_saveButton(tester).onPressed, isNull);

      await tester.pumpWidget(
        _app(
          XatiePreviewPage(
            key: pageKey,
            shop: shopB,
            photoSource: const XatieEmptyPhotoSource(),
            renderer: renderer,
            saver: saver,
            sharer: sharer,
            now: _fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(renderer.seen.map((XatieCardData d) => d.shopName), <String>['甲店', '乙店']);
      expect(renderer.calls, 2);
      expect(find.byType(XatiePreviewPage), findsOneWidget);
      expect(_shownImageBytes(tester), orderedEquals(pngB), reason: '应显示乙店的新成品');
      expect(_feedbackText(tester), isEmpty, reason: '换店后旧反馈要清掉');
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);

      // 甲店那次在途存图现在才回来（成功）：不得写进乙店。
      pendingSave.complete(const XatieSaveSuccess(displayName: _expectedName));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), isEmpty, reason: '旧店回调污染了乙店反馈');
      expect(find.text('已存进相册。'), findsNothing);
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shownImageBytes(tester), orderedEquals(pngB));
      expect(saver.calls, 2);

      // 乙店自己能正常存图，证明确实恢复可用而非卡在旧在途态。
      saver.handler = (Uint8List png, String name) async =>
          XatieSaveSuccess(displayName: name);
      await tester.tap(_key('xatie-save-button'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(saver.calls, 3);
      expect(saver.pngs.last, orderedEquals(pngB));
      expect(_feedbackText(tester), '已存进相册。');

      // 分享侧同样：乙店在途分享（将失败）时切回甲店，旧失败不得写到甲店。
      final pendingShare = Completer<XatieShareOutcome>();
      sharer.handler = (Uint8List png, String name) => pendingShare.future;
      await tester.tap(_key('xatie-share-button'));
      await tester.pump();
      expect(sharer.calls, 1);
      expect(sharer.pngs.last, orderedEquals(pngB));
      expect(_saveButton(tester).onPressed, isNull);

      await tester.pumpWidget(
        _app(
          XatiePreviewPage(
            key: pageKey,
            shop: shopA,
            photoSource: const XatieEmptyPhotoSource(),
            renderer: renderer,
            saver: saver,
            sharer: sharer,
            now: _fixedNow,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(renderer.calls, 3);
      expect(renderer.seen.last.shopName, '甲店');
      expect(_shownImageBytes(tester), orderedEquals(pngA));
      expect(_feedbackText(tester), isEmpty);

      pendingShare.complete(
        const XatieShareFailed(XatieFailure(XatieFailureCode.shareFailed)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_feedbackText(tester), isEmpty, reason: '旧店分享失败污染了甲店反馈');
      expect(_feedbackColor(tester), isNot(AppColors.danger));
      expect(_saveButton(tester).onPressed, isNotNull);
      expect(_shareButton(tester).onPressed, isNotNull);
    });
  });

  // -------------------------------------------------------------------------
  group('XatiePreviewPage · 反复进出与尺寸变化（F-07）', () {
    testWidgets('10 次进出轮换 5 种尺寸（含横屏），开着时再转屏：不抛异常、不卡死、不触发存发', (tester) async {
      final renderer = _okRenderer(pngA);
      final saver = _FakeSaver();
      final sharer = _FakeSharer();
      final navKey = GlobalKey<NavigatorState>();
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWarmTheme(),
          navigatorKey: navKey,
          home: const Scaffold(body: Center(child: Text('宿主页'))),
        ),
      );
      await tester.pumpAndSettle();

      const sizes = <Size>[
        Size(390, 844),
        Size(360, 640),
        Size(412, 915),
        Size(320, 568),
        Size(844, 390),
      ];
      const rounds = 10;
      for (var i = 0; i < rounds; i++) {
        await tester.binding.setSurfaceSize(sizes[i % sizes.length]);
        await tester.pump();

        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => XatiePreviewPage(
              key: ValueKey<String>('run-$i'),
              shop: _shop(),
              photoSource: const XatieEmptyPhotoSource(),
              renderer: renderer,
              saver: saver,
              sharer: sharer,
              now: _fixedNow,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '第 $i 次进入尺寸 ${sizes[i % sizes.length]}');
        expect(find.byType(XatiePreviewPage), findsOneWidget);
        expect(find.byType(Image), findsOneWidget);
        expect(_shownImageBytes(tester), orderedEquals(pngA));
        expect(_saveButton(tester).onPressed, isNotNull);
        expect(_shareButton(tester).onPressed, isNotNull);

        if (i == 0) {
          // 页面开着时从竖屏转横屏再转回：状态与成品保持。
          await tester.binding.setSurfaceSize(const Size(844, 390));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '开着转横屏抛异常');
          expect(find.byType(Image), findsOneWidget);
          expect(_shownImageBytes(tester), orderedEquals(pngA));
          expect(_saveButton(tester).onPressed, isNotNull);
          await tester.binding.setSurfaceSize(const Size(390, 844));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '转回竖屏抛异常');
          expect(_saveButton(tester).onPressed, isNotNull);
        }

        navKey.currentState!.pop();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '第 $i 次返回后');
        expect(find.byType(XatiePreviewPage), findsNothing);
        expect(find.text('宿主页'), findsOneWidget);
      }

      expect(renderer.calls, rounds, reason: '每次进入重画一张，不泄漏不叠画');
      expect(saver.calls, 0);
      expect(sharer.calls, 0);
    });
  });
}
