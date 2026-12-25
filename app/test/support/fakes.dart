import 'package:food_map/core/geo.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';
import 'package:food_map/map/map_provider.dart';
import 'package:material_ui/material_ui.dart';

/// 测试用的内存店铺库；附近查询与真仓库用同一套球面距离口径。
class MemoryShopStore implements ShopStore {
  MemoryShopStore([Iterable<Shop> initial = const <Shop>[]])
    : shops = List<Shop>.of(initial);

  final List<Shop> shops;
  int _nextId = 1;

  List<Shop> get snapshot => List<Shop>.unmodifiable(shops);

  @override
  Future<int> addShop(Shop shop) async {
    var id = shop.id;
    if (id == null) {
      while (shops.any((item) => item.id == _nextId)) {
        _nextId++;
      }
      id = _nextId++;
    }
    shops.add(
      Shop(
        id: id,
        name: shop.name.trim(),
        lat: shop.lat,
        lng: shop.lng,
        address: shop.address,
        category: shop.category,
        verdict: shop.verdict,
        note: shop.note,
        tablePhotoPath: shop.tablePhotoPath,
        companions: shop.companions,
        dishes: shop.dishes,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteShop(int id) async =>
      shops.removeWhere((shop) => shop.id == id);

  @override
  Future<Shop?> getShop(int id) async {
    for (final shop in shops) {
      if (shop.id == id) return shop;
    }
    return null;
  }

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) async {
    final nearby =
        <NearbyShop>[
            for (final shop in shops)
              if (shop.lat != null && shop.lng != null)
                NearbyShop(
                  shop: shop,
                  distanceMeters: distanceMeters(
                    origin,
                    LatLng(shop.lat!, shop.lng!),
                  ),
                ),
          ].where((item) => item.distanceMeters <= radiusMeters).toList()
          ..sort((a, b) {
            final byDistance = a.distanceMeters.compareTo(b.distanceMeters);
            if (byDistance != 0) return byDistance;
            return (a.shop.id ?? 0).compareTo(b.shop.id ?? 0);
          });
    return nearby;
  }

  @override
  Future<List<Shop>> getShops() async => snapshot;

  @override
  Future<void> updateShop(Shop shop) async {
    final index = shops.indexWhere((item) => item.id == shop.id);
    if (index < 0) throw StateError('missing shop ${shop.id}');
    shops[index] = shop;
  }
}

/// 不接任何真实 SDK 的地图替身；可驱动选点镜头、搜店和逆地理编码。
class FakeMapProvider
    implements
        MapProvider,
        MapCameraControl,
        MapPinFraming,
        MapPickerCameraControl,
        MapLifecycle,
        MapReverseGeocoder {
  int prepareCalls = 0;
  int buildMapCalls = 0;
  int buildPickerCalls = 0;
  int locateCalls = 0;
  int searchCalls = 0;
  int describeCalls = 0;

  bool prepared = false;
  List<ShopPin> lastPins = const <ShopPin>[];
  LatLng location = const LatLng(31.2304, 121.4737);
  Object? locateError;
  LatLng? movedTo;
  LatLng? movedPickerTo;
  double? movedZoom;
  double? movedPickerZoom;
  List<ShopPin>? framedPins;
  LatLng? framedFallback;
  int frameCalls = 0;

  LatLng dragTarget = const LatLng(31.235, 121.480);
  List<PlaceCandidate> searchResults = const <PlaceCandidate>[];
  Object? searchError;
  String? lastSearchKeyword;
  String? description = '黄浦区和平路 12 号';
  Object? describeError;
  LatLng? describedLocation;
  ValueChanged<PickedPlace>? _onPicked;

  @override
  void prepare(BuildContext context) {
    prepareCalls++;
    prepared = true;
  }

  @override
  Widget buildMap({
    required List<ShopPin> pins,
    required ValueChanged<int> onPinTap,
  }) {
    buildMapCalls++;
    lastPins = List<ShopPin>.unmodifiable(pins);
    return ColoredBox(
      color: const Color(0xFFE8EFE3),
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 24),
          child: Wrap(
            alignment: WrapAlignment.center,
            children: <Widget>[
              for (final pin in pins)
                TextButton(
                  key: ValueKey<String>('fake-pin-${pin.shopId}'),
                  onPressed: () => onPinTap(pin.shopId),
                  child: Text(pin.title),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget buildPicker({
    required LatLng initial,
    required ValueChanged<PickedPlace> onPicked,
  }) {
    buildPickerCalls++;
    _onPicked = onPicked;
    return ColoredBox(
      color: const Color(0xFFE8EFE3),
      child: Stack(
        children: <Widget>[
          const Positioned(left: 12, top: 8, child: Text('假地图')),
          // 放在搜索浮层和底部确认卡之间，测试点击的是真正露出来的按钮。
          Align(
            alignment: const Alignment(0, 0.25),
            child: TextButton(
              key: const ValueKey<String>('fake-picker-drag'),
              onPressed: () => onPicked(PickedPlace(location: dragTarget)),
              child: const Text('假拖动'),
            ),
          ),
        ],
      ),
    );
  }

  /// 模拟用户在地图上拖到新中心。
  void dragMapTo(LatLng target) {
    dragTarget = target;
    _onPicked?.call(PickedPlace(location: target));
  }

  @override
  Future<LatLng> locate() async {
    locateCalls++;
    final error = locateError;
    if (error != null) throw error;
    return location;
  }

  @override
  Future<void> moveTo(LatLng target, {double zoom = 16}) async {
    movedTo = target;
    movedZoom = zoom;
  }

  @override
  Future<void> showPins(List<ShopPin> pins, {LatLng? fallback}) async {
    frameCalls++;
    framedPins = List<ShopPin>.of(pins);
    framedFallback = fallback;
  }

  @override
  Future<void> movePickerTo(LatLng target, {double zoom = 16}) async {
    movedPickerTo = target;
    movedPickerZoom = zoom;
    // 原生地图镜头停稳后会把中心坐标回传，末位常带浮点尾差。
    _onPicked?.call(
      PickedPlace(
        location: LatLng(target.latitude + 7e-15, target.longitude + 1.42e-14),
      ),
    );
  }

  @override
  Future<List<PlaceCandidate>> searchPlaces(String keyword) async {
    searchCalls++;
    lastSearchKeyword = keyword;
    final error = searchError;
    if (error != null) throw error;
    return searchResults;
  }

  @override
  Future<String?> describe(LatLng location) async {
    describeCalls++;
    describedLocation = location;
    final error = describeError;
    if (error != null) throw error;
    return description;
  }
}
