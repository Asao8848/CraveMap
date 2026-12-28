import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';

import '../core/geo.dart';
import 'models.dart';

/// 附近查询的结果：店还在，顺带它离当前点有多远。
class NearbyShop {
  const NearbyShop({required this.shop, required this.distanceMeters});

  final Shop shop;
  final double distanceMeters;
}

/// UI 只认这几个动作，不直接碰 SQL。
abstract interface class ShopStore {
  Future<List<Shop>> getShops();

  Future<Shop?> getShop(int id);

  /// 只查自己库里的店，不调地图服务；结果按从近到远排。
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  });

  Future<int> addShop(Shop shop);

  Future<void> updateShop(Shop shop);

  Future<void> deleteShop(int id);
}

class ShopRepository implements ShopStore {
  ShopRepository(this._db);

  final Database _db;

  Future<void> close() => _db.close();

  @override
  Future<List<Shop>> getShops() async {
    final shopRows = await _db.query(
      'shops',
      orderBy: 'updated_at DESC, id DESC',
    );
    if (shopRows.isEmpty) return const <Shop>[];

    final dishRows = await _db.query('dishes', orderBy: 'id ASC');
    final dishesByShop = <int, List<Dish>>{};
    for (final row in dishRows) {
      final shopId = row['shop_id'] as int;
      dishesByShop.putIfAbsent(shopId, () => <Dish>[]).add(Dish.fromRow(row));
    }

    final companionRows = await _db.query(
      'shop_companions',
      columns: <String>['shop_id', 'name'],
      orderBy: 'id ASC',
    );
    final companionsByShop = <int, List<String>>{};
    for (final row in companionRows) {
      final shopId = row['shop_id'] as int;
      companionsByShop
          .putIfAbsent(shopId, () => <String>[])
          .add(row['name'] as String);
    }

    return shopRows
        .map(
          (row) {
            final shopId = row['id'] as int;
            return _shopFromRow(
              row,
              dishesByShop[shopId] ?? const <Dish>[],
              companionsByShop[shopId] ?? const <String>[],
            );
          },
        )
        .toList(growable: false);
  }

  @override
  Future<Shop?> getShop(int id) async {
    final shopRows = await _db.query(
      'shops',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (shopRows.isEmpty) return null;
    final dishRows = await _db.query(
      'dishes',
      where: 'shop_id = ?',
      whereArgs: <Object?>[id],
      orderBy: 'id ASC',
    );
    final companionRows = await _db.query(
      'shop_companions',
      columns: <String>['name'],
      where: 'shop_id = ?',
      whereArgs: <Object?>[id],
      orderBy: 'id ASC',
    );
    return _shopFromRow(
      shopRows.first,
      dishRows.map(Dish.fromRow).toList(growable: false),
      companionRows.map((row) => row['name'] as String).toList(growable: false),
    );
  }

  static const double _earthRadiusMeters = 6371000;

  static double _degrees(double radians) => radians * 180 / math.pi;

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) async {
    if (!origin.latitude.isFinite ||
        !origin.longitude.isFinite ||
        origin.latitude < -90 ||
        origin.latitude > 90 ||
        origin.longitude < -180 ||
        origin.longitude > 180) {
      throw ArgumentError.value(origin, 'origin', '定位坐标不合法');
    }
    if (!radiusMeters.isFinite || radiusMeters < 0) {
      throw ArgumentError.value(radiusMeters, 'radiusMeters', '半径不合法');
    }

    // 先用一个小余量的外接矩形让 SQLite 粗筛（走 lat,lng 索引），再精确算球面距离。
    // 球面弧长比同纬度切面略长，1% 余量足够避免把圆边上的店漏掉。
    final latDelta = _degrees(radiusMeters * 1.01 / _earthRadiusMeters);
    final cosLat = math.cos(origin.latitude * math.pi / 180).abs();
    final lngDelta = cosLat < 1e-6
        ? 180.0
        : _degrees(radiusMeters * 1.01 / (_earthRadiusMeters * cosLat));
    final minLat = math.max(-90.0, origin.latitude - latDelta);
    final maxLat = math.min(90.0, origin.latitude + latDelta);
    final minLng = origin.longitude - lngDelta;
    final maxLng = origin.longitude + lngDelta;

    var where = 'lat IS NOT NULL AND lng IS NOT NULL AND lat BETWEEN ? AND ?';
    final whereArgs = <Object?>[minLat, maxLat];
    // 只有不跨日期变更线时才在 SQL 里限制经度；跨了宁可在 Dart 里多筛一点。
    if (minLng >= -180 && maxLng <= 180) {
      where += ' AND lng BETWEEN ? AND ?';
      whereArgs.addAll(<Object?>[minLng, maxLng]);
    }

    final shopRows = await _db.query(
      'shops',
      where: where,
      whereArgs: whereArgs,
      orderBy: 'id ASC',
    );
    if (shopRows.isEmpty) return const <NearbyShop>[];

    final ids = shopRows.map((row) => row['id'] as int).toList(growable: false);
    final placeholders = List<String>.filled(ids.length, '?').join(', ');
    final dishRows = await _db.query(
      'dishes',
      where: 'shop_id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'id ASC',
    );
    final dishesByShop = <int, List<Dish>>{};
    for (final row in dishRows) {
      final shopId = row['shop_id'] as int;
      dishesByShop.putIfAbsent(shopId, () => <Dish>[]).add(Dish.fromRow(row));
    }

    final companionRows = await _db.query(
      'shop_companions',
      columns: <String>['shop_id', 'name'],
      where: 'shop_id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'id ASC',
    );
    final companionsByShop = <int, List<String>>{};
    for (final row in companionRows) {
      final shopId = row['shop_id'] as int;
      companionsByShop
          .putIfAbsent(shopId, () => <String>[])
          .add(row['name'] as String);
    }

    final nearby = <NearbyShop>[];
    for (final row in shopRows) {
      final shopId = row['id'] as int;
      final shop = _shopFromRow(
        row,
        dishesByShop[shopId] ?? const <Dish>[],
        companionsByShop[shopId] ?? const <String>[],
      );
      final distance = distanceMeters(origin, LatLng(shop.lat!, shop.lng!));
      if (distance <= radiusMeters) {
        nearby.add(NearbyShop(shop: shop, distanceMeters: distance));
      }
    }
    nearby.sort((a, b) {
      final byDistance = a.distanceMeters.compareTo(b.distanceMeters);
      if (byDistance != 0) return byDistance;
      return (a.shop.id ?? 0).compareTo(b.shop.id ?? 0);
    });
    return List<NearbyShop>.unmodifiable(nearby);
  }

  @override
  Future<int> addShop(Shop shop) async {
    final clean = _normalizeAndValidate(shop);
    return _db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final id = await txn.insert('shops', <String, Object?>{
        'name': clean.name,
        'lat': clean.lat,
        'lng': clean.lng,
        'address': clean.address,
        'category': clean.category,
        'verdict': clean.verdict,
        'note': clean.note,
        'table_photo_path': clean.tablePhotoPath,
        'created_at': now,
        'updated_at': now,
      });
      for (final dish in clean.dishes) {
        await txn.insert('dishes', <String, Object?>{
          'shop_id': id,
          'name': dish.name,
          'verdict': dish.verdict,
          'note': dish.note,
          'photo_path': _nullable(dish.photoPath),
          'created_at': now,
        });
      }
      for (final companion in clean.companions) {
        await txn.insert('shop_companions', <String, Object?>{
          'shop_id': id,
          'name': companion,
          'created_at': now,
        });
      }
      return id;
    });
  }

  @override
  Future<void> updateShop(Shop shop) async {
    final id = shop.id;
    if (id == null) {
      throw ArgumentError('更新店铺需要 id');
    }
    final clean = _normalizeAndValidate(shop);
    await _db.transaction((txn) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final changed = await txn.update(
        'shops',
        <String, Object?>{
          'name': clean.name,
          'lat': clean.lat,
          'lng': clean.lng,
          'address': clean.address,
          'category': clean.category,
          'verdict': clean.verdict,
          'note': clean.note,
          'table_photo_path': clean.tablePhotoPath,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: <Object?>[id],
      );
      if (changed == 0) {
        throw StateError('这家店已经不在库里了（id=$id）');
      }

      // 同席人按这次交来的整份名单重记：删掉、按原顺序写回，名字不攒旧账。
      await txn.delete(
        'shop_companions',
        where: 'shop_id = ?',
        whereArgs: <Object?>[id],
      );
      for (final companion in clean.companions) {
        await txn.insert('shop_companions', <String, Object?>{
          'shop_id': id,
          'name': companion,
          'created_at': now,
        });
      }

      final existingRows = await txn.query(
        'dishes',
        columns: <String>['id'],
        where: 'shop_id = ?',
        whereArgs: <Object?>[id],
      );
      final existingIds = existingRows.map((row) => row['id'] as int).toSet();
      final keptIds = <int>{};

      for (final dish in clean.dishes) {
        final dishId = dish.id;
        if (dishId != null && existingIds.contains(dishId)) {
          // 保留菜品的 id；照片按这次表单交来的完整值保存，null 表示去掉了。
          // 表单会把没动过的旧路径原样带回来，所以这里不用“null 即保留”的旧规则。
          await txn.update(
            'dishes',
            <String, Object?>{
              'name': dish.name,
              'verdict': dish.verdict,
              'note': dish.note,
              'photo_path': _nullable(dish.photoPath),
            },
            where: 'id = ? AND shop_id = ?',
            whereArgs: <Object?>[dishId, id],
          );
          keptIds.add(dishId);
        } else {
          await txn.insert('dishes', <String, Object?>{
            'shop_id': id,
            'name': dish.name,
            'verdict': dish.verdict,
            'note': dish.note,
            'photo_path': _nullable(dish.photoPath),
            'created_at': now,
          });
        }
      }

      for (final removedId in existingIds.difference(keptIds)) {
        await txn.delete(
          'dishes',
          where: 'id = ? AND shop_id = ?',
          whereArgs: <Object?>[removedId, id],
        );
      }
    });
  }

  @override
  Future<void> deleteShop(int id) async {
    // dishes.shop_id 有 ON DELETE CASCADE，删店时菜品一起走。
    await _db.delete('shops', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Shop _normalizeAndValidate(Shop shop) {
    final name = shop.name.trim();
    if (name.isEmpty) {
      throw ArgumentError('店名不能为空');
    }
    _checkVerdict(shop.verdict);
    final lat = shop.lat;
    final lng = shop.lng;
    if ((lat == null) != (lng == null)) {
      throw ArgumentError('经纬度要么都有，要么都没有');
    }
    if (lat != null && (lat < -90 || lat > 90 || lat.isNaN)) {
      throw ArgumentError('纬度超出范围');
    }
    if (lng != null && (lng < -180 || lng > 180 || lng.isNaN)) {
      throw ArgumentError('经度超出范围');
    }
    if (shop.verdict != null && !verdictLabels.containsKey(shop.verdict)) {
      throw ArgumentError('未知的馋度：${shop.verdict}');
    }

    final dishes = <Dish>[];
    for (final dish in shop.dishes) {
      final dishName = dish.name.trim();
      if (dishName.isEmpty) {
        throw ArgumentError('菜名不能为空');
      }
      _checkVerdict(dish.verdict);
      dishes.add(
        Dish(
          id: dish.id,
          name: dishName,
          verdict: dish.verdict,
          note: _nullable(dish.note),
          photoPath: _nullable(dish.photoPath),
        ),
      );
    }

    final companions = <String>[];
    for (final raw in shop.companions) {
      final companion = raw.trim();
      if (companion.isEmpty || companions.contains(companion)) continue;
      companions.add(companion);
    }

    return Shop(
      id: shop.id,
      name: name,
      lat: lat,
      lng: lng,
      address: _nullable(shop.address),
      category: _nullable(shop.category),
      verdict: shop.verdict,
      note: _nullable(shop.note),
      tablePhotoPath: _nullable(shop.tablePhotoPath),
      companions: List<String>.unmodifiable(companions),
      dishes: List<Dish>.unmodifiable(dishes),
    );
  }

  void _checkVerdict(int? verdict) {
    if (verdict != null && !verdictLabels.containsKey(verdict)) {
      throw ArgumentError('未知的馋度档位：$verdict');
    }
  }

  static String? _nullable(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static Shop _shopFromRow(
    Map<String, Object?> row,
    List<Dish> dishes,
    List<String> companions,
  ) {
    return Shop(
      id: row['id'] as int?,
      name: row['name'] as String,
      lat: (row['lat'] as num?)?.toDouble(),
      lng: (row['lng'] as num?)?.toDouble(),
      address: row['address'] as String?,
      category: row['category'] as String?,
      verdict: row['verdict'] as int?,
      note: row['note'] as String?,
      tablePhotoPath: row['table_photo_path'] as String?,
      companions: companions,
      dishes: dishes,
      createdAt: row['created_at'] as int?,
    );
  }
}
