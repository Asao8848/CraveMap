import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/core/geo.dart';
import 'package:food_map/core/location_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('球面距离', () {
    test('同一点是 0，往返对称', () {
      const point = LatLng(31.2304, 121.4737);
      const other = LatLng(31.235, 121.480);
      expect(distanceMeters(point, point), 0);
      expect(
        distanceMeters(point, other),
        closeTo(distanceMeters(other, point), 1e-6),
      );
    });

    test('纬度一度约 111.2 公里，一点纬度约 111 米', () {
      expect(
        distanceMeters(const LatLng(0, 0), const LatLng(1, 0)),
        closeTo(111194.93, 0.1),
      );
      expect(
        distanceMeters(
          const LatLng(31.2304, 121.4737),
          const LatLng(31.2314, 121.4737),
        ),
        closeTo(111.195, 0.1),
      );
    });

    test('跨日期变更线走短的那边', () {
      expect(
        distanceMeters(const LatLng(0, 179.9), const LatLng(0, -179.9)),
        closeTo(22238.99, 0.1),
      );
    });

    test('对跖点不会因为浮点越界算出 NaN', () {
      final distance = distanceMeters(const LatLng(0, 0), const LatLng(0, 180));
      expect(distance.isFinite, isTrue);
      expect(distance, closeTo(20015086.8, 0.2));
    });
  });

  group('距离文案', () {
    test('不到一公里说米，再远说公里', () {
      expect(formatDistance(0), '0 米');
      expect(formatDistance(499.4), '499 米');
      expect(formatDistance(999), '999 米');
      expect(formatDistance(1000), '1 公里');
      expect(formatDistance(1500), '1.5 公里');
      expect(formatDistance(12500), '12.5 公里');
      expect(formatDistance(100000), '100 公里');
    });

    test('非法距离不拿来显示', () {
      expect(formatDistance(-1), '');
      expect(formatDistance(double.nan), '');
      expect(formatDistance(double.infinity), '');
    });
  });

  group('上次定位', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('没存过是空，存过再读还是同一个点', () async {
      final cache = SharedPreferencesLocationCache();
      expect(await cache.readLastLocation(), isNull);

      const location = LatLng(31.2304, 121.4737);
      await cache.saveLastLocation(location);
      expect(
        await SharedPreferencesLocationCache().readLastLocation(),
        location,
      );
    });

    test('坏值或越界坐标当成没存过', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'last_location_lat_v1': 95.0,
        'last_location_lng_v1': 121.4,
      });
      expect(await SharedPreferencesLocationCache().readLastLocation(), isNull);

      SharedPreferences.setMockInitialValues(<String, Object>{
        'last_location_lat_v1': 31.2,
      });
      expect(await SharedPreferencesLocationCache().readLastLocation(), isNull);
    });
  });
}
