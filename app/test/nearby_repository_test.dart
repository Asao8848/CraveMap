import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/core/geo.dart';
import 'package:food_map/data/db.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late ShopRepository repo;

  setUp(() async {
    db = await AppDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    repo = ShopRepository(db);
  });

  tearDown(() async {
    await repo.close();
  });

  Future<int> addAt(
    String name,
    double? lat,
    double? lng, {
    List<Dish> dishes = const <Dish>[],
  }) {
    return repo.addShop(Shop(name: name, lat: lat, lng: lng, dishes: dishes));
  }

  test('只筛带坐标且在半径里的店，按距离近到远，同距按 id', () async {
    const origin = LatLng(31.2304, 121.4737);
    final atOrigin = await addAt('就在这儿', 31.2304, 121.4737);
    final north = await addAt(
      '北边面馆',
      31.2314,
      121.4737,
      dishes: const <Dish>[Dish(name: '牛肉面', verdict: 3)],
    );
    final northTwin = await addAt('同位置的北边分店', 31.2314, 121.4737);
    final far = await addAt('再远一点', 31.2504, 121.4737);
    final outside = await addAt('出了三公里', 31.2704, 121.4737);
    await addAt('还没定位的店', null, null);
    final east = await addAt('东边咖啡', 31.2304, 121.4757);
    final west = await addAt('西边咖啡', 31.2304, 121.4727);

    final nearby = await repo.getNearbyShops(
      origin: origin,
      radiusMeters: 3000,
    );

    expect(nearby.map((item) => item.shop.id), <int>[
      atOrigin,
      west,
      north,
      northTwin,
      east,
      far,
    ]);
    expect(nearby.map((item) => item.shop.id), isNot(contains(outside)));
    expect(nearby.first.distanceMeters, 0);
    expect(
      nearby[1].distanceMeters,
      closeTo(distanceMeters(origin, const LatLng(31.2304, 121.4727)), 1e-9),
    );
    expect(nearby[1].distanceMeters, closeTo(95.1, 0.1));
    expect(nearby[2].distanceMeters, closeTo(111.2, 0.1));
    expect(nearby[2].distanceMeters, nearby[3].distanceMeters);
    expect(nearby[2].shop.id, lessThan(nearby[3].shop.id!));
    expect(nearby[4].distanceMeters, closeTo(190.2, 0.2));
    expect(nearby[5].distanceMeters, closeTo(2224.0, 0.2));
    expect(nearby[2].shop.name, '北边面馆');
    expect(nearby[2].shop.dishes.single.name, '牛肉面');
    expect(nearby[2].shop.dishes.single.verdict, 3);
    expect(nearby.last.shop.id, far);
  });

  test('圆边按真实距离判定，半径为零也能找到同一点', () async {
    const origin = LatLng(31.2304, 121.4737);
    final edge = await addAt('圆边上的店', 31.2404, 121.4737);
    final atOrigin = await addAt('原点', 31.2304, 121.4737);
    await addAt('另一个原点', 31.2304, 121.4737);
    final edgeDistance = distanceMeters(
      origin,
      const LatLng(31.2404, 121.4737),
    );

    expect(
      await repo.getNearbyShops(origin: origin, radiusMeters: 0),
      hasLength(2),
    );
    expect(
      await repo.getNearbyShops(
        origin: origin,
        radiusMeters: edgeDistance - 0.01,
      ),
      hasLength(2),
    );
    final withEdge = await repo.getNearbyShops(
      origin: origin,
      radiusMeters: edgeDistance + 0.01,
    );
    expect(withEdge.map((item) => item.shop.id), contains(edge));
    expect(withEdge.map((item) => item.shop.id), contains(atOrigin));
    expect(withEdge.last.shop.id, edge);
  });

  test('跨日期变更线的附近店也能被找到', () async {
    final across = await addAt('海那边的店', 0, 179.99);
    await addAt('同侧但更远', 0, -179.9);
    final nearby = await repo.getNearbyShops(
      origin: const LatLng(0, -179.99),
      radiusMeters: 3000,
    );
    expect(nearby.map((item) => item.shop.id), <int>[across]);
    expect(nearby.single.distanceMeters, closeTo(2224.0, 0.2));
  });

  test('坐标或半径不合法时明确拒绝，不返回一锅乱账', () async {
    Future<Object?> call(LatLng origin, double radius) async {
      try {
        await repo.getNearbyShops(origin: origin, radiusMeters: radius);
        return null;
      } catch (error) {
        return error;
      }
    }

    expect(await call(const LatLng(double.nan, 0), 100), isA<ArgumentError>());
    expect(await call(const LatLng(91, 0), 100), isA<ArgumentError>());
    expect(await call(const LatLng(0, 181), 100), isA<ArgumentError>());
    expect(await call(const LatLng(31, 121), -1), isA<ArgumentError>());
    expect(await call(const LatLng(31, 121), double.nan), isA<ArgumentError>());
  });
}
