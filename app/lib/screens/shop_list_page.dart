import 'package:material_ui/material_ui.dart';

import '../core/location_cache.dart';
import '../core/shop_filter.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import '../map/map_provider.dart';
import '../widgets/shop_card.dart';
import 'shop_form_page.dart';
import 'xatie_preview_page.dart';

/// 我的馋单：搜索、馋度和哪一类可以叠着筛，添加走底部导航中间的加号。
class ShopListPage extends StatefulWidget {
  const ShopListPage({
    super.key,
    required this.store,
    this.mapProvider,
    this.locationCache,
    this.photoStore,
    this.onAdd,
    this.onChanged,
    this.onOpenSettings,
    this.reloadTick = 0,
    this.recallUnlocked = false,
    this.onOpenRecall,
    this.onOpenRecallAt,
    this.onShopsLoaded,
  });

  final ShopStore store;
  final MapProvider? mapProvider;
  final LocationCache? locationCache;
  final DishPhotoStore? photoStore;
  final VoidCallback? onAdd;
  final VoidCallback? onChanged;
  final VoidCallback? onOpenSettings;
  final int reloadTick;
  final bool recallUnlocked;
  final VoidCallback? onOpenRecall;
  final ValueChanged<Offset>? onOpenRecallAt;
  final ValueChanged<int?>? onShopsLoaded;

  @override
  State<ShopListPage> createState() => _ShopListPageState();
}

class _ShopListPageState extends State<ShopListPage> {
  final TextEditingController _searchController = TextEditingController();
  List<Shop>? _shops;
  Object? _loadError;
  ShopFilters _filters = const ShopFilters();
  int _reloadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant ShopListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadTick != widget.reloadTick) {
      _reload();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_reloadGeneration;
    try {
      final shops = await widget.store.getShops();
      if (!mounted || generation != _reloadGeneration) return;
      var next = _filters;
      final categories = shopCategories(shops);
      final companions = shopCompanions(shops);
      if (shops.isEmpty) {
        _searchController.clear();
        next = const ShopFilters();
      } else if (next.category != null && !categories.contains(next.category)) {
        next = next.withCategory(null);
      }
      if (next.companion != null && !companions.contains(next.companion)) {
        next = next.withCompanion(null);
      }
      setState(() {
        _shops = shops;
        _loadError = null;
        _filters = next;
      });
      widget.onShopsLoaded?.call(shops.length);
    } catch (error) {
      if (!mounted || generation != _reloadGeneration) return;
      if (_shops == null) {
        setState(() => _loadError = error);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('刷新没成：$error')));
      }
      widget.onShopsLoaded?.call(null);
    }
  }

  Future<void> _openEditor([Shop? shop]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ShopFormPage(
          store: widget.store,
          initial: shop,
          mapProvider: widget.mapProvider,
          locationCache: widget.locationCache,
          photoStore: widget.photoStore,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _reload();
    if (!mounted) return;
    widget.onChanged?.call();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(shop == null ? '记下了。' : '改好了。')));
  }

  Future<void> _confirmDelete(Shop shop) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          '这口馋不要了？',
          style: Theme.of(dialogContext).textTheme.titleLarge,
        ),
        content: Text(
          '「${shop.name}」和里头记下的菜、照片会一起删掉，删了就没了。',
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 15,
            height: 1.6,
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        actions: <Widget>[
          TextButton(
            key: const ValueKey<String>('cancel-delete-button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
            child: const Text('留着'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm-delete-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('删掉'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.store.deleteShop(shop.id!);
      await deleteDishPhotos(widget.photoStore, <String?>[
        for (final dish in shop.dishes) dish.photoPath,
        shop.tablePhotoPath,
      ]);
      await _reload();
      if (!mounted) return;
      widget.onChanged?.call();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('删掉了。')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('没删成：$error')));
    }
  }

  Future<void> _openXatie(Shop shop) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => XatiePreviewPage(
          shop: shop,
          photoStore: widget.photoStore,
        ),
      ),
    );
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() => _filters = const ShopFilters());
  }

  Widget _chip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      key: key,
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      showCheckmark: false,
      backgroundColor: AppColors.background,
      selectedColor: AppColors.warmWash,
      side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
      labelStyle: TextStyle(
        color: selected ? AppColors.primary : AppColors.textSecondary,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
        fontSize: 13,
      ),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: const VisualDensity(horizontal: -2, vertical: -2),
    );
  }

  Widget _filterPanel(List<String> categories, List<String> companions) {
    return Container(
      key: const ValueKey<String>('shop-filter-panel'),
      margin: const EdgeInsets.fromLTRB(18, 4, 18, 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0D3E2C23),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('shop-search-field'),
            controller: _searchController,
            textInputAction: TextInputAction.search,
            onChanged: (String value) {
              setState(() => _filters = _filters.withQuery(value));
            },
            decoration: InputDecoration(
              hintText: '搜店名、菜名、地址、记忆',
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: AppColors.textSecondary,
              ),
              suffixIcon: _filters.query.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey<String>('clear-search-button'),
                      tooltip: '清空搜索',
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _filters = _filters.withQuery(''));
                      },
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            '馋度',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 7),
          // 换行而不是横向藏起来：窄屏也能一眼看全所有选项。
          Wrap(
            spacing: 3,
            runSpacing: 6,
            children: <Widget>[
              _chip(
                key: const ValueKey<String>('filter-verdict-all'),
                label: '全部',
                selected: _filters.verdict == null,
                onTap: () =>
                    setState(() => _filters = _filters.withVerdict(null)),
              ),
              for (final entry in verdictLabels.entries)
                _chip(
                  key: ValueKey<String>('filter-verdict-${entry.key}'),
                  label: entry.value,
                  selected: _filters.verdict == entry.key,
                  onTap: () => setState(
                    () => _filters = _filters.withVerdict(
                      _filters.verdict == entry.key ? null : entry.key,
                    ),
                  ),
                ),
            ],
          ),
          if (categories.isNotEmpty) ...<Widget>[
            const SizedBox(height: 11),
            const Text(
              '哪一类',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 3,
              runSpacing: 6,
              children: <Widget>[
                _chip(
                  key: const ValueKey<String>('filter-category-all'),
                  label: '全部',
                  selected: _filters.category == null,
                  onTap: () =>
                      setState(() => _filters = _filters.withCategory(null)),
                ),
                for (final category in categories)
                  _chip(
                    key: ValueKey<String>('filter-category-$category'),
                    label: category,
                    selected: _filters.category == category,
                    onTap: () => setState(
                      () => _filters = _filters.withCategory(
                        _filters.category == category ? null : category,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (companions.isNotEmpty) ...<Widget>[
            const SizedBox(height: 11),
            const Text(
              '同席的人',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 3,
              runSpacing: 6,
              children: <Widget>[
                _chip(
                  key: const ValueKey<String>('filter-companion-all'),
                  label: '全部',
                  selected: _filters.companion == null,
                  onTap: () => setState(
                    () => _filters = _filters.withCompanion(null),
                  ),
                ),
                for (final companion in companions)
                  _chip(
                    key: ValueKey<String>('filter-companion-$companion'),
                    label: companion,
                    selected: _filters.companion == companion,
                    onTap: () => setState(
                      () => _filters = _filters.withCompanion(
                        _filters.companion == companion ? null : companion,
                      ),
                    ),
                  ),
              ],
            ),
            if (_filters.companion != null) ...<Widget>[
              const SizedBox(height: 7),
              Text(
                '和 ${_filters.companion} 吃过 '
                '${mealsWithCompanion(_shops ?? const <Shop>[], _filters.companion!)} 顿',
                key: const ValueKey<String>('companion-meal-count'),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                ),
              ),
            ],
          ],
          if (_filters.isActive) ...<Widget>[
            const SizedBox(height: 9),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '筛完还剩 ${applyShopFilters(_shops ?? const <Shop>[], _filters).length} 家',
                    key: const ValueKey<String>('filter-result-count'),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey<String>('clear-filters-button'),
                  onPressed: _clearFilters,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.primary,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 17),
                  label: const Text('清除筛选', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final shops = _shops;
    final hasShops = shops != null && shops.isNotEmpty;
    final categories = shopCategories(shops ?? const <Shop>[]);
    final companions = shopCompanions(shops ?? const <Shop>[]);
    final visible = applyShopFilters(shops ?? const <Shop>[], _filters);
    final filtering = hasShops && _filters.isActive;

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: AppColors.primary,
        backgroundColor: AppColors.card,
        onRefresh: _reload,
        child: CustomScrollView(
          key: const ValueKey<String>('all-shops-scroll'),
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 10),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '我的馋单',
                            style: textTheme.headlineLarge,
                          ),
                        ),
                        if (widget.recallUnlocked &&
                            (widget.onOpenRecall != null ||
                                widget.onOpenRecallAt != null))
                          Padding(
                            padding: const EdgeInsets.only(left: 4, right: 2),
                            child: Builder(
                              builder: (BuildContext entryContext) => Material(
                                key: const ValueKey<String>(
                                  'recall-entry-button',
                                ),
                                color: AppColors.warmWash,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  side: const BorderSide(
                                    color: AppColors.primary,
                                    width: 1.2,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    final RenderObject? box =
                                        entryContext.findRenderObject();
                                    Offset? pos;
                                    if (box is RenderBox && box.hasSize) {
                                      pos = box.localToGlobal(
                                        box.size.center(Offset.zero),
                                      );
                                    }
                                    final ValueChanged<Offset>? at =
                                        widget.onOpenRecallAt;
                                    if (at != null && pos != null) {
                                      at(pos);
                                    } else {
                                      widget.onOpenRecall?.call();
                                    }
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.fromLTRB(11, 5, 9, 6),
                                    child: Text(
                                      '回味',
                                      style: TextStyle(
                                        fontFamily: kDisplayFont,
                                        fontSize: 16,
                                        height: 1.25,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.5,
                                        color: AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (widget.onOpenSettings != null)
                          IconButton(
                            key: const ValueKey<String>('open-settings'),
                            tooltip: '设置',
                            icon: const Icon(
                              Icons.settings_outlined,
                              color: AppColors.textSecondary,
                            ),
                            onPressed: widget.onOpenSettings,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasShops
                          ? (filtering
                                ? '找到 ${visible.length} 家 · 一共 ${shops.length} 家'
                                : '吃过的 ${shops.length} 家店，都收在这儿。')
                          : '从最近吃的那顿开始，把店和馋的那一口都记下。',
                      style: textTheme.bodySmall?.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
            if (shops == null && _loadError == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              )
            else if (shops == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _LoadFailed(onRetry: _reload),
              )
            else if (shops.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptyState(onAdd: widget.onAdd ?? () => _openEditor()),
              )
            else ...<Widget>[
              SliverToBoxAdapter(child: _filterPanel(categories, companions)),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _NoMatch(onClear: _clearFilters),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 28),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate((
                      BuildContext context,
                      int index,
                    ) {
                      final shop = visible[index];
                      return Padding(
                        key: ValueKey<String>('shop-card-${shop.id}'),
                        padding: const EdgeInsets.only(bottom: 14),
                        child: ShopCard(
                          shop: shop,
                          photoStore: widget.photoStore,
                          onEdit: () => _openEditor(shop),
                          onDelete: () => _confirmDelete(shop),
                          onXatie: () => _openXatie(shop),
                        ),
                      );
                    }, childCount: visible.length),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 12, 32, 40),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 94,
              height: 94,
              decoration: const BoxDecoration(
                color: AppColors.warmWash,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.restaurant_menu_rounded,
                size: 43,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '还没记下第一口馋',
              textAlign: TextAlign.center,
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: 9),
            Text(
              '从最近吃的那顿开始，\n把店和馋的那一口都记下。',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.7,
              ),
            ),
            const SizedBox(height: 26),
            SizedBox(
              width: 190,
              child: FilledButton.icon(
                key: const ValueKey<String>('empty-add-button'),
                onPressed: onAdd,
                style: warmFilledButtonStyle(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('记下第一口馋'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoMatch extends StatelessWidget {
  const _NoMatch({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 10, 32, 40),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.search_off_rounded,
              size: 48,
              color: AppColors.textSecondary,
            ),
            const SizedBox(height: 14),
            Text(
              '没找到符合条件的店',
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '换个关键词，或把筛选放宽一点。',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              key: const ValueKey<String>('reset-filters-button'),
              onPressed: onClear,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                side: const BorderSide(color: AppColors.primary),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.filter_alt_off_rounded, size: 18),
              label: const Text('清除筛选'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 12, 32, 40),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.error_outline_rounded,
              size: 42,
              color: AppColors.danger,
            ),
            const SizedBox(height: 14),
            Text('没把记录读出来', style: textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '再试一次看看。',
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 150,
              child: FilledButton.icon(
                key: const ValueKey<String>('retry-load-button'),
                onPressed: onRetry,
                style: warmFilledButtonStyle(),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('再试一次'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
