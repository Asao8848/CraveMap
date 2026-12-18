import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:food_map/app.dart';
import 'package:food_map/data/models.dart';

import 'support/fakes.dart';

const _seeded = <Shop>[
  Shop(
    id: 1,
    name: '巷口牛肉面',
    category: '面馆',
    verdict: 3,
    address: '和平路 12 号',
    note: '周末排队，汤底清亮。',
    dishes: <Dish>[
      Dish(name: '红烧牛肉面', verdict: 3, note: '面偏软'),
      Dish(name: '冰豆浆', verdict: 2),
    ],
  ),
  Shop(
    id: 2,
    name: '街角咖啡',
    category: '咖啡馆',
    verdict: 2,
    address: '梧桐路 8 号',
    dishes: <Dish>[Dish(name: '燕麦拿铁', note: '豆子偏酸')],
  ),
  Shop(
    id: 3,
    name: '老城烧烤',
    category: '烧烤',
    verdict: 0,
    dishes: <Dish>[Dish(name: '烤茄子')],
  ),
  Shop(id: 4, name: '没写评价的小摊'),
];

Future<void> _openAll(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1000, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(FoodMapApp(store: MemoryShopStore(_seeded)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
  await tester.pumpAndSettle();
}

Finder _card(int id) => find.byKey(ValueKey<String>('shop-card-$id'));

void main() {
  testWidgets('我的馋单可按店名、菜名、记忆搜索；搭配馋度后无结果，可一键清除', (tester) async {
    await _openAll(tester);

    expect(find.text('吃过的 4 家店，都收在这儿。'), findsOneWidget);
    expect(_card(1), findsOneWidget);
    expect(_card(4), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('shop-filter-panel')),
      findsOneWidget,
    );

    // 搜菜名：只留巷口牛肉面。
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-search-field')),
      '红烧牛肉',
    );
    await tester.pumpAndSettle();
    expect(_card(1), findsOneWidget);
    expect(_card(2), findsNothing);
    expect(_card(3), findsNothing);
    expect(_card(4), findsNothing);
    expect(find.text('筛完还剩 1 家'), findsOneWidget);
    expect(find.text('找到 1 家 · 一共 4 家'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('clear-search-button')),
      findsOneWidget,
    );

    // 再叠「对味」：牛肉面是「还馋」，不该混进来。
    await tester.tap(find.byKey(const ValueKey<String>('filter-verdict-2')));
    await tester.pumpAndSettle();
    expect(_card(1), findsNothing);
    expect(find.text('没找到符合条件的店'), findsOneWidget);
    expect(find.text('筛完还剩 0 家'), findsOneWidget);

    // 空结果页的一键清除：关键词和馋度一起复位。
    await tester.tap(
      find.byKey(const ValueKey<String>('reset-filters-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('没找到符合条件的店'), findsNothing);
    expect(find.text('吃过的 4 家店，都收在这儿。'), findsOneWidget);
    expect(_card(1), findsOneWidget);
    expect(_card(2), findsOneWidget);
    expect(_card(3), findsOneWidget);
    expect(_card(4), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('shop-search-field')),
    );
    expect(field.controller?.text, isEmpty);

    // 搜记忆也能找到，不只看菜名。
    await tester.enterText(
      find.byKey(const ValueKey<String>('shop-search-field')),
      '汤底',
    );
    await tester.pumpAndSettle();
    expect(_card(1), findsOneWidget);
    expect(_card(2), findsNothing);
    await tester.tap(find.byKey(const ValueKey<String>('clear-search-button')));
    await tester.pumpAndSettle();
    expect(_card(2), findsOneWidget);
  });

  testWidgets('分类、馋度可叠加筛选，0 分没对上口筛得到，清除后恢复全部', (tester) async {
    await _openAll(tester);

    expect(
      find.byKey(const ValueKey<String>('filter-category-咖啡馆')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('filter-category-面馆')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('filter-category-烧烤')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('filter-category-咖啡馆')));
    await tester.pumpAndSettle();
    expect(_card(2), findsOneWidget);
    expect(_card(1), findsNothing);
    expect(_card(3), findsNothing);
    expect(find.text('筛完还剩 1 家'), findsOneWidget);

    // 分类 + 馋度同时满足才留。
    await tester.tap(find.byKey(const ValueKey<String>('filter-verdict-3')));
    await tester.pumpAndSettle();
    expect(_card(2), findsNothing);
    expect(find.text('没找到符合条件的店'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('filter-verdict-0')));
    await tester.pumpAndSettle();
    expect(_card(2), findsNothing);

    // 去掉分类限制后，0 分的老城烧烤还在。
    await tester.tap(find.byKey(const ValueKey<String>('filter-category-咖啡馆')));
    await tester.pumpAndSettle();
    expect(_card(3), findsOneWidget);
    expect(_card(1), findsNothing);
    expect(_card(2), findsNothing);
    expect(_card(4), findsNothing);
    expect(find.text('筛完还剩 1 家'), findsOneWidget);

    // 面板上的清除筛选，把剩下一维也复位。
    await tester.tap(
      find.byKey(const ValueKey<String>('clear-filters-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('吃过的 4 家店，都收在这儿。'), findsOneWidget);
    expect(_card(1), findsOneWidget);
    expect(_card(2), findsOneWidget);
    expect(_card(3), findsOneWidget);
    expect(_card(4), findsOneWidget);
  });

  testWidgets('手机宽度下馋度选项全部露在面板里，不靠横滑找选项', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 869));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(FoodMapApp(store: MemoryShopStore(_seeded)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
    await tester.pumpAndSettle();

    final panel = tester.getRect(
      find.byKey(const ValueKey<String>('shop-filter-panel')),
    );
    for (final key in <String>[
      'filter-verdict-all',
      'filter-verdict-3',
      'filter-verdict-2',
      'filter-verdict-1',
      'filter-verdict-0',
      'filter-category-all',
      'filter-category-咖啡馆',
      'filter-category-面馆',
      'filter-category-烧烤',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey<String>(key)));
      expect(rect.left, greaterThanOrEqualTo(panel.left), reason: key);
      expect(rect.right, lessThanOrEqualTo(panel.right), reason: key);
    }
  });
}
