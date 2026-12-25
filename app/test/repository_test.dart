import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:food_map/core/geo.dart';
import 'package:food_map/data/db.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';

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

  test('新建库包含 shops、dishes、同席照列和索引，且外键开启', () async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('shops', 'dishes', 'shop_companions') ORDER BY name",
    );
    expect(tables.map((row) => row['name']).toList(), <String>[
      'dishes',
      'shop_companions',
      'shops',
    ]);

    final indexes = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' AND name IN ('idx_shops_lat_lng', 'idx_dishes_shop_id', 'idx_shop_companions_shop_id') ORDER BY name",
    );
    expect(indexes.map((row) => row['name']).toList(), <String>[
      'idx_dishes_shop_id',
      'idx_shop_companions_shop_id',
      'idx_shops_lat_lng',
    ]);
    final foreignKeys = await db.rawQuery('PRAGMA foreign_keys');
    expect(foreignKeys.single.values.single, 1);
    final shopColumns = await db.rawQuery('PRAGMA table_info(shops)');
    expect(shopColumns.map((row) => row['name']), contains('table_photo_path'));
  });

  test('新增店铺和多道菜，空白可选字段落成 NULL', () async {
    final id = await repo.addShop(
      const Shop(
        name: '  巷口牛肉面  ',
        category: ' 面馆 ',
        address: '   ',
        verdict: 2,
        note: ' 汤头很香 ',
        tablePhotoPath: '   ',
        dishes: <Dish>[
          Dish(name: ' 红烧牛肉面 ', verdict: 3, note: ' 下次少辣 '),
          Dish(name: '凉拌黄瓜', note: '   '),
        ],
      ),
    );
    expect(id, greaterThan(0));

    final shops = await repo.getShops();
    expect(shops, hasLength(1));
    final shop = shops.single;
    expect(shop.name, '巷口牛肉面');
    expect(shop.category, '面馆');
    expect(shop.address, isNull);
    expect(shop.lat, isNull);
    expect(shop.lng, isNull);
    expect(shop.verdict, 2);
    expect(shop.note, '汤头很香');
    expect(shop.tablePhotoPath, isNull);
    expect(shop.dishes, hasLength(2));
    expect(shop.dishes[0].id, isNotNull);
    expect(shop.dishes[0].name, '红烧牛肉面');
    expect(shop.dishes[0].verdict, 3);
    expect(shop.dishes[0].note, '下次少辣');
    expect(shop.dishes[1].id, greaterThan(shop.dishes[0].id!));
    expect(shop.dishes[1].name, '凉拌黄瓜');
    expect(shop.dishes[1].verdict, isNull);
    expect(shop.dishes[1].note, isNull);

    final single = await repo.getShop(id);
    expect(single?.name, '巷口牛肉面');
    expect(single?.dishes.map((dish) => dish.name), <String>['红烧牛肉面', '凉拌黄瓜']);
    expect(await repo.getShop(9999), isNull);
  });

  test('编辑保留旧菜 id，照片按提交值保留、新增、替换或清掉', () async {
    final id = await repo.addShop(
      const Shop(
        name: '巷口牛肉面',
        category: '面馆',
        verdict: 2,
        dishes: <Dish>[
          Dish(name: '红烧牛肉面', verdict: 3, photoPath: 'photos/noodle.jpg'),
          Dish(name: '凉拌黄瓜', verdict: 1),
        ],
      ),
    );
    final before = (await repo.getShop(id))!;
    final keptId = before.dishes[0].id!;
    final removedId = before.dishes[1].id!;

    await repo.updateShop(
      Shop(
        id: id,
        name: ' 巷口牛肉面·新店 ',
        lat: 31.2304,
        lng: 121.4737,
        address: '和平路 12 号',
        category: '面馆',
        verdict: 3,
        note: ' 周末要排队 ',
        dishes: <Dish>[
          Dish(
            id: keptId,
            name: '红烧牛肉面（大碗）',
            verdict: 3,
            note: '加面',
            // 没换照片：表单把原来的相对路径原样交回来。
            photoPath: 'photos/noodle.jpg',
          ),
          const Dish(
            name: '冰豆浆',
            verdict: 2,
            note: '解辣',
            photoPath: 'photos/soy_milk.jpg',
          ),
        ],
      ),
    );

    final after = (await repo.getShop(id))!;
    expect(after.id, id);
    expect(after.name, '巷口牛肉面·新店');
    expect(after.lat, closeTo(31.2304, 1e-9));
    expect(after.lng, closeTo(121.4737, 1e-9));
    expect(after.address, '和平路 12 号');
    expect(after.verdict, 3);
    expect(after.note, '周末要排队');
    expect(after.dishes, hasLength(2));
    expect(after.dishes[0].id, keptId);
    expect(after.dishes[0].name, '红烧牛肉面（大碗）');
    expect(after.dishes[0].note, '加面');
    expect(after.dishes[0].photoPath, 'photos/noodle.jpg');
    expect(after.dishes[1].id, isNot(removedId));
    expect(after.dishes[1].name, '冰豆浆');
    expect(after.dishes[1].verdict, 2);
    expect(after.dishes[1].photoPath, 'photos/soy_milk.jpg');

    // 再编辑一次：第一道明确去掉图，第二道换成新图，id 仍不动。
    final soyId = after.dishes[1].id!;
    await repo.updateShop(
      Shop(
        id: id,
        name: after.name,
        dishes: <Dish>[
          Dish(
            id: keptId,
            name: '红烧牛肉面（大碗）',
            verdict: 3,
            note: '加面',
            photoPath: null,
          ),
          Dish(
            id: soyId,
            name: '冰豆浆',
            verdict: 2,
            note: '解辣',
            photoPath: 'photos/soy_milk_new.jpg',
          ),
        ],
      ),
    );
    final cleared = (await repo.getShop(id))!;
    expect(cleared.dishes[0].id, keptId);
    expect(cleared.dishes[0].photoPath, isNull);
    expect(cleared.dishes[1].id, soyId);
    expect(cleared.dishes[1].photoPath, 'photos/soy_milk_new.jpg');

    final orphan = await db.query(
      'dishes',
      where: 'id = ?',
      whereArgs: <Object?>[removedId],
    );
    expect(orphan, isEmpty);
  });

  test('同席照选填：新增、编辑保留或换新，去掉后存 NULL', () async {
    final id = await repo.addShop(
      const Shop(
        name: '巷口牛肉面',
        tablePhotoPath: ' photos/table_1.jpg ',
        dishes: <Dish>[Dish(name: '红烧牛肉面')],
      ),
    );
    final added = (await repo.getShop(id))!;
    expect(added.tablePhotoPath, 'photos/table_1.jpg');

    // 只改菜名，把原来的同席照相对路径原样交回。
    final dish = added.dishes.single;
    await repo.updateShop(
      Shop(
        id: id,
        name: added.name,
        tablePhotoPath: added.tablePhotoPath,
        dishes: <Dish>[
          Dish(id: dish.id, name: '红烧牛肉面（大碗）', photoPath: dish.photoPath),
        ],
      ),
    );
    final kept = (await repo.getShop(id))!;
    expect(kept.tablePhotoPath, 'photos/table_1.jpg');
    expect(kept.dishes.single.note, isNull);

    await repo.updateShop(
      Shop(
        id: id,
        name: kept.name,
        tablePhotoPath: 'photos/table_2.jpg',
        dishes: <Dish>[
          Dish(id: dish.id, name: '红烧牛肉面（大碗）', photoPath: dish.photoPath),
        ],
      ),
    );
    expect((await repo.getShop(id))!.tablePhotoPath, 'photos/table_2.jpg');

    await repo.updateShop(
      Shop(
        id: id,
        name: kept.name,
        tablePhotoPath: '   ',
        dishes: <Dish>[
          Dish(id: dish.id, name: '红烧牛肉面（大碗）', photoPath: dish.photoPath),
        ],
      ),
    );
    expect((await repo.getShop(id))!.tablePhotoPath, isNull);
  });

  test('v1 旧库原位迁到 v2：旧店旧菜不丢，补上的同席照重开后还在', () async {
    final tempDir = await Directory.systemTemp.createTemp('food_map_migrate_');
    final dbPath = p.join(tempDir.path, 'food_map.db');
    Database? old;
    Database? upgraded;
    try {
      old = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE shops (
                id         INTEGER PRIMARY KEY AUTOINCREMENT,
                name       TEXT    NOT NULL,
                lat        REAL,
                lng        REAL,
                address    TEXT,
                category   TEXT,
                verdict    INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3),
                note       TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)',
            );
            await db.execute('''
              CREATE TABLE dishes (
                id         INTEGER PRIMARY KEY AUTOINCREMENT,
                shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
                name       TEXT    NOT NULL,
                verdict    INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3),
                note       TEXT,
                photo_path TEXT,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)',
            );
          },
        ),
      );
      final oldId = await old.insert('shops', <String, Object?>{
        'name': '旧馆子',
        'lat': 31.2304,
        'lng': 121.4737,
        'address': '和平路 12 号',
        'category': '面馆',
        'verdict': 3,
        'note': '搬店前常去',
        'created_at': 100,
        'updated_at': 100,
      });
      await old.insert('dishes', <String, Object?>{
        'shop_id': oldId,
        'name': '招牌面',
        'verdict': 2,
        'note': '多加一份葱',
        'photo_path': 'photos/dish_old.png',
        'created_at': 100,
      });
      await old.close();
      old = null;

      upgraded = await AppDatabase.open(
        path: dbPath,
        factory: databaseFactoryFfi,
      );
      expect(await upgraded.getVersion(), AppDatabase.schemaVersion);
      final repo = ShopRepository(upgraded);
      final before = (await repo.getShop(oldId))!;
      expect(before.name, '旧馆子');
      expect(before.lat, closeTo(31.2304, 1e-9));
      expect(before.lng, closeTo(121.4737, 1e-9));
      expect(before.address, '和平路 12 号');
      expect(before.category, '面馆');
      expect(before.verdict, 3);
      expect(before.note, '搬店前常去');
      expect(before.tablePhotoPath, isNull);
      expect(before.companions, isEmpty);
      expect(before.dishes, hasLength(1));
      expect(before.dishes.single.id, isNotNull);
      expect(before.dishes.single.name, '招牌面');
      expect(before.dishes.single.verdict, 2);
      expect(before.dishes.single.note, '多加一份葱');
      expect(before.dishes.single.photoPath, 'photos/dish_old.png');

      await repo.updateShop(
        Shop(
          id: oldId,
          name: before.name,
          lat: before.lat,
          lng: before.lng,
          address: before.address,
          category: before.category,
          verdict: before.verdict,
          note: before.note,
          tablePhotoPath: 'photos/table_new.jpg',
          dishes: before.dishes,
        ),
      );
      await upgraded.close();
      upgraded = null;

      upgraded = await AppDatabase.open(
        path: dbPath,
        factory: databaseFactoryFfi,
      );
      final after = (await ShopRepository(upgraded).getShop(oldId))!;
      expect(after.tablePhotoPath, 'photos/table_new.jpg');
      expect(after.dishes.single.photoPath, 'photos/dish_old.png');
    } finally {
      if (old != null) await old.close();
      if (upgraded != null) await upgraded.close();
      await tempDir.delete(recursive: true);
    }
  });

  test('删除店铺会级联清掉它名下的菜', () async {
    final id = await repo.addShop(
      const Shop(
        name: '临时小店',
        dishes: <Dish>[
          Dish(name: '招牌一'),
          Dish(name: '招牌二'),
        ],
      ),
    );
    expect(await db.query('dishes'), hasLength(2));

    await repo.deleteShop(id);

    expect(await repo.getShop(id), isNull);
    expect(await repo.getShops(), isEmpty);
    expect(await db.query('dishes'), isEmpty);
    expect(await db.query('shops'), isEmpty);
  });

  test('非法输入落库前被挡住', () async {
    await expectLater(
      repo.addShop(const Shop(name: '   ')),
      throwsArgumentError,
    );
    await expectLater(
      repo.addShop(const Shop(name: '店', verdict: 9)),
      throwsArgumentError,
    );
    await expectLater(
      repo.addShop(
        const Shop(
          name: '店',
          dishes: <Dish>[Dish(name: '  ')],
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      repo.addShop(const Shop(name: '店', lat: 31.2)),
      throwsArgumentError,
    );
    await expectLater(
      repo.addShop(const Shop(name: '店', lat: 31.2, lng: 181)),
      throwsArgumentError,
    );
    await expectLater(
      repo.updateShop(const Shop(name: '没 id')),
      throwsArgumentError,
    );
    await expectLater(
      repo.updateShop(const Shop(id: 404, name: '不存在')),
      throwsA(isA<StateError>()),
    );
    expect(await repo.getShops(), isEmpty);
  });

  test('关闭数据库再打开同一文件，店铺和菜都还在', () async {
    final tempDir = await Directory.systemTemp.createTemp('food_map_reopen_');
    final dbPath = p.join(tempDir.path, 'food_map.db');
    Database? first;
    Database? second;
    try {
      first = await AppDatabase.open(path: dbPath, factory: databaseFactoryFfi);
      final firstRepo = ShopRepository(first);
      final id = await firstRepo.addShop(
        const Shop(
          name: '巷口牛肉面',
          category: '面馆',
          verdict: 2,
          note: '下次还来',
          dishes: <Dish>[Dish(name: '红烧牛肉面', verdict: 3, note: '汤头很香')],
        ),
      );
      await firstRepo.close();
      first = null;

      second = await AppDatabase.open(
        path: dbPath,
        factory: databaseFactoryFfi,
      );
      final reread = await ShopRepository(second).getShop(id);
      expect(reread, isNotNull);
      expect(reread!.name, '巷口牛肉面');
      expect(reread.verdict, 2);
      expect(reread.note, '下次还来');
      expect(reread.dishes, hasLength(1));
      expect(reread.dishes.single.name, '红烧牛肉面');
      expect(reread.dishes.single.verdict, 3);
      expect(reread.dishes.single.note, '汤头很香');
    } finally {
      if (first != null) await first.close();
      if (second != null) await second.close();
      await tempDir.delete(recursive: true);
    }
  });

  test('N2 同席人：新增去重保序，读回/附近/更新/级联删除都一致', () async {
    final id = await repo.addShop(
      const Shop(
        name: '同席面馆',
        lat: 31.2304,
        lng: 121.4737,
        companions: <String>[' 老王 ', '小李', '', '  ', '老王', '小李', '阿敏'],
        dishes: <Dish>[Dish(name: '拌面')],
      ),
    );

    final added = (await repo.getShop(id))!;
    expect(added.companions, <String>['老王', '小李', '阿敏']);
    expect(
      (await repo.getShops()).single.companions,
      <String>['老王', '小李', '阿敏'],
    );
    final nearby = await repo.getNearbyShops(
      origin: const LatLng(31.2304, 121.4737),
      radiusMeters: 100,
    );
    expect(nearby.single.shop.companions, <String>['老王', '小李', '阿敏']);

    await repo.updateShop(
      Shop(
        id: id,
        name: '同席面馆',
        lat: 31.2304,
        lng: 121.4737,
        companions: const <String>[' 小李 ', '新朋友', '小李'],
        dishes: added.dishes,
      ),
    );
    final updated = (await repo.getShop(id))!;
    expect(updated.companions, <String>['小李', '新朋友']);
    expect(await db.query('shop_companions'), hasLength(2));

    await repo.deleteShop(id);
    expect(await db.query('shop_companions'), isEmpty);
  });

  test('N2 不填同席人：默认为空列表，旧行为不变', () async {
    final id = await repo.addShop(const Shop(name: '不带人的店'));
    final shop = (await repo.getShop(id))!;
    expect(shop.companions, isEmpty);
    expect(await db.query('shop_companions'), isEmpty);
  });

  test('N2 v2 旧库原位升到 v3：旧店旧菜保留，同席人可写可读', () async {
    final tempDir = await Directory.systemTemp.createTemp('food_map_v2_v3_');
    final dbPath = p.join(tempDir.path, 'food_map.db');
    Database? old;
    Database? upgraded;
    try {
      old = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE shops (
                id         INTEGER PRIMARY KEY AUTOINCREMENT,
                name       TEXT    NOT NULL,
                lat        REAL,
                lng        REAL,
                address    TEXT,
                category   TEXT,
                verdict    INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3),
                note       TEXT,
                table_photo_path TEXT,
                created_at INTEGER NOT NULL,
                updated_at INTEGER NOT NULL
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)',
            );
            await db.execute('''
              CREATE TABLE dishes (
                id         INTEGER PRIMARY KEY AUTOINCREMENT,
                shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
                name       TEXT    NOT NULL,
                verdict    INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3),
                note       TEXT,
                photo_path TEXT,
                created_at INTEGER NOT NULL
              )
            ''');
            await db.execute(
              'CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)',
            );
          },
        ),
      );
      final oldId = await old.insert('shops', <String, Object?>{
        'name': '旧版店',
        'lat': 31.2304,
        'lng': 121.4737,
        'address': '旧版路 1 号',
        'category': '面馆',
        'verdict': 2,
        'note': '旧版备注',
        'table_photo_path': 'photos/old_table.jpg',
        'created_at': 100,
        'updated_at': 100,
      });
      await old.insert('dishes', <String, Object?>{
        'shop_id': oldId,
        'name': '旧版菜',
        'verdict': 3,
        'note': '旧版菜备注',
        'photo_path': 'photos/old_dish.jpg',
        'created_at': 100,
      });
      await old.close();
      old = null;

      upgraded = await AppDatabase.open(
        path: dbPath,
        factory: databaseFactoryFfi,
      );
      expect(await upgraded.getVersion(), 3);
      final companionTables = await upgraded.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'shop_companions'",
      );
      expect(companionTables, hasLength(1));
      final companionIndexes = await upgraded.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name = 'idx_shop_companions_shop_id'",
      );
      expect(companionIndexes, hasLength(1));

      final migrated = (await ShopRepository(upgraded).getShop(oldId))!;
      expect(migrated.name, '旧版店');
      expect(migrated.address, '旧版路 1 号');
      expect(migrated.verdict, 2);
      expect(migrated.note, '旧版备注');
      expect(migrated.tablePhotoPath, 'photos/old_table.jpg');
      expect(migrated.dishes.single.name, '旧版菜');
      expect(migrated.dishes.single.photoPath, 'photos/old_dish.jpg');
      expect(migrated.companions, isEmpty);

      await ShopRepository(upgraded).updateShop(
        Shop(
          id: oldId,
          name: migrated.name,
          lat: migrated.lat,
          lng: migrated.lng,
          address: migrated.address,
          category: migrated.category,
          verdict: migrated.verdict,
          note: migrated.note,
          tablePhotoPath: migrated.tablePhotoPath,
          companions: const <String>['旧友', '旧邻'],
          dishes: migrated.dishes,
        ),
      );
      await upgraded.close();
      upgraded = null;

      upgraded = await AppDatabase.open(
        path: dbPath,
        factory: databaseFactoryFfi,
      );
      final reread = (await ShopRepository(upgraded).getShop(oldId))!;
      expect(reread.companions, <String>['旧友', '旧邻']);
      expect(reread.tablePhotoPath, 'photos/old_table.jpg');
      expect(reread.dishes.single.name, '旧版菜');

      await upgraded.delete('shops', where: 'id = ?', whereArgs: <Object?>[oldId]);
      expect(await upgraded.query('shop_companions'), isEmpty);
    } finally {
      if (old != null) await old.close();
      if (upgraded != null) await upgraded.close();
      await tempDir.delete(recursive: true);
    }
  });
}
