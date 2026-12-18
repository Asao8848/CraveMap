import 'package:material_ui/material_ui.dart';

import '../core/geo.dart';

// 坐标类型跟着业务走，业务数据层不依赖高德。旧调用点仍可从本文件拿到 LatLng。
export '../core/geo.dart' show LatLng;

class ShopPin {
  const ShopPin({
    required this.shopId,
    required this.title,
    required this.position,
  });

  final int shopId;
  final String title;
  final LatLng position;
}

class MapException implements Exception {
  const MapException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 按店名找出来的候选地点，坐标是 GCJ-02。
class PlaceCandidate {
  const PlaceCandidate({
    required this.name,
    required this.location,
    this.address,
  });

  final String name;
  final LatLng location;
  final String? address;
}

/// 地图选点页给回来的结果。
///
/// [address] 为 null 表示这次没有可用的地址信息（调用方保留原地址）；
/// 为空字符串表示这个点确认没有认出来（调用方别拿旧地址糊上去）。
class PickedPlace {
  const PickedPlace({required this.location, this.address, this.name});

  final LatLng location;
  final String? address;
  final String? name;
}

/// 业务只认这一层。换地图厂商时新写一个实现，不碰店铺数据。
abstract class MapProvider {
  /// 底图 + 我记录的标记点；点中标记返回 shopId。
  Widget buildMap({
    required List<ShopPin> pins,
    required ValueChanged<int> onPinTap,
  });

  /// 录入时的地图选点：初始镜头在 [initial]，镜头停下后回调中心点。
  Widget buildPicker({
    required LatLng initial,
    required ValueChanged<PickedPlace> onPicked,
  });

  /// 定位一次，返回 GCJ-02 坐标。
  Future<LatLng> locate();

  /// 按店名找候选（带坐标、地址）。只在用户主动搜店时调用，别拿它刷额度。
  Future<List<PlaceCandidate>> searchPlaces(String keyword);
}

/// 可移动视角的地图实现可选实现这个能力。
abstract interface class MapCameraControl {
  Future<void> moveTo(LatLng target, {double zoom = 16});
}

/// 可选能力：把一组标记同时放进视野。首页用它一次看清我的位置和附近店签。
abstract interface class MapPinFraming {
  /// 没有标记时退回 [fallback]；只有一枚标记时以它为中心放大。
  Future<void> showPins(List<ShopPin> pins, {LatLng? fallback});
}

/// 选点地图自己的镜头控制，和主页地图分开，免得互相抢同一个控制器。
abstract interface class MapPickerCameraControl {
  Future<void> movePickerTo(LatLng target, {double zoom = 16});
}

/// 定位、搜索、初始化 SDK 之前先备好地图服务。只在用户已同意隐私说明后调用。
abstract interface class MapLifecycle {
  void prepare(BuildContext context);
}

/// 可选能力：把坐标认成一句地址。认不出或额度/网络失败时返回 null。
abstract interface class MapReverseGeocoder {
  Future<String?> describe(LatLng location);
}
