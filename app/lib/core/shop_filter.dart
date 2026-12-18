import '../data/models.dart';

/// 「全部」页的筛选条件。三个维度同时生效，留空表示这一维不筛。
class ShopFilters {
  const ShopFilters({this.query = '', this.verdict, this.category});

  final String query;
  final int? verdict;
  final String? category;

  bool get isActive =>
      query.trim().isNotEmpty || verdict != null || category != null;

  ShopFilters withQuery(String value) =>
      ShopFilters(query: value, verdict: verdict, category: category);

  ShopFilters withVerdict(int? value) =>
      ShopFilters(query: query, verdict: value, category: category);

  ShopFilters withCategory(String? value) =>
      ShopFilters(query: query, verdict: verdict, category: value);
}

/// 从全部记录里筛店，不改变原来的排序。
///
/// 关键字按空白拆成多个词，每个词都要能在店名、分类、地址、记忆或菜品里找到；
/// 英文不区分大小写。馋度和分类各自精确匹配。
List<Shop> applyShopFilters(Iterable<Shop> shops, ShopFilters filters) {
  final terms = filters.query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((String term) => term.isNotEmpty)
      .toList(growable: false);
  final category = filters.category?.trim();

  return shops
      .where((Shop shop) {
        if (filters.verdict != null && shop.verdict != filters.verdict) {
          return false;
        }
        if (category != null &&
            category.isNotEmpty &&
            shop.category != category) {
          return false;
        }
        if (terms.isEmpty) return true;
        final haystack = <String?>[
          shop.name,
          shop.category,
          shop.address,
          shop.note,
          for (final dish in shop.dishes) ...<String?>[dish.name, dish.note],
        ].whereType<String>().join('\n').toLowerCase();
        return terms.every(haystack.contains);
      })
      .toList(growable: false);
}

/// 当前记录里实际出现过的分类，去重后按名称排好，供筛选条展示。
List<String> shopCategories(Iterable<Shop> shops) {
  final categories = <String>{};
  for (final shop in shops) {
    final category = shop.category?.trim();
    if (category != null && category.isNotEmpty) categories.add(category);
  }
  return categories.toList(growable: false)..sort();
}
