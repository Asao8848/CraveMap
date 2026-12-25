import '../data/models.dart';

/// 「全部」页的筛选条件。四个维度同时生效，留空表示这一维不筛。
class ShopFilters {
  const ShopFilters({
    this.query = '',
    this.verdict,
    this.category,
    this.companion,
  });

  final String query;
  final int? verdict;
  final String? category;

  /// 同席人的名字，精确匹配某一家店记下过的人。
  final String? companion;

  bool get isActive =>
      query.trim().isNotEmpty ||
      verdict != null ||
      category != null ||
      companion != null;

  ShopFilters withQuery(String value) => ShopFilters(
    query: value,
    verdict: verdict,
    category: category,
    companion: companion,
  );

  ShopFilters withVerdict(int? value) => ShopFilters(
    query: query,
    verdict: value,
    category: category,
    companion: companion,
  );

  ShopFilters withCategory(String? value) => ShopFilters(
    query: query,
    verdict: verdict,
    category: value,
    companion: companion,
  );

  ShopFilters withCompanion(String? value) => ShopFilters(
    query: query,
    verdict: verdict,
    category: category,
    companion: value,
  );
}

/// 从全部记录里筛店，不改变原来的排序。
///
/// 关键字按空白拆成多个词，每个词都要能在店名、分类、地址、记忆或菜品里找到；
/// 英文不区分大小写。馋度、分类和同席人各自精确匹配。
List<Shop> applyShopFilters(Iterable<Shop> shops, ShopFilters filters) {
  final terms = filters.query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((String term) => term.isNotEmpty)
      .toList(growable: false);
  final category = filters.category?.trim();
  final companion = filters.companion?.trim();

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
        if (companion != null &&
            companion.isNotEmpty &&
            !normalizeCompanions(shop.companions).contains(companion)) {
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

/// 当前记录里记下过的同席人，去重后按名称排好，供筛选条展示。
List<String> shopCompanions(Iterable<Shop> shops) {
  final companions = <String>{};
  for (final shop in shops) {
    companions.addAll(normalizeCompanions(shop.companions));
  }
  return companions.toList(growable: false)..sort();
}

/// 同席人名的统一口径：去掉首尾空白（含 Unicode 空白）、丢弃空名、去重并保留先后顺序。
/// 筛选芯片、按人筛选、顿数计数与店卡标签都用这一份结果。
List<String> normalizeCompanions(Iterable<String> names) {
  final normalized = <String>[];
  for (final raw in names) {
    final name = raw.trim();
    if (name.isNotEmpty && !normalized.contains(name)) normalized.add(name);
  }
  return normalized.toList(growable: false);
}

/// 和某个人吃过几顿：一家店算一顿，名字要去掉首尾空白后精确对上。
int mealsWithCompanion(Iterable<Shop> shops, String name) {
  final companion = name.trim();
  if (companion.isEmpty) return 0;
  var count = 0;
  for (final shop in shops) {
    if (normalizeCompanions(shop.companions).contains(companion)) count++;
  }
  return count;
}
