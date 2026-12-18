import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:amap_map2/amap_map2.dart' as amap;
import 'package:flutter/services.dart' show PlatformException;
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:x_amap_base/x_amap_base.dart' as base;

import '../core/geo.dart' show kDefaultMapCenter;
import 'food_marker_icons.dart';
import 'map_provider.dart';

/// 默认地图实现：高德。只有用户同意隐私说明后才会拿到并初始化。
class AmapMapProvider
    implements
        MapProvider,
        MapCameraControl,
        MapPinFraming,
        MapPickerCameraControl,
        MapLifecycle,
        MapReverseGeocoder {
  AmapMapProvider({required this.androidKey})
    : assert(androidKey.trim().isNotEmpty);

  final String androidKey;
  bool _initialized = false;
  amap.AMapController? _mapController;
  amap.AMapController? _pickerController;

  /// 最近一次镜头停留的位置。搜店时按它做周边查询，不全国乱抓。
  LatLng? _viewCenter;

  /// 取景由「框选后下移」两步组成，必须排队跑，否则两次相对下移会叠加。
  Future<void> _frameQueue = Future<void>.value();

  void _ensureInitialized(BuildContext context) {
    if (_initialized) return;
    amap.AMapInitializer.init(
      context,
      apiKey: base.AMapApiKey(androidKey: androidKey),
    );
    // 调用点只在用户同意之后。hasShow / hasAgree 不是 SDK 帮我们猜的。
    amap.AMapInitializer.updatePrivacyAgree(
      const base.AMapPrivacyStatement(
        hasContains: true,
        hasShow: true,
        hasAgree: true,
      ),
    );
    _initialized = true;
  }

  @override
  void prepare(BuildContext context) => _ensureInitialized(context);

  @override
  Widget buildMap({
    required List<ShopPin> pins,
    required ValueChanged<int> onPinTap,
  }) {
    return _AmapFoodMap(provider: this, pins: pins, onPinTap: onPinTap);
  }

  @override
  Widget buildPicker({
    required LatLng initial,
    required ValueChanged<PickedPlace> onPicked,
  }) {
    return _AmapPicker(provider: this, initial: initial, onPicked: onPicked);
  }

  void _framePinsLater(List<ShopPin> pins) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        showPins(pins).catchError((Object error) {
          debugPrint('地图取景失败：${error.runtimeType}');
        }),
      );
    });
  }

  @override
  Future<void> showPins(List<ShopPin> pins, {LatLng? fallback}) {
    final run = _frameQueue.then((_) => _showPins(pins, fallback));
    _frameQueue = run.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return run;
  }

  Future<void> _showPins(List<ShopPin> pins, LatLng? fallback) async {
    final controller = _mapController;
    if (controller == null) return;
    if (pins.isEmpty) {
      if (fallback != null) await moveTo(fallback);
      return;
    }
    var minLat = pins.first.position.latitude;
    var maxLat = minLat;
    var minLng = pins.first.position.longitude;
    var maxLng = minLng;
    for (final pin in pins.skip(1)) {
      minLat = math.min(minLat, pin.position.latitude);
      maxLat = math.max(maxLat, pin.position.latitude);
      minLng = math.min(minLng, pin.position.longitude);
      maxLng = math.max(maxLng, pin.position.longitude);
    }
    if (maxLat - minLat < 1e-6 && maxLng - minLng < 1e-6) {
      await controller.moveCamera(
        amap.CameraUpdate.newLatLngZoom(base.LatLng(minLat, minLng), 16),
        animated: false,
      );
      return;
    }
    final bounds = base.LatLngBounds(
      southwest: base.LatLng(minLat, minLng),
      northeast: base.LatLng(maxLat, maxLng),
    );
    // 店签最宽 228dp，以坐标尖角居中向两侧展开；除左右各留 120dp 外，
    // 上沿还要让开叠在地图上的标题卡。高德只支持四边同宽的 padding，
    // 所以先在四边留 132dp 收紧范围，再整体往下挪 64dp：
    // 上安全线约 196dp、下安全线约 417dp，店签和「我的位置」标签都落在里面。
    await controller.moveCamera(
      amap.CameraUpdate.newLatLngBounds(bounds, 132),
      animated: false,
    );
    await controller.moveCamera(
      amap.CameraUpdate.scrollBy(0, -64),
      animated: false,
    );
  }

  @override
  Future<LatLng> locate() async {
    if (!_initialized) {
      throw const MapException('地图服务还没准备好，稍等一下再试。');
    }
    var status = await Permission.locationWhenInUse.status;
    if (status.isDenied) {
      status = await Permission.locationWhenInUse.request();
    }
    if (!status.isGranted && !status.isLimited) {
      if (status.isPermanentlyDenied) {
        throw const MapException('定位权限被关掉了，到系统设置里给「馋」打开位置权限。');
      }
      throw const MapException('没拿到定位权限。允许定位后再点一次。');
    }
    try {
      final base.AMapLocation location;
      location = await amap.AMapLocationClient.instance.getCurrentLocation(
        options: const amap.AMapLocationOptions(
          accuracy: amap.AMapLocationAccuracy.high,
          timeout: Duration(seconds: 12),
        ),
      );
      return LatLng(location.latLng.latitude, location.latLng.longitude);
    } on PlatformException catch (error) {
      debugPrint('AMap locate failed: ${error.code} ${error.message}');
      final message = switch (error.code) {
        'permission_denied' => '没拿到定位权限。允许定位后再点一次。',
        'location_service_disabled' => '手机定位服务没开，打开后再试。',
        'location_timeout' => '这次定位超时了，到窗边或室外再试一次。',
        'location_busy' => '还在定位，等这一下结束再点。',
        _ => '这次没定上位，稍后再试。',
      };
      throw MapException(message);
    }
  }

  @override
  Future<void> moveTo(LatLng target, {double zoom = 16}) async {
    final controller = _mapController;
    if (controller == null) return;
    _viewCenter = target;
    await controller.moveCamera(
      amap.CameraUpdate.newLatLngZoom(
        base.LatLng(target.latitude, target.longitude),
        zoom,
      ),
    );
  }

  @override
  Future<void> movePickerTo(LatLng target, {double zoom = 16}) async {
    final controller = _pickerController;
    if (controller == null) return;
    _viewCenter = target;
    await controller.moveCamera(
      amap.CameraUpdate.newLatLngZoom(
        base.LatLng(target.latitude, target.longitude),
        zoom,
      ),
    );
  }

  @override
  Future<List<PlaceCandidate>> searchPlaces(String keyword) async {
    if (!_initialized) {
      throw const MapException('地图服务还没准备好，稍等一下再试。');
    }
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return const <PlaceCandidate>[];
    final center = _viewCenter ?? kDefaultMapCenter;
    try {
      final result = await amap.AMapPoiSearchClient.instance.searchAround(
        location: base.LatLng(center.latitude, center.longitude),
        keyword: trimmed,
        radius: 50000,
        options: const amap.AMapPoiSearchOptions(
          pageSize: 10,
          distanceSort: true,
        ),
      );
      final candidates = <PlaceCandidate>[];
      for (final poi in result.pois) {
        final name = poi.name.trim();
        if (name.isEmpty) continue;
        final address = poi.address?.trim();
        candidates.add(
          PlaceCandidate(
            name: name,
            location: LatLng(poi.location.latitude, poi.location.longitude),
            address: (address == null || address.isEmpty) ? null : address,
          ),
        );
      }
      return candidates;
    } on PlatformException catch (error) {
      debugPrint('AMap poi search failed: ${error.code}');
      throw const MapException('店名没搜成，稍后再试。也可以直接拖地图选点。');
    } on ArgumentError catch (error) {
      debugPrint('AMap poi search rejected: ${error.message}');
      throw const MapException('店名没搜成，稍后再试。也可以直接拖地图选点。');
    } catch (error) {
      debugPrint('AMap poi search failed: ${error.runtimeType}');
      throw const MapException('店名没搜成，稍后再试。也可以直接拖地图选点。');
    }
  }

  @override
  Future<String?> describe(LatLng location) async {
    if (!_initialized) return null;
    try {
      final result = await amap.AMapGeocodingClient.instance.reverseGeocode(
        location: base.LatLng(location.latitude, location.longitude),
        radius: 500,
      );
      final address = result.formattedAddress.trim();
      if (address.isNotEmpty) return address;
      final name = result.displayName.trim();
      return name.isEmpty ? null : name;
    } on PlatformException catch (error) {
      debugPrint('AMap reverse geocode failed: ${error.code}');
      return null;
    } catch (error) {
      debugPrint('AMap reverse geocode failed: ${error.runtimeType}');
      return null;
    }
  }
}

/// 选点地图的生命周期边界：只在进入选点时对齐一次搜索中心，
/// 页面因为输入或结果刷新而重建时，不把已经拖动过的中心拨回初始点。
/// 自绘店签和定位点不是同步就绪的；地图先出，标记画好一枚上一枚。
class _AmapFoodMap extends StatefulWidget {
  const _AmapFoodMap({
    required this.provider,
    required this.pins,
    required this.onPinTap,
  });

  final AmapMapProvider provider;
  final List<ShopPin> pins;
  final ValueChanged<int> onPinTap;

  @override
  State<_AmapFoodMap> createState() => _AmapFoodMapState();
}

class _AmapFoodMapState extends State<_AmapFoodMap> {
  static const Offset _shopAnchor = Offset(0.5, 58.5 / 61);
  static const Offset _meAnchor = Offset(0.5, 26 / 76);

  final Map<String, amap.Marker> _markers = <String, amap.Marker>{};
  final Set<String> _failed = <String>{};
  bool _painting = false;
  bool _again = false;
  bool _ready = false;
  double _pixelRatio = 1;

  String _keyOf(ShopPin pin) =>
      pin.shopId < 0 ? 'me' : 'shop:${pin.shopId}:${pin.title}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      widget.provider._ensureInitialized(context);
    }
    final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    if (ratio != _pixelRatio) {
      _pixelRatio = ratio;
      _markers.clear();
      _failed.clear();
      unawaited(_paintMissing());
    }
  }

  @override
  void didUpdateWidget(covariant _AmapFoodMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pins != widget.pins) unawaited(_paintMissing());
  }

  Future<void> _paintMissing() async {
    if (_painting) {
      _again = true;
      return;
    }
    _painting = true;
    try {
      do {
        _again = false;
        for (final pin in List<ShopPin>.of(widget.pins)) {
          final key = _keyOf(pin);
          if (_markers.containsKey(key) || _failed.contains(key)) continue;
          final Uint8List bytes;
          try {
            bytes = pin.shopId < 0
                ? await FoodMarkerArt.myLocation(pixelRatio: _pixelRatio)
                : await FoodMarkerArt.shop(pin.title, pixelRatio: _pixelRatio);
          } catch (error) {
            debugPrint('地图标记绘制失败：$error');
            _failed.add(key);
            continue;
          }
          if (!mounted) return;
          setState(() {
            _markers[key] = amap.Marker(
              position: base.LatLng(
                pin.position.latitude,
                pin.position.longitude,
              ),
              icon: amap.BitmapDescriptor.fromBytes(bytes),
              anchor: pin.shopId < 0 ? _meAnchor : _shopAnchor,
              zIndex: pin.shopId < 0 ? 2 : 3,
              onTap: (String _) {
                if (pin.shopId >= 0) widget.onPinTap(pin.shopId);
              },
            );
          });
        }
      } while (mounted && _again);
    } finally {
      _painting = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final markers = widget.pins
        .map((ShopPin pin) => _markers[_keyOf(pin)])
        .whereType<amap.Marker>()
        .toSet();
    final shops = widget.pins.where((ShopPin p) => p.shopId >= 0).toList();
    final first = shops.isEmpty ? null : shops.first;
    return amap.AMapWidget(
      initialCameraPosition: amap.CameraPosition(
        target: first == null
            ? const base.LatLng(31.2304, 121.4737)
            : base.LatLng(first.position.latitude, first.position.longitude),
        zoom: first == null ? 12 : (shops.length == 1 ? 16 : 13),
      ),
      markers: markers,
      mapLanguage: amap.MapLanguage.chinese,
      trafficEnabled: false,
      buildingsEnabled: false,
      labelsEnabled: true,
      compassEnabled: false,
      scaleEnabled: true,
      onMapCreated: (amap.AMapController controller) {
        widget.provider._mapController = controller;
        widget.provider._framePinsLater(widget.pins);
      },
    );
  }
}

class _AmapPicker extends StatefulWidget {
  const _AmapPicker({
    required this.provider,
    required this.initial,
    required this.onPicked,
  });

  final AmapMapProvider provider;
  final LatLng initial;
  final ValueChanged<PickedPlace> onPicked;

  @override
  State<_AmapPicker> createState() => _AmapPickerState();
}

class _AmapPickerState extends State<_AmapPicker> {
  bool _ready = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    final provider = widget.provider;
    provider._ensureInitialized(context);
    provider._viewCenter = widget.initial;
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    return amap.AMapWidget(
      initialCameraPosition: amap.CameraPosition(
        target: base.LatLng(widget.initial.latitude, widget.initial.longitude),
        zoom: 16,
      ),
      mapLanguage: amap.MapLanguage.chinese,
      trafficEnabled: false,
      buildingsEnabled: false,
      labelsEnabled: true,
      compassEnabled: false,
      scaleEnabled: false,
      onMapCreated: (amap.AMapController controller) {
        provider._pickerController = controller;
      },
      onCameraMove: (amap.CameraPosition position) {
        provider._viewCenter = LatLng(
          position.target.latitude,
          position.target.longitude,
        );
      },
      onCameraMoveEnd: (amap.CameraPosition position) {
        final center = LatLng(
          position.target.latitude,
          position.target.longitude,
        );
        provider._viewCenter = center;
        widget.onPicked(PickedPlace(location: center));
      },
    );
  }
}
