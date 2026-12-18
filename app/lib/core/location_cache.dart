import 'package:shared_preferences/shared_preferences.dart';

import 'geo.dart';

/// 上一次真实定到的位置。只用来在断网或定位失败时继续排附近，不当成新定位。
abstract interface class LocationCache {
  Future<LatLng?> readLastLocation();
  Future<void> saveLastLocation(LatLng location);
}

class MemoryLocationCache implements LocationCache {
  MemoryLocationCache([this.value]);

  LatLng? value;

  @override
  Future<LatLng?> readLastLocation() async => value;

  @override
  Future<void> saveLastLocation(LatLng location) async => value = location;
}

class SharedPreferencesLocationCache implements LocationCache {
  static const _latKey = 'last_location_lat_v1';
  static const _lngKey = 'last_location_lng_v1';

  @override
  Future<LatLng?> readLastLocation() async {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble(_latKey);
    final lng = prefs.getDouble(_lngKey);
    if (lat == null || lng == null) return null;
    if (!lat.isFinite || !lng.isFinite) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat, lng);
  }

  @override
  Future<void> saveLastLocation(LatLng location) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_latKey, location.latitude);
    await prefs.setDouble(_lngKey, location.longitude);
  }
}
