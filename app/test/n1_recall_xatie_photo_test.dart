// N1「回味」独立验收：留一帖传参、同席人不出门、照片归属/越界、假字、拦网、连点（B42–B49）。
// 只用合成数据、内存库与系统临时目录；不碰真机、不写真实记录、不读真实照片。
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/core/geo.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/data/dish_photo_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';
import 'package:food_map/screens/recall_page.dart';
import 'package:food_map/screens/xatie_preview_page.dart';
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

int _seq = 0;
int _runSeq = 0;

ValueKey<String> _k(String value) => ValueKey<String>(value);

late Uint8List _tablePng;
late Uint8List _dishPngA;
late Uint8List _dishPngB;

String _join(Directory dir, String name) =>
    '${dir.path}${Platform.pathSeparator}$name';

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _ScriptedRandom implements math.Random {
  _ScriptedRandom(this.pick);

  int pick;
  final List<int> bounds = <int>[];

  @override
  int nextInt(int max) {
    bounds.add(max);
    if (max <= 0) throw StateError('nextInt bound must be positive: $max');
    return pick % max;
  }

  @override
  bool nextBool() => throw UnimplementedError('not used');

  @override
  double nextDouble() => throw UnimplementedError('not used');
}

class _CaptureRenderer implements XatieRenderer {
  _CaptureRenderer(this.png);

  final Uint8List png;
  final List<XatieCardData> seen = <XatieCardData>[];

  @override
  Future<XatieRenderOutcome> render({
    required XatieCardData data,
    required XatieLayout layout,
    ui.Image? photo,
  }) async {
    seen.add(data);
    return XatieRendered(png);
  }
}

class _NoopSaver implements XatieGallerySaver {
  int calls = 0;

  @override
  Future<XatieSaveOutcome> save(
    Uint8List png, {
    required String displayName,
  }) async {
    calls++;
    return XatieSaveSuccess(displayName: displayName);
  }
}

class _NoopSharer implements XatieSharer {
  int calls = 0;

  @override
  Future<XatieShareOutcome> share(
    Uint8List png, {
    required String displayName,
  }) async {
    calls++;
    return const XatieShareSucceeded();
  }
}

class _SpyPhotoStore extends FileDishPhotoStore {
  _SpyPhotoStore({required super.documentsDirectory});

  final List<String?> asked = <String?>[];

  @override
  String? localPath(String? relativePath) {
    asked.add(relativePath);
    return super.localPath(relativePath);
  }
}

class _DelayedStore implements ShopStore {
  _DelayedStore(this.inner);

  final MemoryShopStore inner;
  final List<Completer<List<Shop>>> pending = <Completer<List<Shop>>>[];
  int calls = 0;

  @override
  Future<List<Shop>> getShops() {
    calls++;
    final completer = Completer<List<Shop>>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<Shop?> getShop(int id) => inner.getShop(id);

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) => inner.getNearbyShops(origin: origin, radiusMeters: radiusMeters);

  @override
  Future<int> addShop(Shop shop) => inner.addShop(shop);

  @override
  Future<void> updateShop(Shop shop) => inner.updateShop(shop);

  @override
  Future<void> deleteShop(int id) => inner.deleteShop(id);
}

class _TrapHttpClient implements HttpClient {
  _TrapHttpClient(this.calls);

  final List<String> calls;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    calls.add('HttpClient.${invocation.memberName}');
    throw StateError('B48 拦网：生产代码尝试发起网络请求');
  }
}

class _TrapHttpOverrides extends HttpOverrides {
  _TrapHttpOverrides(this.calls);

  final List<String> calls;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _TrapHttpClient(calls);
}

Future<void> _pumpRecall(
  WidgetTester tester,
  ShopStore store, {
  math.Random? random,
  DishPhotoStore? photoStore,
  Size size = const Size(900, 1500),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWarmTheme(),
      home: RecallPage(
        key: ValueKey<String>('recall-run-${_runSeq++}'),
        store: store,
        random: random,
        photoStore: photoStore,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  expect(tester.takeException(), isNull, reason: '首屏不应抛异常');
}

String _shownShop(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_k('recall-shop-name'))).data!;

List<String> _allTextStrings(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((text) => text.data ?? '')
    .where((text) => text.isNotEmpty)
    .toList(growable: false);

/// live 绑定下等真实 I/O／解码推进，再泵一帧把 setState 画出来。
Future<void> _letIoRun(
  WidgetTester tester, {
  int steps = 16,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < steps; i++) {
    await Future<void>.delayed(step);
    await tester.pump();
  }
}

Future<void> _waitForWidget(
  WidgetTester tester,
  Finder finder, {
  int tries = 160,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < tries; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await Future<void>.delayed(step);
    await tester.pump();
  }
}

/// live 绑定下路由退场动画走真实时间：等目标从树上消失，等不到返回 false。
Future<bool> _waitForNoWidget(
  WidgetTester tester,
  Finder finder, {
  int tries = 200,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < tries; i++) {
    if (finder.evaluate().isEmpty) return true;
    await Future<void>.delayed(step);
    await tester.pump();
  }
  return finder.evaluate().isEmpty;
}

Future<Directory> _tempDocs(String tag) async {
  final dir = await Directory.systemTemp.createTemp('n1_recall_${tag}_');
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  await Directory(_join(dir, 'photos')).create(recursive: true);
  return dir;
}

Future<void> _writeFile(Directory dir, String name, List<int> bytes) async {
  await File(_join(dir, name)).writeAsBytes(bytes, flush: true);
}

Future<void> _pumpPreview(
  WidgetTester tester, {
  required Shop shop,
  required _CaptureRenderer renderer,
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWarmTheme(),
      home: XatiePreviewPage(
        key: ValueKey<String>('n1-preview-${_seq++}'),
        shop: shop,
        photoSource: const XatieEmptyPhotoSource(),
        renderer: renderer,
        saver: _NoopSaver(),
        sharer: _NoopSharer(),
        now: () => DateTime(2026, 12, 29, 13, 0, 0),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  // 席帖预览 prepare 真实依赖 FontLoader（引擎侧异步）与 Image.memory 解码。
  // 与 N3 独立验收同一做法：live 绑定走真实事件循环，不改生产代码。
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await XatieFonts.ensureLoaded();
    _tablePng = File('test/fixtures/xatie/valid_1080x1440.png').readAsBytesSync();
    _dishPngA = File('test/fixtures/xatie/synth_dish_photo.png').readAsBytesSync();
    _dishPngB = File('test/fixtures/xatie/synth_table_photo.png').readAsBytesSync();
  });

  group('N1 留一帖 · 照片 · 对抗 B42–B49', () {
    testWidgets('B42 同席人只在回味页：fake 渲染入参、预览文字与 debugPrint 均无人名', (tester) async {
      const names = <String>['阿甲', '阿乙', '小明同学'];
      const shop = Shop(
        id: 4201,
        name: '同席小馆',
        verdict: 2,
        note: '汤热，面劲道。下次还来。',
        companions: names,
        dishes: <Dish>[
          Dish(id: 1, name: '牛肉面', verdict: 1, note: '肉给得足。'),
          Dish(id: 2, name: '凉拌木耳', verdict: 2),
        ],
        createdAt: 1766980800000,
      );

      // 1) 回味页本身确实显示同席人。
      await _pumpRecall(
        tester,
        MemoryShopStore(const <Shop>[shop]),
        random: _ScriptedRandom(0),
      );
      final recallTexts = _allTextStrings(tester);
      for (final name in names) {
        expect(recallTexts.where((t) => t == name), hasLength(1),
            reason: '回味页应显示同席人 $name');
      }

      // 2) 从回味页点「留一帖」进入预览：抓 debugPrint，确认页面文字无人名。
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message ?? '');
      };
      try {
        await tester.tap(find.byKey(_k('recall-xatie-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.byType(XatiePreviewPage), findsOneWidget);
        expect(tester.takeException(), isNull);
        final previewTexts = _allTextStrings(tester);
        for (final name in names) {
          expect(previewTexts.where((t) => t.contains(name)), isEmpty,
              reason: '预览页文字不应出现同席人 $name');
          expect(logs.where((line) => line.contains(name)), isEmpty,
              reason: 'debugPrint 不应出现同席人 $name');
        }
        debugPrint = originalDebugPrint;
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
      } finally {
        debugPrint = originalDebugPrint;
      }

      // 3) 注入 fake 渲染器抓席帖卡片入参：所有字段都不带同席人。
      final renderer = _CaptureRenderer(_tablePng);
      await _pumpPreview(tester, shop: shop, renderer: renderer);
      expect(renderer.seen, hasLength(1));
      final data = renderer.seen.single;
      expect(data.shopName, '同席小馆');
      expect(data.dishNames, <String>['牛肉面', '凉拌木耳']);
      expect(data.quote, contains('汤热'));
      expect(data.variant, XatieVariant.noPhoto);
      final cardStrings = <String>[
        data.shopName,
        data.dateText,
        data.quote,
        data.photoPath ?? '',
        data.verdict?.label ?? '',
        ...data.dishNames,
      ];
      for (final name in names) {
        expect(cardStrings.where((s) => s.contains(name)), isEmpty,
            reason: '席帖卡片入参不应出现同席人 $name');
        expect(_allTextStrings(tester).where((s) => s.contains(name)), isEmpty,
            reason: '成帖后的预览文字不应出现同席人 $name');
      }
      // 人头字段根本不在卡片数据模型上（编译期即约束）：卡片只吃店/菜/馋度/笔记摘句/照片/时间。
      expect(find.byKey(_k('recall-photo-table')), findsNothing,
          reason: '无照片店出 B 卡，不占位');
    });

    testWidgets('B43 留一帖总传当前这张 A/B；返回后回味页仍停在刚才那张', (tester) async {
      const shopA = Shop(
        id: 4301,
        name: '甲店',
        verdict: 1,
        note: '甲店笔记',
        tablePhotoPath: 'photos/a.png',
        dishes: <Dish>[Dish(id: 11, name: '甲菜', verdict: 1, note: '甲菜笔记')],
      );
      const shopB = Shop(
        id: 4302,
        name: '乙店',
        verdict: 3,
        note: '乙店笔记',
        dishes: <Dish>[
          Dish(id: 21, name: '乙菜一', verdict: 3),
          Dish(id: 22, name: '乙菜二', verdict: 0, note: '乙菜二笔记'),
        ],
      );
      final random = _ScriptedRandom(0);
      final photos = FileDishPhotoStore(
        documentsDirectory: await _tempDocs('b43'),
      );
      await _pumpRecall(
        tester,
        MemoryShopStore(const <Shop>[shopA, shopB]),
        random: random,
        photoStore: photos,
      );
      expect(_shownShop(tester), '甲店');

      await tester.tap(find.byKey(_k('recall-xatie-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.byType(XatiePreviewPage), findsOneWidget);
      final first = tester.widget<XatiePreviewPage>(find.byType(XatiePreviewPage));
      expect(first.shop.id, shopA.id);
      expect(first.shop.name, '甲店');
      expect(first.shop.dishes.map((d) => d.name).toList(), <String>['甲菜']);
      expect(first.shop.tablePhotoPath, 'photos/a.png');
      expect(identical(first.photoStore, photos), isTrue,
          reason: '照片源应原样传下去，不换一套读取逻辑');

      await tester.pageBack();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
      expect(
        await _waitForNoWidget(tester, find.byType(XatiePreviewPage)),
        isTrue,
        reason: '返回后预览页应退出路由',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(RecallPage), findsOneWidget);
      expect(_shownShop(tester), '甲店', reason: '返回后仍停在刚才那张');

      await tester.tap(find.byKey(_k('recall-next-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(_shownShop(tester), '乙店');
      expect(find.byKey(_k('recall-photo-table')), findsNothing,
          reason: '乙店无同席照，不拿甲店照片顶');

      await tester.tap(find.byKey(_k('recall-xatie-button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      final second = tester.widget<XatiePreviewPage>(find.byType(XatiePreviewPage));
      expect(second.shop.id, shopB.id);
      expect(second.shop.name, '乙店');
      expect(second.shop.dishes.map((d) => d.name).toList(), <String>['乙菜一', '乙菜二']);
      expect(second.shop.tablePhotoPath, isNull);

      await tester.pageBack();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
      expect(
        await _waitForNoWidget(tester, find.byType(XatiePreviewPage)),
        isTrue,
        reason: '第二次返回后预览页应退出路由',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(_shownShop(tester), '乙店');
      expect(tester.takeException(), isNull);
    });

    testWidgets('B45 正常照片归属：同席照在店名上方、菜图各随各菜、无图不占位、原文件零改动', (tester) async {
      expect(_sameBytes(_tablePng, _dishPngA), isFalse);
      expect(_sameBytes(_dishPngA, _dishPngB), isFalse);
      expect(_sameBytes(_tablePng, _dishPngB), isFalse);
      final docs = await _tempDocs('b45');
      final photos = Directory(_join(docs, 'photos'));
      await _writeFile(photos, 't.png', _tablePng);
      await _writeFile(photos, 'd0.png', _dishPngA);
      await _writeFile(photos, 'd1.png', _dishPngB);
      final before = <String, List<int>>{
        for (final name in <String>['t.png', 'd0.png', 'd1.png'])
          name: File(_join(photos, name)).readAsBytesSync(),
      };
      final store = FileDishPhotoStore(documentsDirectory: docs);
      const shop = Shop(
        id: 4501,
        name: '三图小馆',
        note: '同席照与两道菜各有各的图。',
        tablePhotoPath: 'photos/t.png',
        dishes: <Dish>[
          Dish(id: 1, name: '有图菜一', photoPath: 'photos/d0.png'),
          Dish(id: 2, name: '无图菜二'),
          Dish(id: 3, name: '有图菜三', photoPath: 'photos/d1.png'),
        ],
      );
      await _pumpRecall(
        tester,
        MemoryShopStore(const <Shop>[shop]),
        random: _ScriptedRandom(0),
        photoStore: store,
      );
      final tableFinder = find.byKey(_k('recall-photo-table'));
      final dish0Finder = find.byKey(_k('recall-photo-dish-0'));
      final dish2Finder = find.byKey(_k('recall-photo-dish-2'));
      await _waitForWidget(tester, dish2Finder);
      expect(tableFinder, findsOneWidget);
      expect(dish0Finder, findsOneWidget);
      expect(dish2Finder, findsOneWidget);
      expect(find.byKey(_k('recall-photo-dish-1')), findsNothing,
          reason: '无图菜不渲染图区');
      expect(find.byType(Image), findsNWidgets(3), reason: '只有三张真图，无破图占位');
      expect(tester.takeException(), isNull);

      Uint8List shownBytes(Finder finder) {
        final image = tester.widget<Image>(finder);
        expect(image.image, isA<MemoryImage>());
        return (image.image as MemoryImage).bytes;
      }

      expect(_sameBytes(shownBytes(tableFinder), _tablePng), isTrue,
          reason: '同席照位显示且只显示 photos/t.png');
      expect(_sameBytes(shownBytes(dish0Finder), _dishPngA), isTrue,
          reason: '菜一跟菜一图');
      expect(_sameBytes(shownBytes(dish2Finder), _dishPngB), isTrue,
          reason: '菜三跟菜三图');
      expect(_sameBytes(shownBytes(dish2Finder), _dishPngA), isFalse);

      expect(
        find.descendant(
          of: find.byKey(_k('recall-dish-0')),
          matching: dish0Finder,
        ),
        findsOneWidget,
        reason: '菜一图在菜一卡片内',
      );
      expect(
        find.descendant(
          of: find.byKey(_k('recall-dish-2')),
          matching: dish2Finder,
        ),
        findsOneWidget,
        reason: '菜三图在菜三卡片内',
      );
      expect(
        tester.getTopLeft(tableFinder).dy <
            tester.getTopLeft(find.byKey(_k('recall-shop-name'))).dy,
        isTrue,
        reason: '同席照在店名上方',
      );
      expect(
        tester.getTopLeft(tableFinder).dy <
            tester.getTopLeft(find.byKey(_k('recall-dish-0'))).dy,
        isTrue,
        reason: '同席照不在任何一道菜里',
      );
      expect(
        tester.getTopLeft(dish0Finder).dy <
            tester.getTopLeft(find.text('有图菜一')).dy,
        isTrue,
      );
      expect(
        tester.getTopLeft(dish2Finder).dy <
            tester.getTopLeft(find.text('有图菜三')).dy,
        isTrue,
      );

      // 只读：photos 清单、各文件字节与文档目录清单都不变。
      final afterNames = docs
          .listSync(recursive: true)
          .map((e) => e.path)
          .toList()
        ..sort();
      expect(afterNames, <String>[
        _join(docs, 'photos'),
        _join(photos, 'd0.png'),
        _join(photos, 'd1.png'),
        _join(photos, 't.png'),
      ]..sort());
      for (final entry in before.entries) {
        expect(
          _sameBytes(
            File(_join(photos, entry.key)).readAsBytesSync(),
            Uint8List.fromList(entry.value),
          ),
          isTrue,
          reason: '只读打开不改写 ${entry.key}',
        );
      }
    });

    testWidgets('B46 坏图/0字节/缺文件/目录/越界路径全按无图：文字照常、不抛异常、不出破图、不读圈外', (tester) async {
      final docs = await _tempDocs('b46');
      final photos = Directory(_join(docs, 'photos'));
      await _writeFile(photos, 'zero.png', const <int>[]);
      await _writeFile(
        photos,
        'bad.png',
        List<int>.generate(96, (i) => (i * 37 + 11) & 0xFF),
      );
      await Directory(_join(photos, 'dir.png')).create();
      // 圈外诱饵：真实有效 PNG，若越界被读就会显示出来。
      final secret = File(_join(docs, 'secret.png'));
      await secret.writeAsBytes(_tablePng, flush: true);
      final spy = _SpyPhotoStore(documentsDirectory: docs);
      final shop = Shop(
        id: 4601,
        name: '坏图小馆',
        note: '文字照常完整显示。',
        createdAt: 1766980800000,
        tablePhotoPath: 'photos/zero.png',
        dishes: <Dish>[
          const Dish(id: 1, name: '坏字节菜', photoPath: 'photos/bad.png', note: '菜笔记一'),
          const Dish(id: 2, name: '缺文件菜', photoPath: 'photos/missing.png', note: '菜笔记二'),
          const Dish(id: 3, name: '越界菜', photoPath: 'photos/../secret.png', note: '菜笔记三'),
          Dish(id: 4, name: '绝对路径菜', photoPath: secret.path, note: '菜笔记四'),
          const Dish(id: 5, name: '反斜杠菜', photoPath: 'photos/..\\secret.png', note: '菜笔记五'),
          const Dish(id: 6, name: '目录菜', photoPath: 'photos/dir.png', note: '菜笔记六'),
          const Dish(id: 7, name: '空引用菜', photoPath: '   ', note: '菜笔记七'),
          const Dish(id: 8, name: '正常对照菜', note: '菜笔记八'),
        ],
      );
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[shop]),
        random: _ScriptedRandom(0),
        photoStore: spy,
      );
      await _letIoRun(tester, steps: 24);
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing, reason: '八道菜加同席照全是坏/缺/越界，不应显示任何图');
      expect(find.byKey(_k('recall-photo-table')), findsNothing);
      for (var i = 0; i < 8; i++) {
        expect(find.byKey(_k('recall-photo-dish-$i')), findsNothing,
            reason: '菜 $i 不应有图');
      }
      final texts = _allTextStrings(tester);
      for (final expected in <String>[
        '坏图小馆',
        '文字照常完整显示。',
        '坏字节菜',
        '缺文件菜',
        '越界菜',
        '绝对路径菜',
        '反斜杠菜',
        '目录菜',
        '空引用菜',
        '正常对照菜',
        '菜笔记一',
        '菜笔记二',
        '菜笔记三',
        '菜笔记四',
        '菜笔记五',
        '菜笔记六',
        '菜笔记七',
        '菜笔记八',
      ]) {
        expect(texts.where((t) => t.contains(expected)), isNotEmpty,
            reason: '坏图不应影响文字：$expected');
      }
      for (final badWord in <String>[
        '图片加载失败',
        '加载失败',
        '破图',
        'secret.png',
        'photos/',
        'missing.png',
        'bad.png',
      ]) {
        expect(texts.where((t) => t.contains(badWord)), isEmpty,
            reason: '不应把路径或破图占位显示给用户：$badWord');
      }
      // 越界引用在进 localPath 之前就被安全校验挡掉；正常命名空间的才交给 store。
      expect(spy.asked.any((r) => r != null && r.contains('..')), isFalse);
      expect(spy.asked.any((r) => r != null && r.contains('\\')), isFalse);
      expect(spy.asked.where((r) => r == secret.path), isEmpty);
      expect(spy.asked.any((r) => r == 'photos/../secret.png'), isFalse);
      expect(spy.asked.any((r) => r == '   '), isFalse);
      expect(spy.asked, containsAll(<String>[
        'photos/zero.png',
        'photos/bad.png',
        'photos/missing.png',
        'photos/dir.png',
      ]));

      // 诱饵原件仍在且完好，未被删除或改写。
      expect(_sameBytes(secret.readAsBytesSync(), _tablePng), isTrue);
    });

    testWidgets('B46·symlink 真实符号链接指向圈外有效图：仍按无图，不读圈外', (tester) async {
      final docs = await _tempDocs('b46link');
      final photos = Directory(_join(docs, 'photos'));
      final secret = File(_join(docs, 'secret.png'));
      await secret.writeAsBytes(_tablePng, flush: true);
      final link = Link(_join(photos, 'link.png'));
      var created = false;
      try {
        link.createSync(secret.path);
        created = link.existsSync();
      } catch (error) {
        // ignore: avoid_print
        print('B46_SYMLINK_NOT_CREATED: $error');
      }
      if (!created) {
        // ignore: avoid_print
        print('B46_SYMLINK_NOT_CREATED: 当前环境不允许建符号链接，真实 symlink 一项记未验到');
        return;
      }
      // ignore: avoid_print
      print('B46_SYMLINK_CREATED: photos/link.png -> ${secret.path}');
      addTearDown(() {
        try {
          if (link.existsSync()) link.deleteSync();
        } catch (_) {}
      });
      final spy = _SpyPhotoStore(documentsDirectory: docs);
      const shop = Shop(
        id: 4611,
        name: '链接店',
        note: '链接指向圈外，也不该被读出来。',
        tablePhotoPath: 'photos/link.png',
        dishes: <Dish>[
          Dish(id: 1, name: '链接菜', photoPath: 'photos/link.png', note: '链接菜笔记'),
          Dish(id: 2, name: '普通菜', note: '普通菜笔记'),
        ],
      );
      await _pumpRecall(
        tester,
        MemoryShopStore(const <Shop>[shop]),
        random: _ScriptedRandom(0),
        photoStore: spy,
      );
      await _letIoRun(tester, steps: 24);
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsNothing,
          reason: '符号链接解析后落在 photos/ 之外，必须按无图');
      expect(find.byKey(_k('recall-photo-table')), findsNothing);
      expect(find.byKey(_k('recall-photo-dish-0')), findsNothing);
      expect(find.byKey(_k('recall-photo-dish-1')), findsNothing);
      final texts = _allTextStrings(tester);
      for (final expected in <String>['链接店', '链接菜', '链接菜笔记', '普通菜', '普通菜笔记']) {
        expect(texts.where((t) => t.contains(expected)), isNotEmpty);
      }
      expect(spy.asked.where((r) => r == 'photos/link.png'), isNotEmpty,
          reason: '命名空间合法，确实进到 canonical 检查这一步');
    });

    testWidgets('B47 空店只有真实字段，正常店不冒出未录入字段，无假字占位', (tester) async {
      final created = DateTime(2026, 1, 2, 0, 5).millisecondsSinceEpoch;
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(id: 4701, name: '只有名字的空店', createdAt: created),
        ]),
        random: _ScriptedRandom(0),
      );
      final emptyTexts = _allTextStrings(tester);
      expect(
        emptyTexts.toSet(),
        <String>{'回味', '只有名字的空店', '2026.01.02', '再翻一个', '留一帖'},
        reason: '空店除店名、日期、标题、按钮外不应多出任何字',
      );
      for (final word in <String>[
        '示例',
        '占位',
        '店名',
        '菜名',
        'Lorem',
        '暂无',
        'null',
        '未设置',
        '戳这里',
        '无同席',
        '未评价',
        '席有余人',
        '地址',
        '人均',
        '评分',
        '排行',
        '分类',
      ]) {
        expect(emptyTexts.where((t) => t.contains(word)), isEmpty,
            reason: '空店不应出现假字 $word');
      }
      expect(tester.takeException(), isNull);

      await _pumpRecall(
        tester,
        MemoryShopStore(const <Shop>[
          Shop(
            id: 4702,
            name: '只录了实有字段的店',
            verdict: 2,
            note: '只写了真实笔记。',
            dishes: <Dish>[
              Dish(id: 1, name: '只录了名字的菜', verdict: 1),
              Dish(id: 2, name: '带笔记的菜', verdict: 3, note: '这道的真实笔记。'),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
      );
      final normalTexts = _allTextStrings(tester);
      for (final expected in <String>[
        '只录了实有字段的店',
        '对味',
        '只写了真实笔记。',
        '只录了名字的菜',
        '解馋',
        '带笔记的菜',
        '还馋',
        '这道的真实笔记。',
      ]) {
        expect(normalTexts.where((t) => t.contains(expected)), isNotEmpty,
            reason: '实有内容应显示：$expected');
      }
      for (final word in <String>[
        '示例',
        '占位',
        '店名',
        '菜名',
        'Lorem',
        '暂无',
        'null',
        '未设置',
        '戳这里',
        '地址',
        '人均',
        '评分',
        '排行',
        '分类',
        '未评价',
        '无同席',
        '席有余人',
      ]) {
        expect(normalTexts.where((t) => t.contains(word)), isEmpty,
            reason: '未录入字段/假字不应冒出来：$word');
      }
      expect(find.byKey(_k('recall-shop-note')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B48 HTML/RTL/超长无空格串原样纯文本显示；打开→翻页→留一帖预览全程拦网零请求', (tester) async {
      const rawName = '<b>辣</b> & "汤" <script>alert(1)</script>';
      const rawNote = '第一行 <i>斜体</i> & "引号" <script>alert(2)</script> '
          'אבג مرحبا 你好 '
          'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
      const rawDish = '<img src=x onerror=alert(3)> 菜 & "名" مرحبا';
      final requests = <String>[];
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = _TrapHttpOverrides(requests);
      try {
        const shop = Shop(
          id: 4801,
          name: rawName,
          note: rawNote,
          dishes: <Dish>[
            Dish(id: 1, name: rawDish, verdict: 2, note: '菜笔记 <u>&amp;</u> שלום'),
          ],
        );
        await _pumpRecall(
          tester,
          MemoryShopStore(const <Shop>[shop]),
          random: _ScriptedRandom(0),
        );
        List<String> texts = _allTextStrings(tester);
        expect(texts, contains(rawName), reason: '店名应逐字原样，不解析标签');
        expect(texts, contains(rawNote), reason: '笔记应逐字原样');
        expect(texts, contains(rawDish));
        expect(texts, contains('菜笔记 <u>&amp;</u> שלום'));

        bool isWebOrPlatformView(Widget widget) {
          final type = widget.runtimeType.toString().toLowerCase();
          return type.contains('platformview') ||
              type.contains('webview') ||
              type.contains('htmlelementview');
        }

        expect(find.byWidgetPredicate(isWebOrPlatformView), findsNothing);
        expect(requests, isEmpty);

        await tester.tap(find.byKey(_k('recall-next-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        texts = _allTextStrings(tester);
        expect(texts, contains(rawName));
        expect(texts, contains(rawNote));
        expect(requests, isEmpty);

        await tester.tap(find.byKey(_k('recall-xatie-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(XatiePreviewPage), findsOneWidget);
        await tester.pumpAndSettle(
          const Duration(milliseconds: 50),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 30),
        );
        expect(tester.takeException(), isNull);
        expect(find.byWidgetPredicate(isWebOrPlatformView), findsNothing);
        expect(requests, isEmpty, reason: '留一帖预览全程不得发任何网络请求');
        expect(find.byType(CircularProgressIndicator), findsNothing,
            reason: '预览应已出结果（成功出图或产品自己的失败态），不挂在加载');

        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(RecallPage), findsOneWidget);
        expect(tester.takeException(), isNull);
        expect(requests, isEmpty, reason: '返回后仍零网络');
      } finally {
        HttpOverrides.global = previousOverrides;
      }
    });

    testWidgets('B49 延迟 store 下连点再翻一个 3 次：不重复发请求、不崩、不锁死，每次都换店', (tester) async {
      const a = Shop(id: 4901, name: '连点甲店');
      const b = Shop(id: 4902, name: '连点乙店');
      const c = Shop(id: 4903, name: '连点丙店');
      const names = <String>['连点甲店', '连点乙店', '连点丙店'];
      final inner = MemoryShopStore(const <Shop>[a, b, c]);
      final delayed = _DelayedStore(inner);
      await tester.binding.setSurfaceSize(const Size(900, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildWarmTheme(),
          home: RecallPage(
            key: ValueKey<String>('recall-run-${_runSeq++}'),
            store: delayed,
            random: _ScriptedRandom(1),
          ),
        ),
      );
      await tester.pump();
      expect(delayed.calls, 1, reason: '首翻挂起中');
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      delayed.pending[0].complete(await inner.getShops());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final first = _shownShop(tester);
      expect(names, contains(first));
      expect(tester.takeException(), isNull);

      // 第二翻尚未返回，连点 3 次。
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(_k('recall-next-button')));
        await tester.pump();
      }
      expect(delayed.calls, 2, reason: '翻页中连点只发一次请求，不堆叠多个页面');
      expect(find.byType(RecallPage), findsOneWidget);
      expect(find.byType(XatiePreviewPage), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing,
          reason: '已有上一张时不切成全屏转圈');
      expect(_shownShop(tester), first, reason: '等待期间仍显示上一张，不白屏');
      expect(delayed.pending, hasLength(2), reason: '未完成的请求不重复发');

      delayed.pending[1].complete(await inner.getShops());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final second = _shownShop(tester);
      expect(second, isNot(first), reason: '新一张绝不等于紧邻上一张');
      expect(names, contains(second), reason: '只在池内');
      expect(delayed.calls, 2);
      expect(tester.takeException(), isNull);

      // 不锁死：返回后还能正常再翻一次，且仍不等于上一张。
      await tester.tap(find.byKey(_k('recall-next-button')));
      await tester.pump();
      expect(delayed.calls, 3, reason: '前一次完成后按钮恢复可用');
      delayed.pending[2].complete(await inner.getShops());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final third = _shownShop(tester);
      expect(third, isNot(second));
      expect(names, contains(third));
      expect(tester.takeException(), isNull);
    });
  });
}
