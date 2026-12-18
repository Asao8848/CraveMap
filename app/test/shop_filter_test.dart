import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/core/shop_filter.dart';
import 'package:food_map/data/models.dart';

const _shops = <Shop>[
  Shop(
    id: 1,
    name: '巷口牛肉面',
    category: '面馆',
    verdict: 3,
    address: '和平路 12 号',
    note: '周末排队，汤底清亮。',
    dishes: <Dish>[
      Dish(name: '红烧牛肉面', verdict: 3, note: '面偏软，下次要硬一点'),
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
    dishes: <Dish>[Dish(name: '烤茄子', verdict: 1)],
  ),
  Shop(id: 4, name: '没写评价的小摊'),
];

List<int?> _ids(List<Shop> shops) => <int?>[for (final s in shops) s.id];

void main() {
  test('不勾筛选时原样返回，顺序不变', () {
    expect(applyShopFilters(_shops, const ShopFilters()), _shops);
    expect(const ShopFilters().isActive, isFalse);
  });

  test('关键词搜店名、菜系、地址、备注和菜名菜备注，忽略大小写和首尾空格', () {
    ShopFilters q(String text) => ShopFilters(query: text);
    expect(_ids(applyShopFilters(_shops, q('牛肉'))), <int?>[1]);
    expect(_ids(applyShopFilters(_shops, q(' 咖啡 '))), <int?>[2]);
    expect(_ids(applyShopFilters(_shops, q('梧桐路'))), <int?>[2]);
    expect(_ids(applyShopFilters(_shops, q('汤底'))), <int?>[1]);
    expect(_ids(applyShopFilters(_shops, q('豆浆'))), <int?>[1]);
    expect(_ids(applyShopFilters(_shops, q('偏酸'))), <int?>[2]);
    expect(_ids(applyShopFilters(_shops, q('面 冰'))), <int?>[1]);
    expect(applyShopFilters(_shops, q('不存在的菜')), isEmpty);
    expect(q('牛肉').isActive, isTrue);
  });

  test('整体评价筛 0 分也生效，空评价不冒充任何档位', () {
    expect(
      _ids(applyShopFilters(_shops, const ShopFilters(verdict: 3))),
      <int?>[1],
    );
    expect(
      _ids(applyShopFilters(_shops, const ShopFilters(verdict: 2))),
      <int?>[2],
    );
    expect(
      _ids(applyShopFilters(_shops, const ShopFilters(verdict: 1))),
      isEmpty,
    );
    expect(
      _ids(applyShopFilters(_shops, const ShopFilters(verdict: 0))),
      <int?>[3],
    );
  });

  test('菜系精确筛，菜系和评价、关键词可以叠加', () {
    expect(
      _ids(applyShopFilters(_shops, const ShopFilters(category: '面馆'))),
      <int?>[1],
    );
    expect(applyShopFilters(_shops, const ShopFilters(category: '面')), isEmpty);
    const stacked = ShopFilters(query: '拿铁', verdict: 2, category: '咖啡馆');
    expect(_ids(applyShopFilters(_shops, stacked)), <int?>[2]);
    const conflict = ShopFilters(query: '拿铁', verdict: 3, category: '咖啡馆');
    expect(applyShopFilters(_shops, conflict), isEmpty);
    expect(_ids(applyShopFilters(_shops, stacked.withVerdict(null))), <int?>[
      2,
    ]);
    expect(stacked.withVerdict(null).isActive, isTrue);
    expect(stacked.withCategory(null).category, isNull);
    expect(stacked.withQuery('  ').query, '  ');
    expect(const ShopFilters(query: '   ').isActive, isFalse);
  });

  test('菜系只列真实填过的，去重排序', () {
    expect(shopCategories(_shops), <String>['咖啡馆', '烧烤', '面馆']);
    expect(shopCategories(const <Shop>[]), isEmpty);
    expect(shopCategories(const <Shop>[Shop(name: '小摊')]), isEmpty);
  });
}
