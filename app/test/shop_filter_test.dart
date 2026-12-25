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

  test('N2 同席人精确筛，可与菜系、评价、关键词叠加', () {
    const withCompanions = <Shop>[
      Shop(
        id: 1,
        name: '巷口牛肉面',
        category: '面馆',
        verdict: 3,
        note: '和老王常来',
        companions: <String>['老王', '小李'],
        dishes: <Dish>[Dish(name: '红烧牛肉面')],
      ),
      Shop(
        id: 2,
        name: '街角咖啡',
        category: '咖啡馆',
        verdict: 2,
        companions: <String>['小李'],
        dishes: <Dish>[Dish(name: '燕麦拿铁')],
      ),
      Shop(
        id: 3,
        name: '老城烧烤',
        category: '烧烤',
        verdict: 0,
        companions: <String>['老王'],
        dishes: <Dish>[Dish(name: '烤茄子')],
      ),
      Shop(id: 4, name: '没记同席人的小摊'),
    ];

    const byOldWang = ShopFilters(companion: '老王');
    expect(byOldWang.isActive, isTrue);
    expect(_ids(applyShopFilters(withCompanions, byOldWang)), <int?>[1, 3]);
    expect(
      _ids(applyShopFilters(withCompanions, const ShopFilters(companion: ' 老王 '))),
      <int?>[1, 3],
    );
    expect(
      applyShopFilters(withCompanions, const ShopFilters(companion: '老')),
      isEmpty,
    );
    expect(
      _ids(
        applyShopFilters(
          withCompanions,
          const ShopFilters(companion: '小李', category: '咖啡馆'),
        ),
      ),
      <int?>[2],
    );
    expect(
      _ids(
        applyShopFilters(
          withCompanions,
          const ShopFilters(companion: '老王', verdict: 3, query: '牛肉'),
        ),
      ),
      <int?>[1],
    );
    expect(
      _ids(
        applyShopFilters(
          withCompanions,
          const ShopFilters(query: '小李'),
        ),
      ),
      isEmpty,
      reason: '关键词不搜同席人，旧口径不变',
    );
    expect(
      _ids(
        applyShopFilters(
          withCompanions,
          const ShopFilters(companion: '老王').withCompanion(null),
        ),
      ),
      <int?>[1, 2, 3, 4],
    );
    expect(
      _ids(
        applyShopFilters(
          withCompanions,
          const ShopFilters(verdict: 3).withCompanion('小李'),
        ),
      ),
      <int?>[1],
    );
  });

  test('N2 同席人列表去重排序，顿数按店计', () {
    const withCompanions = <Shop>[
      Shop(
        id: 1,
        name: '面馆',
        companions: <String>[' 老王 ', '小李', '老王', '  '],
        dishes: <Dish>[Dish(name: '面一'), Dish(name: '面二')],
      ),
      Shop(id: 2, name: '咖啡', companions: <String>['小李', '阿敏']),
      Shop(id: 3, name: '小摊', companions: <String>['阿敏']),
    ];

    expect(shopCompanions(withCompanions), <String>['小李', '老王', '阿敏']);
    expect(shopCompanions(_shops), isEmpty);
    expect(shopCompanions(const <Shop>[]), isEmpty);
    expect(mealsWithCompanion(withCompanions, '老王'), 1);
    expect(mealsWithCompanion(withCompanions, '小李'), 2);
    expect(mealsWithCompanion(withCompanions, ' 小李 '), 2);
    expect(mealsWithCompanion(withCompanions, '阿敏'), 2);
    expect(mealsWithCompanion(withCompanions, '老'), 0);
    expect(mealsWithCompanion(withCompanions, '  '), 0);
  });

  test('N2 回归 AY-002/AY-003：脏同席人数据下 chip、筛选、计数同一归一化口径', () {
    const dirty = <Shop>[
      Shop(
        id: 1,
        name: '面馆',
        companions: <String>[' 老王 ', '小李', '老王', '\t', '小李\u3000'],
        dishes: <Dish>[Dish(name: '面一')],
      ),
      Shop(id: 2, name: '咖啡', companions: <String>['老王']),
      Shop(id: 3, name: '小摊', companions: <String>['\t', '\u00A0', '\u3000']),
    ];

    expect(
      normalizeCompanions(const <String>[' 老王 ', '小李', '老王', '\t', '小李\u3000']),
      <String>['老王', '小李'],
    );
    expect(normalizeCompanions(const <String>['\t', '\u00A0', '\u3000']), isEmpty);
    expect(shopCompanions(dirty), <String>['小李', '老王']);
    for (final chip in shopCompanions(dirty)) {
      final hit = applyShopFilters(dirty, ShopFilters(companion: chip));
      expect(hit, isNotEmpty, reason: 'chip「$chip」必须筛得到自己');
      expect(mealsWithCompanion(dirty, chip), hit.length);
    }
    expect(
      _ids(applyShopFilters(dirty, const ShopFilters(companion: '老王'))),
      <int?>[1, 2],
    );
    expect(
      _ids(applyShopFilters(dirty, const ShopFilters(companion: ' 老王 '))),
      <int?>[1, 2],
    );
    expect(mealsWithCompanion(dirty, '老王'), 2);
    expect(mealsWithCompanion(dirty, '小李'), 1);
    expect(mealsWithCompanion(dirty, '\t'), 0);
  });
}
