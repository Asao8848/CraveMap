// v0.7.0 回味页表现层验收（V52/V53/V54/V55/V56/V57）。
// 只用合成内存库、合成文字与临时图片目录；不改生产代码、不碰真机、不写真实记录。
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/core/theme.dart';
import 'package:food_map/data/dish_photo_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';
import 'package:food_map/screens/recall_page.dart';

import 'support/fakes.dart';

ValueKey<String> _k(String value) => ValueKey<String>(value);

class _ScriptedRandom implements math.Random {
  _ScriptedRandom(this.pick);

  int pick;

  @override
  int nextInt(int max) {
    if (max <= 0) throw StateError('nextInt bound must be positive: $max');
    return pick % max;
  }

  @override
  bool nextBool() => throw UnimplementedError('not used');

  @override
  double nextDouble() => throw UnimplementedError('not used');
}

int _runSeq = 0;

Future<void> _pumpRecall(
  WidgetTester tester,
  ShopStore store, {
  math.Random? random,
  DishPhotoStore? photoStore,
  Size size = const Size(900, 1500),
  double textScale = 1.0,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildWarmTheme(),
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: RecallPage(
        key: ValueKey<String>('v070-recall-run-${_runSeq++}'),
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
    .map((Text text) => text.data ?? text.textSpan?.toPlainText() ?? '')
    .toList(growable: false);

/// 约 [target] 字符的长笔记：换行、空行、emoji、连续空格、首尾锚点。
String _longNote(int target, String tag) {
  const chunks = <String>[
    '趁热吃，汤头很稳。\n',
    '\n',
    '老板娘说今天的葱花格外香，  ',
    '第二口还是原来的味道，🍜  ',
    '「下次还来」——真的。',
    '\n',
  ];
  final buffer = StringBuffer('【$tag笔记开头】');
  var index = 0;
  while (buffer.length < target) {
    buffer.write(chunks[index % chunks.length]);
    index++;
  }
  buffer.write('【$tag笔记结尾】✅');
  return buffer.toString();
}

Color? _resolve(WidgetStateProperty<Color?>? property) =>
    property?.resolve(const <WidgetState>{});

Color? _firstOpaqueColor(Decoration? decoration) {
  if (decoration is! BoxDecoration) return null;
  final gradient = decoration.gradient;
  if (gradient != null && gradient.colors.isNotEmpty) {
    return gradient.colors.first;
  }
  final color = decoration.color;
  if (color != null && color.a > 0.01) return color;
  return null;
}

/// 按钮实际可见的底色：优先 style，其次后代 BoxDecoration / Material。
Color? _buttonFill(WidgetTester tester, Finder button) {
  final widget = tester.widget(button);
  ButtonStyle? style;
  if (widget is ButtonStyleButton) style = widget.style;
  final fromStyle = _resolve(style?.backgroundColor);
  if (fromStyle != null && fromStyle.a > 0.01) return fromStyle;
  for (final box in tester.widgetList<DecoratedBox>(
    find.descendant(of: button, matching: find.byType(DecoratedBox)),
  )) {
    final color = _firstOpaqueColor(box.decoration);
    if (color != null) return color;
  }
  for (final material in tester.widgetList<Material>(
    find.descendant(of: button, matching: find.byType(Material)),
  )) {
    final color = material.color;
    if (color != null && color.a > 0.01) return color;
  }
  return null;
}

Color? _buttonForeground(WidgetTester tester, Finder button) {
  final widget = tester.widget(button);
  if (widget is ButtonStyleButton) {
    final fromStyle = _resolve(widget.style?.foregroundColor);
    if (fromStyle != null) return fromStyle;
  }
  final icons = tester.widgetList<Icon>(
    find.descendant(of: button, matching: find.byType(Icon)),
  );
  for (final icon in icons) {
    if (icon.color != null) return icon.color;
  }
  return null;
}

bool _hasBorder(WidgetTester tester, Finder button) {
  final widget = tester.widget(button);
  if (widget is ButtonStyleButton) {
    final side = widget.style?.side?.resolve(const <WidgetState>{});
    if (side != null && side.width > 0 && side.style != BorderStyle.none) {
      return true;
    }
  }
  for (final box in tester.widgetList<DecoratedBox>(
    find.descendant(of: button, matching: find.byType(DecoratedBox)),
  )) {
    final decoration = box.decoration;
    if (decoration is BoxDecoration) {
      if (decoration.border != null) return true;
    }
  }
  return false;
}

Color? _ancestorFill(WidgetTester tester, Finder target) {
  Color? found;
  tester.element(target).visitAncestorElements((Element element) {
    final widget = element.widget;
    Color? candidate;
    if (widget is DecoratedBox) {
      candidate = _firstOpaqueColor(widget.decoration);
    } else if (widget is Material) {
      final color = widget.color;
      if (color != null && color.a > 0.01) candidate = color;
    }
    if (candidate != null) {
      found = candidate;
      return false;
    }
    return true;
  });
  return found;
}

bool _isRedStamp(Color color) =>
    color.r > color.g && color.r > color.b && color.r > 0.50;

bool _isGreenStamp(Color color) =>
    color.g > color.r && color.g > color.b && color.g > 0.35;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v0.7.0 回味页表现层', () {
    testWidgets('V53 主次按钮只换样式不换类型：next 仍 OutlinedButton 实底浅字＋刷新图标；xatie 仍 FilledButton 透明/纸底墨字描边＋书签图标', (
      tester,
    ) async {
      final store = MemoryShopStore(<Shop>[
        Shop(id: 1, name: '合成店一', verdict: 3, note: '合成笔记一'),
        Shop(id: 2, name: '合成店二', verdict: 2, note: '合成笔记二'),
      ]);
      await _pumpRecall(tester, store, random: _ScriptedRandom(0));

      final nextFinder = find.byKey(_k('recall-next-button'));
      final xatieFinder = find.byKey(_k('recall-xatie-button'));
      expect(nextFinder, findsOneWidget);
      expect(xatieFinder, findsOneWidget);
      // 控件类型锁死，旧测依赖，不随样式调整。
      expect(tester.widget(nextFinder), isA<OutlinedButton>());
      expect(tester.widget(xatieFinder), isA<FilledButton>());
      expect(nextFinder.hitTestable(), findsOneWidget);
      expect(xatieFinder.hitTestable(), findsOneWidget);

      final nextFill = _buttonFill(tester, nextFinder);
      expect(nextFill, isNotNull, reason: '主按钮必须有可见实底（陶土暖色）');
      expect(nextFill!.a, greaterThan(0.95));
      expect(
        _isRedStamp(nextFill),
        isTrue,
        reason: 'next 底色应为陶土暖色，实际 $nextFill',
      );
      final nextFg = _buttonForeground(tester, nextFinder);
      expect(nextFg, isNotNull, reason: 'next 必须显式指定浅色/白字前景');
      expect(nextFg!.computeLuminance(), greaterThan(0.55),
          reason: 'next 前景应为浅色/白字，实际 $nextFg');

      final xatieFill = _buttonFill(tester, xatieFinder);
      if (xatieFill != null) {
        expect(
          xatieFill.a < 0.15 || xatieFill.computeLuminance() > 0.80,
          isTrue,
          reason: 'xatie 应为透明或纸底，实际 $xatieFill',
        );
      }
      final xatieFg = _buttonForeground(tester, xatieFinder);
      expect(xatieFg, isNotNull, reason: 'xatie 必须显式指定墨棕深字前景');
      expect(xatieFg!.computeLuminance(), lessThan(0.35),
          reason: 'xatie 前景应为墨棕深字，实际 $xatieFg');
      expect(_hasBorder(tester, xatieFinder), isTrue,
          reason: 'xatie 应有可见墨棕描边');

      final refreshIcons = <IconData>{
        Icons.refresh,
        Icons.refresh_rounded,
        Icons.autorenew,
        Icons.autorenew_rounded,
        Icons.cached,
        Icons.cached_rounded,
        Icons.replay,
        Icons.replay_rounded,
        Icons.loop,
        Icons.loop_rounded,
      };
      final bookmarkIcons = <IconData>{
        Icons.bookmark,
        Icons.bookmark_border,
        Icons.bookmark_outlined,
        Icons.bookmark_rounded,
        Icons.bookmark_add,
        Icons.bookmark_add_outlined,
        Icons.bookmark_add_rounded,
        Icons.turned_in,
        Icons.turned_in_not,
      };
      final nextIcons = tester
          .widgetList<Icon>(
            find.descendant(of: nextFinder, matching: find.byType(Icon)),
          )
          .map((Icon icon) => icon.icon)
          .toList();
      final xatieIcons = tester
          .widgetList<Icon>(
            find.descendant(of: xatieFinder, matching: find.byType(Icon)),
          )
          .map((Icon icon) => icon.icon)
          .toList();
      expect(nextIcons.any(refreshIcons.contains), isTrue,
          reason: 'next 应有刷新类图标，实际 $nextIcons');
      expect(xatieIcons.any(bookmarkIcons.contains), isTrue,
          reason: 'xatie 应有书签类图标，实际 $xatieIcons');
    });

    testWidgets('V54 馋度印章：文案仍取 verdictLabel，还馋朱砂红、对味橄榄绿，无馋度不画印', (
      tester,
    ) async {
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '合成朱砂店',
            verdict: 3,
            dishes: <Dish>[
              Dish(id: 1, name: '合成橄榄菜', verdict: 2),
              Dish(id: 2, name: '合成无档菜'),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
      );
      expect(find.text(verdictLabel(3)!), findsOneWidget);
      expect(find.text(verdictLabel(2)!), findsOneWidget);
      expect(_allTextStrings(tester), isNot(contains('null')));

      final redFill = _ancestorFill(tester, find.text(verdictLabel(3)!).first);
      final greenFill = _ancestorFill(tester, find.text(verdictLabel(2)!).first);
      expect(redFill, isNotNull, reason: '还馋印应有可见朱砂底色');
      expect(greenFill, isNotNull, reason: '对味印应有可见橄榄绿底色');
      expect(redFill, isNot(equals(AppColors.primary)),
          reason: '还馋不应再使用旧橙胶囊主色');
      expect(_isRedStamp(redFill!), isTrue,
          reason: '还馋应为朱砂红系，实际 $redFill');
      expect(_isGreenStamp(greenFill!), isTrue,
          reason: '对味应为橄榄绿系，实际 $greenFill');

      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 2,
            name: '合成无档店',
            dishes: <Dish>[Dish(id: 3, name: '合成无档菜二')],
          ),
        ]),
        random: _ScriptedRandom(0),
      );
      final texts = _allTextStrings(tester);
      for (final label in verdictLabels.values) {
        expect(texts, isNot(contains(label)), reason: '无馋度不应画出 $label');
      }
    });

    testWidgets('V55 无照片店走题签不套空框：无 Image、无占位词，日期店名都在', (
      tester,
    ) async {
      final createdAt = DateTime(2026, 12, 30, 12).millisecondsSinceEpoch;
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '合成无照题签店',
            verdict: 3,
            createdAt: createdAt,
            dishes: <Dish>[Dish(id: 1, name: '合成菜', note: '合成菜笔记')],
          ),
        ]),
        random: _ScriptedRandom(0),
      );
      expect(find.byType(Image), findsNothing);
      expect(find.byKey(_k('recall-photo-table')), findsNothing);
      expect(find.byKey(_k('recall-photo-dish-0')), findsNothing);
      expect(_shownShop(tester), '合成无照题签店');
      expect(find.text('2026.12.30'), findsOneWidget);
      for (final placeholder in <String>['暂无照片', '未设置', '无图', 'null']) {
        expect(
          _allTextStrings(tester).where((String t) => t.contains(placeholder)),
          isEmpty,
          reason: '无照题签不得出现占位词 $placeholder',
        );
      }
    });

    testWidgets('V55 坏图（0 字节/乱码/缺文件）不抛异常、不出破图，按无图降级', (
      tester,
    ) async {
      // 只用同步文件系统调用建临时夹具；真实异步解码放到 runAsync 里跑完。
      final docs = Directory.systemTemp.createTempSync('v070_bad_photo_');
      addTearDown(() {
        // 兜底：正文已尽力清完；若仍被解码器短暂占用，不因清尾把用例判红。
        try {
          if (docs.existsSync()) docs.deleteSync(recursive: true);
        } catch (_) {}
      });
      final photos = Directory('${docs.path}${Platform.pathSeparator}photos')
        ..createSync(recursive: true);
      File('${photos.path}${Platform.pathSeparator}empty.png').writeAsBytesSync(
        <int>[],
      );
      File('${photos.path}${Platform.pathSeparator}garbage.png').writeAsStringSync(
        'not a png 🤖',
      );
      final photoStore = FileDishPhotoStore(documentsDirectory: docs);
      for (final path in <String>[
        'photos/empty.png',
        'photos/garbage.png',
        'photos/missing.png',
      ]) {
        await _pumpRecall(
          tester,
          MemoryShopStore(<Shop>[
            Shop(
              id: 1,
              name: '合成坏图店',
              tablePhotoPath: path,
              dishes: <Dish>[
                Dish(id: 1, name: '合成坏图菜', photoPath: path),
              ],
            ),
          ]),
          random: _ScriptedRandom(0),
          photoStore: photoStore,
        );
        // 旧链路自己读文件并 instantiateImageCodec 校验；让真实 I/O 在 runAsync 里收尾。
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(() async {
            await Future<void>.delayed(const Duration(milliseconds: 120));
          });
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect(tester.takeException(), isNull, reason: '坏图 $path 不得抛异常');
        expect(find.byType(Image), findsNothing, reason: '坏图 $path 应降级无图');
        expect(_shownShop(tester), '合成坏图店');
      }
      expect(docs.existsSync(), isTrue);
      // 拆树并在真实事件循环里等解码句柄释放后删净临时目录。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() async {
        for (var i = 0; i < 20 && docs.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          try {
            docs.deleteSync(recursive: true);
          } catch (_) {}
        }
      });
      expect(docs.existsSync(), isFalse, reason: '临时夹具目录应清干净');
    });

    testWidgets('V56 360×640 长店笔记＋长菜笔记：全文逐字在树、可滚到末字、底部纸筏固定可点不遮末字', (
      tester,
    ) async {
      final longShopNote = _longNote(520, '店');
      final longDishNote = _longNote(520, '菜');
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '合成长文店',
            verdict: 3,
            note: longShopNote,
            dishes: <Dish>[
              Dish(
                id: 1,
                name: '合成长文菜',
                verdict: 2,
                note: longDishNote,
              ),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
        size: const Size(360, 640),
      );
      expect(find.text(longShopNote), findsOneWidget);
      expect(find.text(longDishNote), findsOneWidget);
      expect(_allTextStrings(tester), contains(longShopNote));
      expect(_allTextStrings(tester), contains(longDishNote));

      final nextFinder = find.byKey(_k('recall-next-button'));
      final xatieFinder = find.byKey(_k('recall-xatie-button'));
      final nextRectBefore = tester.getRect(nextFinder);
      final xatieRectBefore = tester.getRect(xatieFinder);
      expect(nextFinder.hitTestable(), findsOneWidget);
      expect(xatieFinder.hitTestable(), findsOneWidget);

      final scroll = find.byKey(_k('recall-scroll'));
      for (var i = 0; i < 12; i++) {
        await tester.drag(scroll, const Offset(0, -320));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      final nextRectAfter = tester.getRect(nextFinder);
      final xatieRectAfter = tester.getRect(xatieFinder);
      expect(nextRectAfter.top, closeTo(nextRectBefore.top, 0.5),
          reason: '底部纸筏在滚动全程固定，不随正文滚走');
      expect(xatieRectAfter.top, closeTo(xatieRectBefore.top, 0.5));
      expect(nextFinder.hitTestable(), findsOneWidget);
      expect(xatieFinder.hitTestable(), findsOneWidget);

      final dishNoteFinder = find.text(longDishNote);
      expect(dishNoteFinder, findsOneWidget);
      final lastRect = tester.getRect(dishNoteFinder);
      final barTop = <double>[
        nextRectAfter.top,
        xatieRectAfter.top,
      ].reduce(math.min);
      expect(lastRect.bottom, lessThanOrEqualTo(barTop + 0.5),
          reason: '滚到底时末字不得被底部纸筏遮住：末字底 ${lastRect.bottom}，纸筏顶 $barTop');
    });

    testWidgets('V52/V56 360×640 大字体 1.5×/2.0×：不溢出、按钮仍在屏内可点', (
      tester,
    ) async {
      for (final scale in <double>[1.5, 2.0]) {
        await _pumpRecall(
          tester,
          MemoryShopStore(<Shop>[
            Shop(
              id: 1,
              name: '合成大字店',
              verdict: 3,
              note: '合成大字笔记，看纸笺是否撑得住。',
              dishes: <Dish>[
                Dish(id: 1, name: '合成大字菜', verdict: 2, note: '合成菜笔记'),
              ],
            ),
          ]),
          random: _ScriptedRandom(0),
          size: const Size(360, 640),
          textScale: scale,
        );
        expect(tester.takeException(), isNull, reason: 'textScale=$scale 不得溢出');
        for (final key in <String>[
          'recall-next-button',
          'recall-xatie-button',
        ]) {
          final finder = find.byKey(_k(key));
          expect(finder, findsOneWidget, reason: 'textScale=$scale $key 应存在');
          final rect = tester.getRect(finder);
          expect(rect.left, greaterThanOrEqualTo(-0.5), reason: '$key 越左界');
          expect(rect.right, lessThanOrEqualTo(360.5), reason: '$key 越右界');
          expect(rect.top, greaterThanOrEqualTo(-0.5), reason: '$key 越上界');
          expect(rect.bottom, lessThanOrEqualTo(640.5),
              reason: 'textScale=$scale $key 越下界：$rect');
          expect(finder.hitTestable(), findsOneWidget,
              reason: 'textScale=$scale $key 应可点');
        }
      }
    });

    testWidgets('V57 空库仍原两句：不加按钮不加「去记一笔」，装饰不产生新 Text、不出 Image', (
      tester,
    ) async {
      await _pumpRecall(
        tester,
        MemoryShopStore(),
        random: _ScriptedRandom(0),
      );
      final texts = _allTextStrings(tester);
      expect(texts, contains('这里还没有能翻的店。'));
      expect(texts, contains('记下的店，会在这里等你回头翻。'));
      expect(find.byKey(_k('recall-next-button')), findsNothing);
      expect(find.byKey(_k('recall-xatie-button')), findsNothing);
      expect(find.text('去记一笔'), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.textContaining('十家'), findsNothing);
      expect(find.textContaining('回味，开了'), findsNothing);
    });
  });
}
