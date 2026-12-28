import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';
import '../core/location_cache.dart';
import '../core/theme.dart';
import '../data/dish_photo_store.dart';
import '../data/models.dart';
import '../data/shop_repository.dart';
import '../map/map_provider.dart';
import '../widgets/shop_card.dart';
import '../widgets/verdict_widgets.dart';
import 'shop_form_page.dart';
import 'xatie_preview_page.dart';

enum _ShopAction { edit, delete, xatie }

/// 首屏地图：上面是带标记的底图，下面是按距离从近到远排的附近记录。
class MapPage extends StatefulWidget {
  const MapPage({
    super.key,
    required this.store,
    required this.provider,
    this.locationCache,
    this.photoStore,
    this.onChanged,
    this.reloadTick = 0,
  });

  final ShopStore store;
  final MapProvider provider;
  final LocationCache? locationCache;
  final DishPhotoStore? photoStore;
  final VoidCallback? onChanged;
  final int reloadTick;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  List<Shop> _shops = const <Shop>[];
  bool _loading = true;
  String? _loadError;
  int _loadSeq = 0;

  bool _started = false;
  LatLng? _origin;
  LatLng? _myLocation;
  bool _fromCache = false;
  bool _locating = false;
  String? _locationError;
  String? _locationNotice;

  List<Shop> get _mappedShops => _shops
      .where((Shop shop) => shop.lat != null && shop.lng != null)
      .toList(growable: false);

  List<ShopPin> _mapPins() => <ShopPin>[
    for (final shop in _mappedShops)
      ShopPin(
        shopId: shop.id!,
        title: shop.name,
        position: LatLng(shop.lat!, shop.lng!),
      ),
    if (_myLocation != null)
      ShopPin(shopId: -1, title: '我现在的位置', position: _myLocation!),
  ];

  List<NearbyShop> get _nearby {
    final origin = _origin;
    if (origin == null) return const <NearbyShop>[];
    final rows = <NearbyShop>[
      for (final shop in _shops)
        if (shop.lat != null && shop.lng != null)
          NearbyShop(
            shop: shop,
            distanceMeters: distanceMeters(
              origin,
              LatLng(shop.lat!, shop.lng!),
            ),
          ),
    ];
    rows.sort((NearbyShop a, NearbyShop b) {
      final byDistance = a.distanceMeters.compareTo(b.distanceMeters);
      if (byDistance != 0) return byDistance;
      return (a.shop.id ?? 0).compareTo(b.shop.id ?? 0);
    });
    return rows;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final provider = widget.provider;
    if (provider is MapLifecycle) {
      (provider as MapLifecycle).prepare(context);
    }
    _bootstrapLocation();
  }

  @override
  void didUpdateWidget(covariant MapPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloadTick != widget.reloadTick) {
      _load();
    }
  }

  Future<void> _load({bool showLoading = false}) async {
    final seq = ++_loadSeq;
    if (showLoading && mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final shops = await widget.store.getShops();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _shops = shops;
        _loading = false;
        _loadError = null;
      });
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _loadError = '店铺没读出来，稍后再试一次。';
      });
    }
  }

  Future<void> _bootstrapLocation() async {
    LatLng? cached;
    try {
      cached = await widget.locationCache?.readLastLocation();
    } catch (_) {
      // 读不上缓存就只等这一次定位，不影响地图显示。
    }
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _origin = cached;
        _fromCache = true;
      });
    }
    await _locate();
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() {
      _locating = true;
      _locationError = null;
      _locationNotice = null;
    });
    try {
      final position = await widget.provider.locate();
      if (!mounted) return;
      try {
        await widget.locationCache?.saveLastLocation(position);
      } catch (_) {
        // 缓存写不上不影响这一次定位。
      }
      if (!mounted) return;
      setState(() {
        _origin = position;
        _myLocation = position;
        _fromCache = false;
        _locating = false;
      });
      final provider = widget.provider;
      if (provider is MapPinFraming) {
        try {
          await (provider as MapPinFraming).showPins(
            _mapPins(),
            fallback: position,
          );
        } catch (_) {
          // 定位已经拿到，镜头没摆好不算定位失败。
        }
      } else if (provider is MapCameraControl) {
        try {
          await (provider as MapCameraControl).moveTo(position);
        } catch (_) {
          // 定位已经拿到，镜头没移过去不算定位失败。
        }
      }
    } on MapException catch (error) {
      if (!mounted) return;
      _onLocateFailed(error.message);
    } catch (_) {
      if (!mounted) return;
      _onLocateFailed('这次没定上位，稍后再试。');
    } finally {
      if (mounted && _locating) {
        setState(() => _locating = false);
      }
    }
  }

  void _onLocateFailed(String message) {
    setState(() {
      _locating = false;
      if (_origin != null) {
        _locationError = null;
        _locationNotice = '$message 先用${_fromCache ? '上次' : '上一个'}的位置排。';
      } else {
        _locationError = message;
        _locationNotice = null;
      }
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );
  }

  Shop? _shopById(int id) {
    for (final shop in _shops) {
      if (shop.id == id) return shop;
    }
    return null;
  }

  Future<void> _onPinTap(int shopId) async {
    final shop = _shopById(shopId);
    if (shop != null && mounted) await _openShopSheet(shop);
  }

  Future<void> _openShopSheet(Shop shop) async {
    final action = await showModalBottomSheet<_ShopAction>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.82,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 18),
            child: ShopCard(
              shop: shop,
              photoStore: widget.photoStore,
              onEdit: () => Navigator.of(sheetContext).pop(_ShopAction.edit),
              onDelete: () =>
                  Navigator.of(sheetContext).pop(_ShopAction.delete),
              onXatie: () =>
                  Navigator.of(sheetContext).pop(_ShopAction.xatie),
            ),
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == _ShopAction.edit) {
      await _openEditor(shop);
    } else if (action == _ShopAction.xatie) {
      await _openXatie(shop);
    } else {
      await _confirmDelete(shop);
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

  Future<void> _openEditor(Shop shop) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ShopFormPage(
          store: widget.store,
          initial: shop,
          mapProvider: widget.provider,
          locationCache: widget.locationCache,
          photoStore: widget.photoStore,
        ),
      ),
    );
    if (saved != true || !mounted) return;
    await _load();
    if (!mounted) return;
    widget.onChanged?.call();
    _toast('改好了。');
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
            key: const ValueKey<String>('cancel-map-delete-button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
            child: const Text('留着'),
          ),
          FilledButton(
            key: const ValueKey<String>('confirm-map-delete-button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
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
      await _load();
      if (!mounted) return;
      widget.onChanged?.call();
      _toast('删掉了。');
    } catch (error) {
      if (!mounted) return;
      _toast('没删成：$error');
    }
  }

  String _nearbySubtitle(Shop shop) {
    final parts = <String>[];
    final category = shop.category?.trim();
    if (category != null && category.isNotEmpty) parts.add(category);
    Dish? signature;
    for (final dish in shop.dishes) {
      if (signature == null ||
          (dish.verdict ?? -1) > (signature.verdict ?? -1)) {
        signature = dish;
      }
    }
    if (signature != null) {
      final verdict = verdictLabel(signature.verdict);
      parts.add(
        verdict == null ? signature.name : '$verdict · ${signature.name}',
      );
    }
    if (parts.isEmpty) {
      final note = shop.note?.trim();
      final address = shop.address?.trim();
      if (note != null && note.isNotEmpty) {
        parts.add(note);
      } else if (address != null && address.isNotEmpty) {
        parts.add(address);
      } else {
        parts.add('这顿还没记馋度');
      }
    }
    return parts.join(' · ');
  }

  Widget _nearbyRow(NearbyShop item) {
    final shop = item.shop;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey<String>('nearby-entry-${shop.id}'),
        onTap: () => _openShopSheet(shop),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: <Widget>[
              Container(
                constraints: const BoxConstraints(minWidth: 66),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.softGreen,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  formatDistance(item.distanceMeters),
                  style: const TextStyle(
                    color: Color(0xFF4F704A),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            shop.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontFamily: kDisplayFont,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                        ),
                        if (shop.verdict != null) ...<Widget>[
                          const SizedBox(width: 7),
                          VerdictBadge(verdict: shop.verdict!),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _nearbySubtitle(shop),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panelBody(List<NearbyShop> rows) {
    if (_shops.isEmpty) {
      return const _NearbyHint(
        icon: Icons.restaurant_menu_rounded,
        title: '还没记过店',
        body: '点下面的加号记下第一家，带位置的店会按远近排在这里。',
      );
    }

    if (_origin == null) {
      if (_locating) {
        return const Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.primary,
                ),
              ),
              SizedBox(width: 10),
              Text(
                '正在看看你在哪儿…',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ],
          ),
        );
      }
      final failed = _locationError != null;
      return _NearbyHint(
        icon: Icons.location_searching_rounded,
        title: failed ? '先定个位' : '附近馋什么',
        body: _locationError ?? '需要定位来查找附近的记录，才能按从近到远排好你记过的店。',
        actionLabel: failed ? '再定一次' : '定个位',
        actionKey: const ValueKey<String>('nearby-retry-locate-button'),
        onAction: _locating ? null : _locate,
      );
    }

    if (rows.isEmpty) {
      return const _NearbyHint(
        icon: Icons.location_on_outlined,
        title: '附近还没记下有位置的馋',
        body: '在「全部」里点开一家补上位置，就能按远近排在这里。',
      );
    }

    return Column(
      children: <Widget>[
        if (_locationNotice != null)
          Container(
            key: const ValueKey<String>('nearby-location-notice'),
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.warmWash,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _locationNotice!,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ),
        Expanded(
          child: ListView.separated(
            key: const ValueKey<String>('nearby-list'),
            padding: const EdgeInsets.only(bottom: 6),
            itemCount: rows.length,
            separatorBuilder: (BuildContext context, int index) =>
                const Divider(
                  height: 1,
                  thickness: 1,
                  indent: 16,
                  endIndent: 16,
                  color: Color(0xFFF0E7DD),
                ),
            itemBuilder: (BuildContext context, int index) =>
                _nearbyRow(rows[index]),
          ),
        ),
      ],
    );
  }

  Widget _nearbyPanel(List<NearbyShop> rows) {
    return Container(
      key: const ValueKey<String>('nearby-panel'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        border: const Border(top: BorderSide(color: AppColors.border)),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x143E2C23),
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 12, 5),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.near_me_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 7),
                Text(
                  '附近馋什么',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (_origin != null && !_loading) ...<Widget>[
                  const SizedBox(width: 8),
                  Container(
                    key: const ValueKey<String>('nearby-count'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warmWash,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${rows.length} 家',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (_locating)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        ),
                        SizedBox(width: 6),
                        Text(
                          '定位中',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_origin != null)
                  TextButton.icon(
                    key: const ValueKey<String>('nearby-refresh-button'),
                    onPressed: _locate,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      minimumSize: const Size(0, 32),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('刷新位置', style: TextStyle(fontSize: 12.5)),
                  ),
              ],
            ),
          ),
          Expanded(child: _panelBody(rows)),
        ],
      ),
    );
  }

  Widget _mapHeader(int mappedCount) {
    final subtitle = mappedCount == 0
        ? '点标记看店卡，你记过的店按远近排在下面。'
        : '$mappedCount 家记过的店 · 点标记看店卡';
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 11),
            decoration: BoxDecoration(
              color: AppColors.card.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x143E2C23),
                  blurRadius: 16,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.restaurant_menu_rounded,
                  color: AppColors.primary,
                  size: 24,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '今天，馋哪一口？',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.map_outlined,
                size: 44,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 12),
              Text(_loadError!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey<String>('retry-map-load-button'),
                onPressed: () => _load(showLoading: true),
                style: warmFilledButtonStyle(),
                child: const Text('再读一次'),
              ),
            ],
          ),
        ),
      );
    }

    final mapped = _mappedShops;
    final pins = _mapPins();
    final rows = _nearby;

    return Column(
      children: <Widget>[
        Expanded(
          flex: 64,
          child: Container(
            key: const ValueKey<String>('map-stage'),
            color: AppColors.softGreen,
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: widget.provider.buildMap(
                    pins: pins,
                    onPinTap: _onPinTap,
                  ),
                ),
                _mapHeader(mapped.length),
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: Material(
                    color: AppColors.card,
                    elevation: 4,
                    shadowColor: const Color(0x333E2C23),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: const ValueKey<String>('locate-me-button'),
                      onTap: _locating ? null : _locate,
                      child: SizedBox(
                        width: 50,
                        height: 50,
                        child: Center(
                          child: _locating
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: AppColors.primary,
                                  ),
                                )
                              : const Icon(
                                  Icons.my_location_rounded,
                                  color: AppColors.primary,
                                  size: 23,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(flex: 36, child: _nearbyPanel(rows)),
      ],
    );
  }
}

class _NearbyHint extends StatelessWidget {
  const _NearbyHint({
    required this.icon,
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionKey,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 6, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 31, color: AppColors.primary),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontFamily: kDisplayFont,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: actionKey,
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.my_location_rounded, size: 16),
                label: Text(actionLabel!, style: const TextStyle(fontSize: 13)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
