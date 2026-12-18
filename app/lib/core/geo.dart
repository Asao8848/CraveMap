import 'dart:math' as math;

/// 业务自己的坐标类型，经纬度都按高德 GCJ-02 语义保存。
class LatLng {
  const LatLng(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  @override
  bool operator ==(Object other) =>
      other is LatLng &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);

  @override
  String toString() => 'LatLng($latitude, $longitude)';
}

/// 没有定位、也没有初始坐标时，只能先把镜头放在这里。
const LatLng kDefaultMapCenter = LatLng(31.2304, 121.4737);

const double _earthRadiusMeters = 6371000;

/// 两点之间的球面直线距离（米）。只用于本地排序和筛半径，不调任何地图接口。
double distanceMeters(LatLng from, LatLng to) {
  final lat1 = from.latitude * math.pi / 180;
  final lat2 = to.latitude * math.pi / 180;
  final dLat = (to.latitude - from.latitude) * math.pi / 180;
  final dLng = (to.longitude - from.longitude) * math.pi / 180;
  final sinLat = math.sin(dLat / 2);
  final sinLng = math.sin(dLng / 2);
  final a = sinLat * sinLat + math.cos(lat1) * math.cos(lat2) * sinLng * sinLng;
  final clamped = a.clamp(0.0, 1.0);
  final c = 2 * math.atan2(math.sqrt(clamped), math.sqrt(1 - clamped));
  return _earthRadiusMeters * c;
}

/// 给人看的距离：不到一公里说米，再远说公里。
String formatDistance(double meters) {
  if (meters.isNaN || meters.isInfinite || meters < 0) return '';
  if (meters < 1000) return '${meters.round()} 米';
  final km = meters / 1000;
  if (km < 100) {
    final text = km.toStringAsFixed(1);
    return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text} 公里';
  }
  return '${km.round()} 公里';
}
