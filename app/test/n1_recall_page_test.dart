// N1「回味」独立验收：回味页渲染、随机、空态、时区、长文、坏数据（B30–B41）。
// 只用合成内存库与合成数据；不碰真机、不写真实记录。
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';
import 'package:food_map/core/recall_unlock_store.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/data/dish_photo_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';
import 'package:food_map/screens/recall_page.dart';

import 'support/fakes.dart';

ValueKey<String> _k(String value) => ValueKey<String>(value);

/// 记录每次 nextInt 的 bound，并返回注入的 pick % max。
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

int _runSeq = 0;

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

Future<void> _tapNext(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('recall-next-button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  expect(tester.takeException(), isNull, reason: '翻页不应抛异常');
}

List<String> _allTextStrings(WidgetTester tester) {
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
      .toList(growable: false);
}

List<String> _textsInside(WidgetTester tester, Finder scope) {
  return tester
      .widgetList<Text>(
        find.descendant(of: scope, matching: find.byType(Text)),
      )
      .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '')
      .toList(growable: false);
}

/// 约 [target] 字符：换行、空行、emoji、连续空格、标点都有，首尾带可核对锚点。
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('N1 回味页渲染与边界 B30–B41', () {
    testWidgets('B30 池为全部店：10 家含纯空店，逐下标首翻都被抽中', (tester) async {
      final createdAt = DateTime(2026, 3, 9, 12).millisecondsSinceEpoch;
      final shops = <Shop>[
        Shop(id: 1, name: '纯空店', createdAt: createdAt),
        for (var i = 2; i <= 10; i++)
          Shop(
            id: i,
            name: '合成店$i',
            verdict: i % 4,
            note: '第 $i 家合成笔记',
            dishes: <Dish>[
              Dish(id: i * 10, name: '合成菜$i', verdict: i % 3),
            ],
            createdAt: createdAt,
          ),
      ];

      final seen = <int>{};
      for (var i = 0; i < shops.length; i++) {
        final rnd = _ScriptedRandom(i);
        await _pumpRecall(
          tester,
          MemoryShopStore(shops),
          random: rnd,
        );
        expect(_shownShop(tester), shops[i].name, reason: '注入 pick=$i');
        expect(rnd.bounds, <int>[10]);
        seen.add(i);

        if (i == 0) {
          final texts = _allTextStrings(tester);
          expect(texts, contains('纯空店'));
          expect(texts, contains('2026.03.09'));
          for (final word in <String>['null', '暂无', '未评价', '未设置', 'NaN']) {
            expect(
              texts.where((text) => text.contains(word)),
              isEmpty,
              reason: '空店不应出现 $word',
            );
          }
          expect(find.byKey(_k('recall-dish-0')), findsNothing);
          expect(find.byKey(_k('recall-shop-note')), findsNothing);
        }
      }
      expect(seen, hasLength(10), reason: '10 家全都被抽到过');
    });

    testWidgets('B31 均匀且不重复上一张：bound 先 3 后 2，换 r 可达其余分支', (
      tester,
    ) async {
      final names = <String>['A店', 'B店', 'C店'];
      final shops = <Shop>[
        for (var i = 0; i < names.length; i++)
          Shop(id: i + 1, name: names[i]),
      ];
      final rnd = _ScriptedRandom(0);
      await _pumpRecall(tester, MemoryShopStore(shops), random: rnd);

      final actual = <String>[_shownShop(tester)];
      final bounds = <int>[rnd.bounds.single];
      for (var i = 0; i < 6; i++) {
        await _tapNext(tester);
        actual.add(_shownShop(tester));
        bounds.add(rnd.bounds.last);
      }

      // r=0 的每一步期望值：当前全量顺序去掉上一张后取第 r 个。
      final expected = <String>[];
      String? previous;
      for (var step = 0; step < 7; step++) {
        final candidates = previous == null
            ? names
            : names.where((name) => name != previous).toList();
        final chosen = candidates[0];
        expected.add(chosen);
        previous = chosen;
      }
      expect(actual, expected);
      expect(bounds.first, 3);
      expect(bounds.skip(1), everyElement(2));
      for (var i = 1; i < actual.length; i++) {
        expect(actual[i], isNot(actual[i - 1]));
      }

      // 换 r：从上一张 A 出发，r=1 应能翻到 C；再换 0/1 走其余分支。
      for (final pick in <int>[1, 0, 1]) {
        rnd.pick = pick;
        final prev = _shownShop(tester);
        final candidates = names.where((name) => name != prev).toList();
        final want = candidates[pick % candidates.length];
        await _tapNext(tester);
        expect(_shownShop(tester), want, reason: 'r=$pick, prev=$prev');
        expect(rnd.bounds.last, 2);
        expect(_shownShop(tester), isNot(prev));
      }
      expect(actual, isNot(contains('C店')), reason: 'r=0 前七张走 A/B 交替');
      expect(_shownShop(tester), 'C店', reason: '换 r 后 C 可达');
    });

    testWidgets('B32 单店仍是它、双店固定 r 交替、删剩一家仍翻得出', (tester) async {
      // ① 单店 S，连点 5 次。
      final single = MemoryShopStore(<Shop>[Shop(id: 1, name: '独苗店S')]);
      final rndSingle = _ScriptedRandom(0);
      await _pumpRecall(tester, single, random: rndSingle);
      expect(_shownShop(tester), '独苗店S');
      for (var i = 0; i < 5; i++) {
        await _tapNext(tester);
        expect(_shownShop(tester), '独苗店S');
        expect(find.byKey(_k('recall-next-button')), findsOneWidget);
        expect(find.byKey(_k('recall-xatie-button')), findsOneWidget);
      }
      expect(rndSingle.bounds, everyElement(1));

      // ② 双店 X/Y，固定 r=0 连翻 6 次必交替。
      final pair = MemoryShopStore(<Shop>[
        Shop(id: 1, name: 'X店'),
        Shop(id: 2, name: 'Y店'),
      ]);
      final rndPair = _ScriptedRandom(0);
      await _pumpRecall(tester, pair, random: rndPair);
      expect(_shownShop(tester), 'X店');
      final sequence = <String>[_shownShop(tester)];
      for (var i = 0; i < 6; i++) {
        await _tapNext(tester);
        sequence.add(_shownShop(tester));
      }
      expect(sequence, <String>['X店', 'Y店', 'X店', 'Y店', 'X店', 'Y店', 'X店']);
      expect(sequence.toSet(), <String>{'X店', 'Y店'});
      expect(rndPair.bounds.first, 2);
      expect(rndPair.bounds.skip(1), everyElement(1));

      // ③ 两家时直接经 store 删剩一家，再翻仍出仅剩那家。
      final shrink = MemoryShopStore(<Shop>[
        Shop(id: 1, name: '留下的X店'),
        Shop(id: 2, name: '删掉的Y店'),
      ]);
      await _pumpRecall(tester, shrink, random: _ScriptedRandom(0));
      expect(_shownShop(tester), '留下的X店');
      await shrink.deleteShop(2);
      await _tapNext(tester);
      expect(_shownShop(tester), '留下的X店');
      expect(find.byKey(_k('recall-empty-state')), findsNothing);
      // 再删只剩先前上一张之外的一张也一样能翻出。
      final shrink2 = MemoryShopStore(<Shop>[
        Shop(id: 1, name: 'X店'),
        Shop(id: 2, name: '唯一的Y店'),
      ]);
      await _pumpRecall(tester, shrink2, random: _ScriptedRandom(1));
      expect(_shownShop(tester), '唯一的Y店');
      await shrink2.deleteShop(1);
      await _tapNext(tester);
      expect(_shownShop(tester), '唯一的Y店');
    });

    testWidgets('B33 随机源可注入、同源可复现；不传时默认随机不写死', (tester) async {
      final shops = <Shop>[
        for (var i = 0; i < 5; i++) Shop(id: i + 1, name: '店$i'),
      ];

      Future<List<String>> runWithPick(int pick) async {
        final rnd = _ScriptedRandom(pick);
        await _pumpRecall(tester, MemoryShopStore(shops), random: rnd);
        final seq = <String>[_shownShop(tester)];
        expect(rnd.bounds, <int>[5]);
        for (var i = 0; i < 3; i++) {
          await _tapNext(tester);
          seq.add(_shownShop(tester));
          expect(rnd.bounds.last, 4);
        }
        return seq;
      }

      final firstRun = await runWithPick(2);
      final secondRun = await runWithPick(2);
      expect(firstRun, secondRun, reason: '同一注入源可复现');
      expect(firstRun.first, '店2');
      final otherRun = await runWithPick(4);
      expect(otherRun.first, '店4');
      expect(otherRun, isNot(firstRun), reason: '结果由注入源决定');

      // 不传 random：默认走真随机；池 ≥2 家时相邻两张必不同，不是写死的同一张。
      await _pumpRecall(tester, MemoryShopStore(shops));
      final seen = <String>{_shownShop(tester)};
      for (var i = 0; i < 6; i++) {
        await _tapNext(tester);
        seen.add(_shownShop(tester));
      }
      expect(seen.length, greaterThan(1), reason: '默认随机多次翻能看到不同店');
      expect(seen.every((name) => shops.any((shop) => shop.name == name)), isTrue);
    });

    testWidgets('B34 每次翻读当前库：已删记录不再出现，删到只剩一家翻出它', (
      tester,
    ) async {
      Shop make(int id, String name, String note) =>
          Shop(id: id, name: name, note: note, createdAt: 1700000000000);

      final shops = <Shop>[
        make(1, '甲店A', '甲店A的笔记'),
        make(2, '乙店B-已删', '只属于已删B的笔记'),
        make(3, '丙店C', '丙店C的笔记'),
      ];
      final store = MemoryShopStore(shops);
      final rnd = _ScriptedRandom(0);
      await _pumpRecall(tester, store, random: rnd);
      expect(_shownShop(tester), '甲店A', reason: '首翻 3 家取第 0 家');
      expect(rnd.bounds, <int>[3]);

      await store.deleteShop(2);
      for (final pick in <int>[0, 1, 0, 1]) {
        rnd.pick = pick;
        await _tapNext(tester);
        final shown = _shownShop(tester);
        expect(shown, isNot(contains('乙店')));
        expect(<String>{'甲店A', '丙店C'}, contains(shown));
        final texts = _allTextStrings(tester);
        expect(texts.where((text) => text.contains('乙店')), isEmpty);
        expect(texts.where((text) => text.contains('只属于已删B')), isEmpty);
      }
      expect(rnd.bounds.skip(1), everyElement(1));

      // 直接停在被删的 B 上再删：候选回到全量两家，按 r 可达 A 或 C。
      Future<String> fromB(int pick) async {
        final s = MemoryShopStore(shops);
        final r = _ScriptedRandom(1);
        await _pumpRecall(tester, s, random: r);
        expect(_shownShop(tester), '乙店B-已删');
        await s.deleteShop(2);
        r.pick = pick;
        await _tapNext(tester);
        expect(r.bounds.last, 2);
        final shown = _shownShop(tester);
        expect(shown, isNot(contains('乙店')));
        final texts = _allTextStrings(tester);
        expect(texts.where((text) => text.contains('乙店')), isEmpty);
        expect(texts.where((text) => text.contains('只属于已删B')), isEmpty);
        return shown;
      }

      expect(await fromB(0), '甲店A');
      expect(await fromB(1), '丙店C');

      // 删到只剩 C：无论 r 怎么给都翻出 C，不出影子记录。
      final keepC = MemoryShopStore(shops);
      final rndC = _ScriptedRandom(0);
      await _pumpRecall(tester, keepC, random: rndC);
      await keepC.deleteShop(1);
      await keepC.deleteShop(2);
      for (final pick in <int>[0, 1]) {
        rndC.pick = pick;
        await _tapNext(tester);
        expect(_shownShop(tester), '丙店C');
      }
    });

    testWidgets('B35 空池温和空态：从全部页入口进，只空态与返回，无假店假菜', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(900, 1500));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        FoodMapApp(
          store: MemoryShopStore(),
          recallUnlockStore: MemoryRecallUnlockStore(unlocked: true),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('nav-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(_k('recall-entry-button')), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-entry-button')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(RecallPage), findsOneWidget);
      expect(find.byKey(_k('recall-empty-state')), findsOneWidget);
      expect(find.text('这里还没有能翻的店。'), findsOneWidget);
      expect(find.text('记下的店，会在这里等你回头翻。'), findsOneWidget);
      expect(find.byKey(_k('recall-next-button')), findsNothing);
      expect(find.byKey(_k('recall-xatie-button')), findsNothing);
      expect(find.byKey(_k('recall-shop-name')), findsNothing);
      expect(find.byKey(_k('recall-dish-0')), findsNothing);
      expect(find.byKey(_k('recall-shop-date')), findsNothing);
      final texts = _allTextStrings(tester);
      for (final word in <String>['示例', '占位', '店名', '菜名', 'Lorem', '暂无', 'null']) {
        expect(
          texts.where((text) => text.contains(word) && text != '回味'),
          isEmpty,
          reason: '空态不应出现 $word',
        );
      }

      await tester.tap(find.byKey(_k('recall-back-button')));
      await tester.pumpAndSettle();
      expect(find.byType(RecallPage), findsNothing);
      expect(find.byKey(_k('recall-entry-button')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B36 日期按本地时区 YYYY.MM.DD；缺失/0/负值不显示不补 1970', (
      tester,
    ) async {
      final samples = <(int, String)>[
        (DateTime(2026, 1, 2, 0, 5).millisecondsSinceEpoch, '2026.01.02'),
        (DateTime(2025, 12, 31, 23, 30).millisecondsSinceEpoch, '2025.12.31'),
        (DateTime(2026, 3, 9, 12).millisecondsSinceEpoch, '2026.03.09'),
      ];
      // 本机 Asia/Shanghai：本地 1 月 2 日 00:05 的 UTC 日期是 1 月 1 日。
      // 这条样本能区分「本地时区」与「误用 UTC」。
      final firstLocal = DateTime(2026, 1, 2, 0, 5);
      expect(
        firstLocal.toUtc().day != firstLocal.day ||
            firstLocal.timeZoneOffset == Duration.zero,
        isTrue,
      );

      for (final (ms, expected) in samples) {
        await _pumpRecall(
          tester,
          MemoryShopStore(<Shop>[
            Shop(id: 1, name: '日期店$expected', createdAt: ms),
          ]),
          random: _ScriptedRandom(0),
        );
        expect(
          tester.widget<Text>(find.byKey(_k('recall-shop-date'))).data,
          expected,
          reason: 'UTC 日期=${DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)}',
        );
      }

      for (final bad in <int?>[null, 0, -1, -1700000000000]) {
        await _pumpRecall(
          tester,
          MemoryShopStore(<Shop>[
            Shop(id: 1, name: '无可靠日期的店', createdAt: bad),
          ]),
          random: _ScriptedRandom(0),
        );
        expect(find.byKey(_k('recall-shop-date')), findsNothing, reason: 'createdAt=$bad');
        final texts = _allTextStrings(tester);
        for (final word in <String>['1970', '1970.01.01', '今天']) {
          expect(
            texts.where((text) => text.contains(word)),
            isEmpty,
            reason: 'createdAt=$bad 不应拿 $word 顶',
          );
        }
      }
    });

    testWidgets('B37 店名原样（含 · & emoji）；菜按录入顺序第一道在最上', (tester) async {
      const shopName = '老地方·麵馆 & Bar 🍜';
      const dishNames = <String>[
        '第一道（招牌·拌面）',
        '第二道 加辣',
        '第三道🍜拉面',
        '第四道 "清汤"',
        '第五道 收尾甜点🍮',
      ];
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: shopName,
            dishes: <Dish>[
              for (var i = 0; i < dishNames.length; i++)
                Dish(id: i + 1, name: dishNames[i]),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
      );

      expect(
        tester.widget<Text>(find.byKey(_k('recall-shop-name'))).data,
        shopName,
      );
      var lastTop = double.negativeInfinity;
      for (var i = 0; i < dishNames.length; i++) {
        final scope = find.byKey(_k('recall-dish-$i'));
        expect(scope, findsOneWidget);
        expect(
          find.descendant(of: scope, matching: find.text(dishNames[i])),
          findsOneWidget,
          reason: '第 ${i + 1} 道菜名应原样出现',
        );
        final top = tester.getTopLeft(find.text(dishNames[i])).dy;
        expect(top, greaterThan(lastTop), reason: '第 ${i + 1} 道应排在上一道下面');
        lastTop = top;
      }
    });

    testWidgets('B38 馋度如实：店还馋，菜 1/null/0/2 各自如实且不拿店级顶', (
      tester,
    ) async {
      const labels = <String>['解馋', '对味', '还馋', '没对上口'];
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '馋度对照店',
            verdict: 3,
            dishes: const <Dish>[
              Dish(id: 11, name: '菜一解馋', verdict: 1),
              Dish(id: 12, name: '菜二没评馋度'),
              Dish(id: 13, name: '菜三没对上口', verdict: 0),
              Dish(id: 14, name: '菜四对味', verdict: 2),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
      );

      final pageTexts = _allTextStrings(tester);
      expect(pageTexts.where((text) => text == '还馋'), hasLength(1));
      final nameTop = tester.getTopLeft(find.text('还馋')).dy;
      final dish0Top = tester.getTopLeft(find.byKey(_k('recall-dish-0'))).dy;
      expect(nameTop, lessThan(dish0Top), reason: '唯一「还馋」是店级章，不在菜里');

      final dish0 = _textsInside(tester, find.byKey(_k('recall-dish-0')));
      expect(dish0, contains('解馋'));
      for (final other in <String>['对味', '还馋', '没对上口']) {
        expect(dish0, isNot(contains(other)));
      }

      final dish1 = _textsInside(tester, find.byKey(_k('recall-dish-1')));
      expect(dish1, <String>['菜二没评馋度']);
      for (final word in <String>[...labels, '未评价', '暂无', 'null', '未设置']) {
        expect(dish1, isNot(contains(word)), reason: '菜二缺馋度不应出现 $word');
      }

      expect(
        _textsInside(tester, find.byKey(_k('recall-dish-2'))),
        contains('没对上口'),
      );
      expect(
        _textsInside(tester, find.byKey(_k('recall-dish-3'))),
        contains('对味'),
      );

      // 对照店：店级 verdict=null，页面不出现任何馋度章。
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 2,
            name: '对照无馋度店',
            dishes: const <Dish>[Dish(id: 21, name: '对照无馋度菜')],
          ),
        ]),
        random: _ScriptedRandom(0),
      );
      final control = _allTextStrings(tester);
      for (final label in labels) {
        expect(control, isNot(contains(label)), reason: '对照店不应出现 $label');
      }
      expect(control.where((text) => text.contains('未评价')), isEmpty);
    });

    testWidgets('B39 店笔记约 1200 字、菜一约 800 字全文；菜二无笔记不顶店笔记', (
      tester,
    ) async {
      final shopNote = _longNote(1200, '店');
      final dishNote = _longNote(800, '菜');
      expect(shopNote.length, greaterThanOrEqualTo(1200));
      expect(dishNote.length, greaterThanOrEqualTo(800));
      expect(shopNote, contains('\n\n'));
      expect(shopNote, contains('🍜'));
      expect(shopNote, contains('  '));
      expect(shopNote, isNot(dishNote));

      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '长文店',
            note: shopNote,
            dishes: <Dish>[
              Dish(id: 11, name: '菜一有长笔记', note: dishNote),
              const Dish(id: 12, name: '菜二无笔记'),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
      );

      final shopNoteFinder = find.byKey(_k('recall-shop-note'));
      final shopNoteWidget = tester.widget<Text>(shopNoteFinder);
      expect(shopNoteWidget.data, shopNote, reason: '店笔记首尾逐字一致');
      expect(shopNoteWidget.data!.startsWith('【店笔记开头】'), isTrue);
      expect(shopNoteWidget.data!.endsWith('【店笔记结尾】✅'), isTrue);
      expect(shopNoteWidget.maxLines, isNull);
      expect(shopNoteWidget.overflow, isNull);

      final dish0Note = find.descendant(
        of: find.byKey(_k('recall-dish-0')),
        matching: find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == dishNote,
        ),
      );
      expect(dish0Note, findsOneWidget, reason: '菜一显示自己的 800 字全文');
      expect(tester.widget<Text>(dish0Note).maxLines, isNull);
      expect(tester.widget<Text>(dish0Note).overflow, isNull);
      expect(tester.widget<Text>(dish0Note).data, isNot(shopNote));
      expect(
        tester.getTopLeft(dish0Note).dy,
        greaterThan(tester.getBottomLeft(shopNoteFinder).dy),
        reason: '菜一笔记在自己的菜名下面，不是店笔记',
      );
      expect(
        find.descendant(
          of: find.byKey(_k('recall-dish-0')),
          matching: find.text('菜一有长笔记'),
        ),
        findsOneWidget,
      );

      final dish1Texts = _textsInside(tester, find.byKey(_k('recall-dish-1')));
      expect(dish1Texts, <String>['菜二无笔记'], reason: '菜二无笔记区，不显示店笔记');
      expect(dish1Texts, isNot(contains(shopNote)));
      expect(dish1Texts, isNot(contains(dishNote)));
      final pageTexts = _allTextStrings(tester);
      expect(
        pageTexts.where((text) => text == shopNote),
        hasLength(1),
        reason: '店笔记只出现一次',
      );
      expect(
        pageTexts.where((text) => text == dishNote),
        hasLength(1),
        reason: '菜笔记只出现一次',
      );
      expect(shopNote.endsWith('…'), isFalse);
      expect(dishNote.endsWith('…'), isFalse);
    });

    testWidgets('B40 360×640 长文：滚到两段笔记末尾，按钮全程可达，无溢出异常', (
      tester,
    ) async {
      final shopNote = _longNote(1200, '店');
      final dishNote = _longNote(800, '菜');
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          Shop(
            id: 1,
            name: '长文店',
            createdAt: DateTime(2026, 3, 9, 12).millisecondsSinceEpoch,
            note: shopNote,
            dishes: <Dish>[
              Dish(id: 11, name: '菜一有长笔记', note: dishNote),
              const Dish(id: 12, name: '最后一道菜'),
            ],
          ),
        ]),
        random: _ScriptedRandom(0),
        size: const Size(360, 640),
      );

      final scrollFinder = find.byKey(_k('recall-scroll'));
      expect(scrollFinder, findsOneWidget);
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: scrollFinder, matching: find.byType(Scrollable)).first,
      );
      final position = scrollable.position;
      expect(position.maxScrollExtent, greaterThan(0));
      final next = find.byKey(_k('recall-next-button'));
      final xatie = find.byKey(_k('recall-xatie-button'));

      void buttonsReachable() {
        expect(next.hitTestable(), findsOneWidget, reason: '再翻一个应始终可点');
        expect(xatie.hitTestable(), findsOneWidget, reason: '留一帖应始终可点');
        for (final button in <Finder>[next, xatie]) {
          final rect = tester.getRect(button);
          expect(rect.top, greaterThanOrEqualTo(0));
          expect(rect.bottom, lessThanOrEqualTo(640));
        }
      }

      expect(tester.takeException(), isNull);
      expect(find.text('长文店').hitTestable(), findsOneWidget);
      buttonsReachable();

      // 真实拖一下，确认是滚动容器在动且没报错。
      await tester.drag(scrollFinder, const Offset(0, -260));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(position.pixels, greaterThan(0));
      buttonsReachable();

      final scrollRect = tester.getRect(scrollFinder);

      double revealTailOf(Finder target) {
        final before = tester.getRect(target);
        final delta = before.bottom - (scrollRect.bottom - 6);
        final targetPixels = (position.pixels + delta)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble();
        position.jumpTo(targetPixels);
        return targetPixels;
      }

      // 店笔记最后一行：滚到其底边落在可视区内（Text 完整、无截断）。
      final shopNoteFinder = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == shopNote,
      );
      revealTailOf(shopNoteFinder);
      await tester.pump();
      expect(tester.takeException(), isNull);
      buttonsReachable();
      final shopTail = tester.getRect(shopNoteFinder);
      expect(shopTail.bottom, lessThanOrEqualTo(scrollRect.bottom + 0.5));
      expect(shopTail.bottom, greaterThan(scrollRect.top));
      expect(tester.widget<Text>(shopNoteFinder).data, shopNote);

      // 菜一笔记最后一行同样可滚到可视区。
      final dishNoteFinder = find.byWidgetPredicate(
        (widget) => widget is Text && widget.data == dishNote,
      );
      revealTailOf(dishNoteFinder);
      await tester.pump();
      expect(tester.takeException(), isNull);
      buttonsReachable();
      final dishTail = tester.getRect(dishNoteFinder);
      expect(dishTail.bottom, lessThanOrEqualTo(scrollRect.bottom + 0.5));
      expect(dishTail.bottom, greaterThan(scrollRect.top));
      expect(tester.widget<Text>(dishNoteFinder).data, dishNote);

      // 滚到最底：最后一道菜可见，按钮仍可点。
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();
      expect(tester.takeException(), isNull);
      buttonsReachable();
      final lastDish = tester.getRect(find.text('最后一道菜'));
      expect(lastDish.bottom, lessThanOrEqualTo(scrollRect.bottom + 0.5));
      expect(lastDish.bottom, greaterThan(scrollRect.top));

      await tester.tap(next);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.takeException(), isNull);
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);

      // 回到顶部：店名可见，按钮仍可达。
      position.jumpTo(0);
      await tester.pump();
      expect(tester.takeException(), isNull);
      buttonsReachable();
      expect(find.text('长文店').hitTestable(), findsOneWidget);
      expect(tester.widget<OutlinedButton>(next).onPressed, isNotNull);
      expect(tester.widget<FilledButton>(xatie).onPressed, isNotNull);
    });

    testWidgets('B41 同席人去空去重保序；空列表不渲染同席区也不出占位', (tester) async {
      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          const Shop(
            id: 1,
            name: '同席脏数据店',
            companions: <String>['阿甲', ' 阿甲 ', '', '   ', '阿乙', '阿甲'],
          ),
        ]),
        random: _ScriptedRandom(0),
      );

      final texts = _allTextStrings(tester);
      expect(texts.where((text) => text == '阿甲'), hasLength(1));
      expect(texts.where((text) => text == '阿乙'), hasLength(1));
      expect(texts.where((text) => text.trim().isEmpty), isEmpty, reason: '不渲染空标签');
      expect(texts.where((text) => text == 'null'), isEmpty);
      expect(texts.where((text) => text.contains('暂无')), isEmpty);
      final aTopLeft = tester.getTopLeft(find.text('阿甲'));
      final bTopLeft = tester.getTopLeft(find.text('阿乙'));
      expect(
        aTopLeft.dy < bTopLeft.dy ||
            (aTopLeft.dy == bTopLeft.dy && aTopLeft.dx < bTopLeft.dx),
        isTrue,
        reason: '按首次出现顺序：阿甲在前',
      );

      await _pumpRecall(
        tester,
        MemoryShopStore(<Shop>[
          const Shop(id: 2, name: '对照店', companions: <String>[]),
        ]),
        random: _ScriptedRandom(0),
      );
      final control = _allTextStrings(tester);
      expect(control, contains('对照店'));
      for (final word in <String>['阿甲', '阿乙', '无同席', '暂无', '同席', 'null']) {
        expect(
          control.where((text) => text.contains(word)),
          isEmpty,
          reason: '无同席时不出现 $word',
        );
      }
    });
  });
}
