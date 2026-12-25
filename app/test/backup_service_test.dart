import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:food_map/data/backup_file_gateway.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/local_shop_store.dart';
import 'package:food_map/data/models.dart';

import 'support/backup_fixtures.dart';

// ---------------------------------------------------------------------------
// 本文件自用的测试工具
// ---------------------------------------------------------------------------

class _TargetData {
  const _TargetData({
    required this.logical,
    required this.raw,
    required this.documents,
    required this.dbFiles,
    required this.bakDigest,
  });

  final String logical;
  final String raw;
  final Map<String, String> documents;
  final List<String> dbFiles;
  final String? bakDigest;
}

Future<_TargetData> _snapData(BackupEnv env) async {
  final raw = await rawLiveFingerprint(env);
  final logical = await liveFingerprint(env);
  final documents = documentsManifest(env);
  final dbFiles = treeManifest(env.dbDir).keys.toList();
  final bak = await bakDigest(env);
  return _TargetData(
    logical: logical,
    raw: raw,
    documents: documents,
    dbFiles: dbFiles,
    bakDigest: bak,
  );
}

Future<void> _expectDataUnchanged(
  BackupEnv env,
  _TargetData before, {
  String? reason,
}) async {
  final after = await _snapData(env);
  expect(after.logical, before.logical, reason: reason ?? '现有记录内容应不变');
  expect(after.raw, before.raw, reason: reason ?? '原库原始行与时间戳应不变');
  expect(after.documents, before.documents, reason: reason ?? '照片目录清单与哈希应不变');
  expect(after.dbFiles, before.dbFiles, reason: reason ?? '库目录文件清单应不变');
  expect(after.bakDigest, before.bakDigest, reason: reason ?? '.bak 不应新增或被改写');
}

Future<BackupException> _expectBackupException(
  Future<void> Function() action,
) async {
  try {
    await action();
  } on BackupException catch (error) {
    return error;
  }
  fail('应当抛出 BackupException，但操作成功了');
}

Future<void> _expectBackupError(
  Future<void> Function() action,
  String message,
) async {
  final error = await _expectBackupException(action);
  expect(error.message, message);
}

int _extractCounter = 0;

Future<String> _writeExtractedDb(BackupEnv env, Uint8List bytes) async {
  final file = File(
    p.join(env.scratch.path, 'extracted_${_extractCounter++}.db'),
  );
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

class _DbFileInfo {
  const _DbFileInfo({
    required this.integrity,
    required this.foreignKeyErrors,
    required this.userVersion,
  });

  final String integrity;
  final List<Map<String, Object?>> foreignKeyErrors;
  final int userVersion;
}

Future<_DbFileInfo> _inspectDbFile(String path) async {
  final db = await databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
  );
  try {
    final integrity = await db.rawQuery('PRAGMA integrity_check');
    final fk = await db.rawQuery('PRAGMA foreign_key_check');
    final version = await db.rawQuery('PRAGMA user_version');
    return _DbFileInfo(
      integrity: integrity.first.values.first as String,
      foreignKeyErrors: fk,
      userVersion: version.first.values.first as int,
    );
  } finally {
    await db.close();
  }
}

/// 两店三菜、两张照片的「旧数据」，用作被替换方的现役现场。
Future<void> _seedOld(BackupEnv env) async {
  await writePhoto(env, 'old_dish.jpg', photoBytes('O', length: 80));
  await writePhoto(env, 'old_table.jpg', photoBytes('T', length: 64));
  await env.store.addShop(
    const Shop(
      name: '旧店·甲',
      lat: 30.123456,
      lng: 120.654321,
      address: '旧地址 1 号',
      category: '旧分类',
      verdict: 3,
      note: '旧备注原样',
      tablePhotoPath: 'photos/old_table.jpg',
      dishes: <Dish>[
        Dish(
          name: '旧菜一',
          verdict: 2,
          note: '旧菜备注',
          photoPath: 'photos/old_dish.jpg',
        ),
        Dish(name: '旧菜二', verdict: 1),
      ],
    ),
  );
  await env.store.addShop(
    const Shop(
      name: '旧店·乙',
      verdict: 0,
      note: '无坐标无照片',
      dishes: <Dish>[Dish(name: '旧菜三', verdict: 3, note: '无照片')],
    ),
  );
}

/// 在现役库旁放一份既有的 `.bak`，用来观察失败路径不动旧备份、成功路径轮转备份。
Future<void> _writeOldBak(BackupEnv env) async {
  await env.store.checkpoint();
  await copyRegularFile(File(env.liveDbPath), env.backupPath);
}

Future<BackupEnv> _targetEnv({bool withBak = false}) async {
  final env = await BackupEnv.create();
  await _seedOld(env);
  if (withBak) await _writeOldBak(env);
  return env;
}

Future<String> _seedSourceEnv(BackupEnv env) async {
  await writePhoto(env, 'table_1.jpg', photoBytes('T1', length: 128));
  await writePhoto(env, 'dish_1.jpg', photoBytes('D1', length: 180));
  await writePhoto(env, 'dish_2.jpg', photoBytes('D2', length: 96));
  await env.store.addShop(
    const Shop(
      name: '包内店·甲',
      lat: 31.2304,
      lng: 121.4737,
      address: '包内地址 1 号',
      category: '面馆',
      verdict: 3,
      note: '包内备注',
      tablePhotoPath: 'photos/table_1.jpg',
      dishes: <Dish>[
        Dish(
          name: '包内菜一',
          verdict: 2,
          note: '菜备注一',
          photoPath: 'photos/dish_1.jpg',
        ),
        Dish(name: '包内菜二', verdict: 1),
      ],
    ),
  );
  await env.store.addShop(
    const Shop(
      name: '包内店·乙',
      verdict: 0,
      dishes: <Dish>[
        Dish(name: '包内菜三', verdict: 3, photoPath: 'photos/dish_2.jpg'),
      ],
    ),
  );
  return env.service.createExportArchive();
}

/// 一个结构完整的 v2 库，可带一条店记录。
Future<Uint8List> _validV2Db(
  BackupEnv env, {
  String label = 'valid',
  String shopName = '包内店',
  int shopId = 1,
  int updatedAt = 1700000000000,
  String? tablePhotoPath,
  String? address = '包内地址',
  List<Map<String, Object?>> dishes = const <Map<String, Object?>>[],
}) {
  return buildDbBytes(env, (db) async {
    await applyV2Schema(db);
    await insertShopRows(
      db,
      id: shopId,
      name: shopName,
      lat: 31.2,
      lng: 121.4,
      address: address,
      category: '包内分类',
      verdict: 2,
      note: '包内备注',
      tablePhotoPath: tablePhotoPath,
      createdAt: 1700000000000,
      updatedAt: updatedAt,
      dishes: dishes,
    );
  }, label: label);
}

/// 手工搭一个 v2 形状的库，用来逐项破坏结构做拒收夹具。
Future<Uint8List> _customSchemaDb(
  BackupEnv env, {
  String label = 'custom',
  String shopsNameType = 'TEXT',
  String dishFk = 'REFERENCES shops(id) ON DELETE CASCADE',
  bool includeNoteColumn = true,
  bool includeDishesShopIndex = true,
  bool addExtraTable = false,
  bool orphanDish = false,
  int userVersion = 2,
}) {
  return buildDbBytes(env, (db) async {
    await db.execute('''
      CREATE TABLE shops (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        name       $shopsNameType NOT NULL,
        lat        REAL,
        lng        REAL,
        address    TEXT,
        category   TEXT,
        verdict    INTEGER,
        ${includeNoteColumn ? 'note       TEXT,' : ''}
        table_photo_path TEXT,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)');
    await db.execute('''
      CREATE TABLE dishes (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        shop_id    INTEGER NOT NULL $dishFk,
        name       TEXT NOT NULL,
        verdict    INTEGER,
        note       TEXT,
        photo_path TEXT,
        created_at INTEGER NOT NULL
      )
    ''');
    if (includeDishesShopIndex) {
      await db.execute('CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)');
    }
    if (addExtraTable) {
      await db.execute('CREATE TABLE extra(id INTEGER)');
    }
    if (orphanDish) {
      await db.execute('PRAGMA foreign_keys = OFF');
      await db.execute(
        "INSERT INTO dishes (shop_id, name, created_at) VALUES (999, '孤儿菜', 1)",
      );
    }
    await db.execute('PRAGMA user_version = $userVersion');
  }, label: label);
}

/// 完整性校验必须报错的库：索引内容还是 (lat,lng)，库内 schema 却说这个索引
/// 建在 category 上，`PRAGMA integrity_check` 会报索引条目对不上。
Future<Uint8List> _integrityBrokenDb(BackupEnv env) {
  return buildDbBytes(env, (db) async {
    await applyV2Schema(db);
    await insertShopRows(
      db,
      id: 1,
      name: '完整性坏库',
      lat: 30.0,
      lng: 120.0,
      category: '面馆',
      createdAt: 1,
      updatedAt: 2,
      dishes: const <Map<String, Object?>>[
        <String, Object?>{'name': '菜', 'verdict': 2},
      ],
    );
    await db.execute('PRAGMA writable_schema = ON');
    await db.execute(
      "UPDATE sqlite_master SET sql = 'CREATE INDEX idx_shops_lat_lng ON shops(category)' WHERE name = 'idx_shops_lat_lng'",
    );
    await db.execute('PRAGMA writable_schema = OFF');
  }, label: 'broken_integrity');
}

Future<void> _expectRejected(
  BackupEnv env,
  String zipPath,
  String message, {
  _TargetData? before,
}) async {
  final snap = before ?? await _snapData(env);
  final error = await _expectBackupException(
    () => env.service.stageImport(zipPath),
  );
  expect(error.message, message, reason: '坏包应给出精确文案（$zipPath）');
  await _expectDataUnchanged(env, snap, reason: '坏包被拒后现有数据必须原样');
  expect(
    treeManifest(env.tempRoot),
    isEmpty,
    reason: '坏包被拒后临时目录应清理干净',
  );
  // 仓库仍能正常读旧记录（_expectDataUnchanged 已读，再显式确认一次条数）。
  expect((await env.store.getShops()).length, 2);
}

Future<void> _expectNoStagingLeftovers(BackupEnv env) async {
  final dbNames = treeManifest(env.dbDir).keys.toList();
  expect(
    dbNames.where(
      (name) =>
          name.contains('import_new') ||
          name.contains('bak.prev') ||
          name.contains('bak.tmp') ||
          name.contains('.old_'),
    ),
    isEmpty,
    reason: '库目录不应残留 staging / old / 轮转中间文件：$dbNames',
  );
  final docNames = treeManifest(env.documents).keys.toList();
  expect(
    docNames.where(
      (name) => name.contains('import_new') || name.contains('import_old'),
    ),
    isEmpty,
    reason: '文档目录不应残留旧/新照片 staging 目录：$docNames',
  );
}

// ---------------------------------------------------------------------------
// 测试
// ---------------------------------------------------------------------------

void main() {
  group('D1 导出', () {
    test('D1-E01 导出包是合法 zip：含库与全部被引用照片，逐字节一致', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);

      await writePhoto(env, 'table_1.jpg', photoBytes('T', length: 128));
      final dishA = await writePhoto(env, 'dish_1.jpg', photoBytes('A', length: 200));
      final dishB = await writePhoto(env, 'dish_2.jpg', photoBytes('B', length: 77));
      // 非安全名、空文件不应进入备份包（未引用）。
      await writePhoto(env, 'bad:name.jpg', photoBytes('C', length: 33));
      await writePhoto(env, 'empty_orphan.jpg', const <int>[]);

      await env.store.addShop(
        Shop(
          name: '有照片店',
          lat: 31.2304,
          lng: 121.4737,
          verdict: 3,
          tablePhotoPath: 'photos/table_1.jpg',
          dishes: <Dish>[
            Dish(name: '菜一', verdict: 3, note: '备注一', photoPath: dishA),
            Dish(name: '菜二', verdict: 2, photoPath: dishB),
          ],
        ),
      );
      await env.store.addShop(
        const Shop(
          name: '无照片店',
          dishes: <Dish>[Dish(name: '菜三', verdict: 1)],
        ),
      );

      final zipPath = await env.service.createExportArchive();
      expect(p.basename(zipPath), 'crave_backup.zip');
      expect(
        p.basename(p.dirname(zipPath)).startsWith('crave_backup_export_'),
        isTrue,
        reason: '导出临时包应在 tempRoot 的 crave_backup_export_* 目录里',
      );
      expect(p.isWithin(env.tempRoot.path, zipPath), isTrue);

      final archive = readArchiveFile(zipPath);
      final names = archiveEntryNames(archive);
      expect(names.first, 'food_map.db');
      expect(names.length, 4);
      expect(names.toSet(), <String>{
        'food_map.db',
        'photos/table_1.jpg',
        dishA,
        dishB,
      });

      final entries = archiveEntryBytes(archive);
      for (final relative in <String>[dishA, dishB, 'photos/table_1.jpg']) {
        final filename = p.basename(relative);
        final live = File(p.join(env.livePhotosPath, filename));
        expect(
          entries['photos/$filename'],
          live.readAsBytesSync(),
          reason: '$filename 应与原照片逐字节一致',
        );
      }
      expect(entries.containsKey('photos/empty_orphan.jpg'), isFalse);
      expect(entries.containsKey('photos/bad:name.jpg'), isFalse);

      final extractedPath = await _writeExtractedDb(
        env,
        entries['food_map.db']!,
      );
      final info = await _inspectDbFile(extractedPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, 3);
      expect(
        await rawFileFingerprint(extractedPath),
        await rawLiveFingerprint(env),
        reason: '包内库的全字段内容应与现役库一致',
      );

      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(env.tempRoot), isEmpty);
    });

    test('D1-E02 导出前 checkpoint：连接仍开着也能读到最新提交，无 WAL 残片', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      await env.store.addShop(const Shop(name: '先写入的店', verdict: 3));
      // 不关连接，立刻追加一笔并导出。
      await env.store.addShop(
        const Shop(
          name: '刚写入的店·最新',
          verdict: 2,
          dishes: <Dish>[Dish(name: '刚写入的菜', verdict: 2)],
        ),
      );

      final zipPath = await env.service.createExportArchive();
      final archive = readArchiveFile(zipPath);
      final names = archiveEntryNames(archive);
      expect(
        names.where(
          (name) =>
              name.endsWith('-wal') ||
              name.endsWith('-shm') ||
              name.endsWith('-journal'),
        ),
        isEmpty,
        reason: '导出包不应依赖 WAL/SHM/journal 残片',
      );
      expect(names.where((name) => name.startsWith('photos/')), isEmpty);

      final extractedPath = await _writeExtractedDb(
        env,
        archiveEntryBytes(archive)['food_map.db']!,
      );
      final raw = await readRawTables(extractedPath);
      expect(raw['user_version'], 3);
      final shopNames = (raw['shops'] as List)
          .map((row) => (row as Map)['name'])
          .toList();
      expect(shopNames, contains('刚写入的店·最新'));
      expect(shopNames.length, 2);
      expect((raw['dishes'] as List).length, 1);
      final info = await _inspectDbFile(extractedPath);
      expect(info.integrity, 'ok');
      expect(await rawFileFingerprint(extractedPath), await rawLiveFingerprint(env));

      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(env.tempRoot), isEmpty);
    });

    test('D1-E03 全字段保真：id/坐标/分类/馋度/备注/两类照片/时间戳/挂靠全在', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      await writePhoto(env, 'table_full.jpg', photoBytes('T', length: 111));
      await writePhoto(env, 'dish_full.jpg', photoBytes('D', length: 222));

      final db = await databaseFactoryFfi.openDatabase(
        env.liveDbPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await insertShopRows(
          db,
          id: 7,
          name: '全字段店·"引号"与中文',
          lat: 31.230412,
          lng: 121.473701,
          address: '某路 1 号 2 楼',
          category: '面馆',
          verdict: 3,
          note: '汤头浓\n下次还来',
          tablePhotoPath: 'photos/table_full.jpg',
          createdAt: 1700000000100,
          updatedAt: 1700000000900,
          dishes: <Map<String, Object?>>[
            <String, Object?>{
              'name': '招牌面',
              'verdict': 3,
              'note': '加辣',
              'photo_path': 'photos/dish_full.jpg',
              'created_at': 1700000000101,
            },
            <String, Object?>{
              'name': '小菜',
              'verdict': null,
              'note': null,
              'photo_path': null,
              'created_at': 1700000000102,
            },
          ],
        );
        await insertShopRows(
          db,
          id: 3,
          name: '没坐标的店',
          lat: null,
          lng: null,
          address: null,
          category: null,
          verdict: null,
          note: null,
          tablePhotoPath: null,
          createdAt: 1700000000000,
          updatedAt: 1700000000001,
          dishes: <Map<String, Object?>>[
            <String, Object?>{
              'name': '凉菜',
              'verdict': 1,
              'note': '清爽',
              'photo_path': null,
              'created_at': 1700000000002,
            },
          ],
        );
      } finally {
        await db.close();
      }

      final liveRaw = await rawLiveFingerprint(env);
      final zipPath = await env.service.createExportArchive();
      final archive = readArchiveFile(zipPath);
      final extractedPath = await _writeExtractedDb(
        env,
        archiveEntryBytes(archive)['food_map.db']!,
      );

      expect(
        await rawFileFingerprint(extractedPath),
        liveRaw,
        reason: '导出库应与现役库逐字段逐时间戳一致',
      );
      final raw = await readRawTables(extractedPath);
      expect(raw['user_version'], 3);
      final shops = (raw['shops'] as List).cast<Map<String, Object?>>();
      expect(shops.map((row) => row['id']), <Object?>[7, 3]);
      final full = shops.first;
      expect(full['name'], '全字段店·"引号"与中文');
      expect(full['lat'], 31.230412);
      expect(full['lng'], 121.473701);
      expect(full['address'], '某路 1 号 2 楼');
      expect(full['category'], '面馆');
      expect(full['verdict'], 3);
      expect(full['note'], '汤头浓\n下次还来');
      expect(full['table_photo_path'], 'photos/table_full.jpg');
      expect(full['created_at'], 1700000000100);
      expect(full['updated_at'], 1700000000900);

      final dishes = (raw['dishes'] as List).cast<Map<String, Object?>>();
      expect(dishes.length, 3);
      final dish1 = dishes.firstWhere((row) => row['name'] == '招牌面');
      expect(dish1['shop_id'], 7);
      expect(dish1['verdict'], 3);
      expect(dish1['note'], '加辣');
      expect(dish1['photo_path'], 'photos/dish_full.jpg');
      expect(dish1['created_at'], 1700000000101);
      final dish2 = dishes.firstWhere((row) => row['name'] == '小菜');
      expect(dish2['shop_id'], 7);
      expect(dish2['verdict'], isNull);
      expect(dish2['note'], isNull);
      expect(dish2['photo_path'], isNull);
      final dish3 = dishes.firstWhere((row) => row['name'] == '凉菜');
      expect(dish3['shop_id'], 3);

      final info = await _inspectDbFile(extractedPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);

      await BackupService.discardExportZip(zipPath);
    });

    test('D1-E04 空库与有店无照片：都能导出合法包，预览计数为 0/真实值', () async {
      final empty = await BackupEnv.create();
      addTearDown(empty.dispose);
      final emptyZip = await empty.service.createExportArchive();
      final emptyArchive = readArchiveFile(emptyZip);
      expect(archiveEntryNames(emptyArchive), <String>['food_map.db']);
      final emptyPreview = await empty.service.stageImport(emptyZip);
      expect(emptyPreview.shopCount, 0);
      expect(emptyPreview.dishCount, 0);
      expect(emptyPreview.photoCount, 0);
      expect(emptyPreview.toString(), 'BackupPreview(shops: 0, dishes: 0, photos: 0)');
      await empty.service.discardImport(emptyPreview);
      await BackupService.discardExportZip(emptyZip);
      expect(treeManifest(empty.tempRoot), isEmpty);

      final noPhoto = await BackupEnv.create();
      addTearDown(noPhoto.dispose);
      await noPhoto.store.addShop(
        const Shop(
          name: '无照片店',
          verdict: 1,
          dishes: <Dish>[Dish(name: '无照片菜', verdict: 2)],
        ),
      );
      final noPhotoZip = await noPhoto.service.createExportArchive();
      final noPhotoArchive = readArchiveFile(noPhotoZip);
      expect(archiveEntryNames(noPhotoArchive), <String>['food_map.db']);
      final noPhotoPreview = await noPhoto.service.stageImport(noPhotoZip);
      expect(noPhotoPreview.shopCount, 1);
      expect(noPhotoPreview.dishCount, 1);
      expect(noPhotoPreview.photoCount, 0);
      await noPhoto.service.discardImport(noPhotoPreview);
      await BackupService.discardExportZip(noPhotoZip);
      expect(treeManifest(noPhoto.tempRoot), isEmpty);
    });

    test('D1-E05 导出不动原数据：原库内容、照片清单与哈希不变，不生成 .bak', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      await _seedOld(env);

      final beforeLogical = await liveFingerprint(env);
      final beforeRaw = await rawLiveFingerprint(env);
      final beforeDocs = documentsManifest(env);
      expect(await bakDigest(env), isNull);

      final zipPath = await env.service.createExportArchive();
      expect(File(zipPath).existsSync(), isTrue);

      expect(await liveFingerprint(env), beforeLogical);
      expect(await rawLiveFingerprint(env), beforeRaw);
      expect(documentsManifest(env), beforeDocs);
      expect(await bakDigest(env), isNull);

      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(env.tempRoot), isEmpty);
    });

    test('D1-E06 导出失败不产半截成品、不留临时目录，原数据不动，之后还能导出', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      await _seedOld(env);
      await env.store.addShop(
        const Shop(
          name: '待补照片店',
          dishes: <Dish>[
            Dish(name: '缺照片菜', photoPath: 'photos/dish_missing.jpg'),
          ],
        ),
      );
      final snap = await _snapData(env);

      // 1) checkpoint 注入失败。
      env.store.onCheckpoint = () {
        env.store.onCheckpoint = null;
        throw StateError('injected checkpoint failure');
      };
      await _expectBackupError(
        () => env.service.createExportArchive(),
        msgExportFailed,
      );
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectDataUnchanged(env, snap);

      // 2) 引用照片缺失。
      await _expectBackupError(
        () => env.service.createExportArchive(),
        msgExportMissingPhoto,
      );
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectDataUnchanged(env, snap);

      // 3) 引用照片是空文件。
      await writePhoto(env, 'dish_missing.jpg', const <int>[]);
      final snapWithEmpty = await _snapData(env);
      await _expectBackupError(
        () => env.service.createExportArchive(),
        msgExportEmptyPhoto,
      );
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectDataUnchanged(env, snapWithEmpty);

      // 4) 补上非空照片后能导出，说明失败没有把服务卡死。
      final bytes = photoBytes('F', length: 64);
      await writePhoto(env, 'dish_missing.jpg', bytes);
      final zipPath = await env.service.createExportArchive();
      final archive = readArchiveFile(zipPath);
      expect(archiveEntryBytes(archive)['photos/dish_missing.jpg'], bytes);
      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(env.tempRoot), isEmpty);

      // 5) 记录里引用越界相对路径：拒绝，不按该路径读任何文件。
      await env.store.addShop(
        const Shop(
          name: '越界引用店',
          dishes: <Dish>[
            Dish(name: '越界菜', photoPath: 'photos/../escape.jpg'),
          ],
        ),
      );
      final snapEscape = await _snapData(env);
      await _expectBackupError(
        () => env.service.createExportArchive(),
        msgExportMissingPhoto,
      );
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectDataUnchanged(env, snapEscape);
      expect(File(p.join(env.sandbox.path, 'escape.jpg')).existsSync(), isFalse);
    });

    test('D1-E07 导出/导入零网络请求，备份服务源码无上传或 HTTP 客户端', () async {
      var requests = 0;
      await HttpOverrides.runZoned(
        () async {
          final env = await BackupEnv.create();
          addTearDown(env.dispose);
          final zipPath = await _seedSourceEnv(env);
          final preview = await env.service.stageImport(zipPath);
          expect(preview.shopCount, 2);
          expect(preview.dishCount, 3);
          expect(preview.photoCount, 3);
          await env.service.discardImport(preview);
          await BackupService.discardExportZip(zipPath);
        },
        createHttpClient: (SecurityContext? context) {
          requests++;
          throw StateError('测试禁止任何网络请求');
        },
      );
      expect(requests, 0, reason: '导出/导入全过程不得发起 HTTP 请求');

      final source = File('lib/data/backup_service.dart').readAsStringSync();
      for (final token in const <String>[
        'HttpClient',
        'Socket',
        'WebSocket',
        'Uri.http',
        'Uri.https',
        'package:http',
      ]) {
        expect(
          source.contains(token),
          isFalse,
          reason: 'backup_service.dart 不应出现 $token',
        );
      }
      final gateway = File('lib/data/backup_file_gateway.dart').readAsStringSync();
      for (final token in const <String>['HttpClient', 'Socket', 'http://', 'https://']) {
        expect(
          gateway.contains(token),
          isFalse,
          reason: 'backup_file_gateway.dart 不应出现 $token',
        );
      }
    });

    test('D1-E08 日志与错误文案都不带店名、坐标、照片名、备注或 Key', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      await writePhoto(env, 'secret_photo_name.jpg', photoBytes('S', length: 40));
      await env.store.addShop(
        const Shop(
          name: '秘密店名XYZ',
          lat: 31.234567,
          lng: 121.765432,
          note: '秘密备注ABC',
          tablePhotoPath: 'photos/secret_photo_name.jpg',
          dishes: <Dish>[
            Dish(
              name: '秘密菜品QWE',
              note: '秘密菜备注',
              photoPath: 'photos/missing_secret_name.jpg',
            ),
          ],
        ),
      );

      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message ?? '');
      };
      String? errorMessage;
      try {
        await runZoned(
          () async {
            try {
              await env.service.createExportArchive();
            } on BackupException catch (error) {
              errorMessage = error.message;
            }
            await Future<void>.delayed(const Duration(milliseconds: 20));
          },
          zoneSpecification: ZoneSpecification(
            print: (self, parent, zone, line) {
              logs.add(line);
            },
          ),
        );
      } finally {
        debugPrint = originalDebugPrint;
      }

      expect(errorMessage, msgExportMissingPhoto);
      final combined = <String>[errorMessage!, ...logs].join('\n');
      for (final secret in const <String>[
        '秘密店名XYZ',
        '31.234567',
        '121.765432',
        'secret_photo_name',
        'missing_secret_name',
        '秘密备注ABC',
        '秘密菜品QWE',
        '秘密菜备注',
        syntheticKeyA,
      ]) {
        expect(
          combined.contains(secret),
          isFalse,
          reason: '失败路径的日志/文案不应包含 $secret',
        );
      }
      expect(errorMessage, isNot(contains('\n')));
      expect(treeManifest(env.tempRoot), isEmpty);
    });

    test('D1-E09 discardExportZip 只清自己前缀产生的临时目录', () async {
      final env = await BackupEnv.create();
      addTearDown(env.dispose);
      final keepDir = Directory(p.join(env.scratch.path, 'keep_me'))
        ..createSync(recursive: true);
      final keepZip = File(p.join(keepDir.path, 'a.zip'))
        ..writeAsBytesSync(const <int>[1, 2, 3], flush: true);

      await BackupService.discardExportZip(keepZip.path);
      expect(keepZip.existsSync(), isTrue, reason: '非导出前缀目录一律不动');

      final zipPath = await env.service.createExportArchive();
      final exportDir = p.dirname(zipPath);
      expect(File(zipPath).existsSync(), isTrue);
      await BackupService.discardExportZip(zipPath);
      expect(Directory(exportDir).existsSync(), isFalse);

      // 字符串上先经过导出前缀目录、规范化后指向别处的路径，不能误删别处。
      await BackupService.discardExportZip(
        p.join(exportDir, '..', 'keep_me', 'a.zip'),
      );
      expect(keepZip.existsSync(), isTrue);
    });
  });

  group('D1 导入：坏输入一律不碰现有数据', () {
    test('D1-I01 非 zip / 0 字节 / 截断 / CRC 损坏：拒绝且原数据与 .bak 不动', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final validBytes = buildZipBytes(<String, List<int>>{
        'food_map.db': await _validV2Db(env, label: 'for_truncate'),
      });
      final notZip = writeRawFile(
        env,
        'not_a_zip.zip',
        utf8.encode('这不是 zip 文件，只是一段文字'),
      );
      final zero = writeRawFile(env, 'zero.zip', const <int>[]);
      final truncated = writeRawFile(
        env,
        'truncated.zip',
        validBytes.sublist(0, validBytes.length ~/ 2),
      );
      final dbBytes = await _validV2Db(env, label: 'bad_crc');
      final badCrc = writeStoredZipFile(env, 'bad_crc.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', dbBytes, crc32: 0x12345678),
      ]);

      for (final path in <String>[notZip, zero, truncated, badCrc]) {
        await _expectRejected(env, path, msgBadPackage, before: snap);
      }
    });

    test('D1-I02 缺数据库条目 / 非 SQLite 垃圾库 / 0 字节库：拒绝且不碰旧数据', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final noDb = writeZipFile(env, 'no_db.zip', <String, List<int>>{
        'photos/dish_only.jpg': photoBytes('P', length: 50),
      });
      final garbageDb = writeZipFile(env, 'garbage_db.zip', <String, List<int>>{
        'food_map.db': utf8.encode('this is definitely not a sqlite database'),
      });
      final zeroDb = writeStoredZipFile(env, 'zero_db.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', const <int>[]),
      ]);

      await _expectRejected(env, noDb, msgNoDb, before: snap);
      await _expectRejected(env, garbageDb, msgDbUnreadable, before: snap);
      await _expectRejected(env, zeroDb, msgEmptyDb, before: snap);
    });

    test('D1-I03 完整性校验不通过（索引与数据对不上）：拒绝且提示校验没过', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final broken = await _integrityBrokenDb(env);
      final brokenPath = await _writeExtractedDb(env, broken);
      final info = await _inspectDbFile(brokenPath);
      expect(info.integrity, isNot('ok'), reason: '夹具本身应被 integrity_check 判坏');

      final zip = writeZipFile(env, 'broken_integrity.zip', <String, List<int>>{
        'food_map.db': broken,
      });
      await _expectRejected(env, zip, msgIntegrity, before: snap);
    });

    test('D1-I04 未来版本库（user_version=4）：拒绝，不降级硬灌', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final future = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('PRAGMA user_version = 4');
      }, label: 'future_v4');
      final ext = await _writeExtractedDb(env, future);
      expect((await _inspectDbFile(ext)).integrity, 'ok');

      final zip = writeZipFile(env, 'future_v4.zip', <String, List<int>>{
        'food_map.db': future,
      });
      await _expectRejected(env, zip, msgFutureVersion, before: snap);
    });

    test('D1-I05 v1 旧库经隔离候选 onUpgrade 升到 v3 后导入成功，旧行保留', () async {
      final env = await _targetEnv();
      addTearDown(env.dispose);
      final oldRaw = await rawLiveFingerprint(env);

      final v1Bytes = await buildDbBytes(env, (db) async {
        await createV1Schema(db);
        await db.insert('shops', <String, Object?>{
          'id': 55,
          'name': '旧版店',
          'lat': 31.1,
          'lng': 121.2,
          'address': '旧地址',
          'category': '小吃',
          'verdict': 2,
          'note': '旧备注',
          'created_at': 1000,
          'updated_at': 2000,
        });
        await db.insert('dishes', <String, Object?>{
          'id': 77,
          'shop_id': 55,
          'name': '旧版菜',
          'verdict': 3,
          'note': '旧菜备注',
          'photo_path': 'photos/v1_dish.jpg',
          'created_at': 1000,
        });
      }, label: 'v1');
      final v1Path = await _writeExtractedDb(env, v1Bytes);
      expect(await rawFileFingerprint(v1Path), contains('"user_version":1'));

      final photo = photoBytes('V', length: 90);
      final zip = writeZipFile(env, 'v1_pkg.zip', <String, List<int>>{
        'food_map.db': v1Bytes,
        'photos/v1_dish.jpg': photo,
      });
      final preview = await env.service.stageImport(zip);
      expect(preview.shopCount, 1);
      expect(preview.dishCount, 1);
      expect(preview.photoCount, 1);
      expect(await rawLiveFingerprint(env), oldRaw, reason: '仅暂存，现役库不能变');

      await env.service.commitImport(preview);
      expect(treeManifest(env.tempRoot), isEmpty);

      final raw = await readRawTables(env.liveDbPath);
      expect(raw['user_version'], 3);
      final shops = (raw['shops'] as List).cast<Map<String, Object?>>();
      expect(shops.length, 1);
      expect(shops.single['id'], 55);
      expect(shops.single['name'], '旧版店');
      expect(shops.single.containsKey('table_photo_path'), isTrue);
      expect(shops.single['table_photo_path'], isNull);
      final dishes = (raw['dishes'] as List).cast<Map<String, Object?>>();
      expect(dishes.length, 1);
      expect(dishes.single['id'], 77);
      expect(dishes.single['shop_id'], 55);
      expect(dishes.single['name'], '旧版菜');
      expect(dishes.single['photo_path'], 'photos/v1_dish.jpg');

      final shopsRepo = await env.store.getShops();
      expect(shopsRepo.length, 1);
      expect(shopsRepo.single.tablePhotoPath, isNull);
      expect(shopsRepo.single.dishes.single.photoPath, 'photos/v1_dish.jpg');
      expect(
        File(p.join(env.livePhotosPath, 'v1_dish.jpg')).readAsBytesSync(),
        photo,
      );
      expect(await rawFileFingerprint(env.backupPath), oldRaw);
      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, 3);
    });

    test('D1-I06 结构不对：缺表/缺列/类型错/缺索引/多对象/外键约束不对/版本 0', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final cases = <String, Uint8List>{};
      cases['missing_dishes_table'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('DROP TABLE dishes');
      }, label: 'missing_dishes');
      cases['missing_note_column'] = await _customSchemaDb(
        env,
        label: 'missing_note',
        includeNoteColumn: false,
      );
      cases['wrong_name_type'] = await _customSchemaDb(
        env,
        label: 'wrong_type',
        shopsNameType: 'INTEGER',
      );
      cases['missing_dishes_index'] = await _customSchemaDb(
        env,
        label: 'missing_index',
        includeDishesShopIndex: false,
      );
      cases['extra_table'] = await _customSchemaDb(
        env,
        label: 'extra_table',
        addExtraTable: true,
      );
      cases['wrong_dish_fk'] = await _customSchemaDb(
        env,
        label: 'wrong_fk',
        dishFk: 'REFERENCES shops(id)',
      );
      cases['user_version_zero'] = await _customSchemaDb(
        env,
        label: 'version_zero',
        userVersion: 0,
      );

      var index = 0;
      for (final entry in cases.entries) {
        final zip = writeZipFile(env, 'schema_${index++}.zip', <String, List<int>>{
          'food_map.db': entry.value,
        });
        await _expectRejected(env, zip, msgSchema, before: snap);
      }
    });

    test('D1-I07 外键孤儿菜（dishes.shop_id 挂不到店）：foreign_key_check 拒绝', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final orphanDb = await _customSchemaDb(env, label: 'orphan', orphanDish: true);
      final ext = await _writeExtractedDb(env, orphanDb);
      final info = await _inspectDbFile(ext);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isNotEmpty, reason: '夹具应真有一条外键孤儿');

      final zip = writeZipFile(env, 'orphan.zip', <String, List<int>>{
        'food_map.db': orphanDb,
      });
      await _expectRejected(env, zip, msgForeignKey, before: snap);
    });

    test('N2 结构不对（同席人）：缺表/缺索引/缺列/类型错/外键不对/孤儿/空名均拒收', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final cases = <String, Uint8List>{};
      cases['missing_companions_table'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('DROP TABLE shop_companions');
      }, label: 'missing_companions_table');
      cases['missing_companions_index'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('DROP INDEX idx_shop_companions_shop_id');
      }, label: 'missing_companions_index');
      cases['missing_companions_column'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('DROP TABLE shop_companions');
        await db.execute('''
          CREATE TABLE shop_companions (
            id      INTEGER PRIMARY KEY AUTOINCREMENT,
            shop_id INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
            name    TEXT NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)',
        );
      }, label: 'missing_companions_column');
      cases['wrong_companions_name_type'] = await buildDbBytes(env, (
        db,
      ) async {
        await applyV2Schema(db);
        await db.execute('DROP TABLE shop_companions');
        await db.execute('''
          CREATE TABLE shop_companions (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
            name       INTEGER NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)',
        );
      }, label: 'wrong_companions_name_type');
      cases['wrong_companions_fk'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('DROP TABLE shop_companions');
        await db.execute('''
          CREATE TABLE shop_companions (
            id         INTEGER PRIMARY KEY AUTOINCREMENT,
            shop_id    INTEGER NOT NULL REFERENCES shops(id),
            name       TEXT NOT NULL,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)',
        );
      }, label: 'wrong_companions_fk');
      cases['blank_companion_name'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await insertShopRows(
          db,
          id: 1,
          name: '有空名同席人的店',
          createdAt: 1,
          updatedAt: 1,
          companions: const <String>['   '],
        );
      }, label: 'blank_companion_name');
      cases['orphan_companion'] = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await db.execute('PRAGMA foreign_keys = OFF');
        await db.execute(
          "INSERT INTO shop_companions (shop_id, name, created_at) "
          "VALUES (999, '孤儿同席', 1)",
        );
      }, label: 'orphan_companion');

      var index = 0;
      for (final entry in cases.entries) {
        final zip = writeZipFile(env, 'companions_schema_${index++}.zip', <String, List<int>>{
          'food_map.db': entry.value,
        });
        await _expectRejected(
          env,
          zip,
          entry.key == 'orphan_companion' ? msgForeignKey : msgSchema,
          before: snap,
        );
      }
    });

    test('D1-I08 Zip Slip 与白名单外条目：整包拒绝，沙箱外零文件落地', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      final dbBytes = await _validV2Db(env, label: 'slip');

      final badEntries = <String, RawZipEntry>{
        'dotdot': RawZipEntry('../evil.txt', utf8.encode('escape')),
        'absolute': RawZipEntry('/absolute.txt', utf8.encode('escape')),
        'backslash': RawZipEntry(r'photos\evil.jpg', utf8.encode('escape')),
        'photos_dotdot': RawZipEntry('photos/../evil.jpg', utf8.encode('escape')),
        'nested_under_photos': RawZipEntry('photos/nested/evil.jpg', utf8.encode('escape')),
        'other_dir': const RawZipEntry('other/', <int>[], mode: modeDirectory),
        'unknown_file': RawZipEntry('manifest.json', utf8.encode('{}')),
        'colon_name': RawZipEntry('photos/a:b.jpg', utf8.encode('escape')),
        'control_char': RawZipEntry('photos/a\u0001b.jpg', utf8.encode('escape')),
      };

      var index = 0;
      for (final entry in badEntries.entries) {
        final zip = writeStoredZipFile(env, 'slip_${index++}.zip', <RawZipEntry>[
          RawZipEntry('food_map.db', dbBytes),
          entry.value,
        ]);
        await _expectRejected(env, zip, msgBadPackage, before: snap);
      }

      // 可疑名字在沙箱里（夹具 scratch 之外）一个都不能出现。
      final leaked = Directory(env.sandbox.path)
          .listSync(recursive: true, followLinks: false)
          .where((entity) {
            if (p.isWithin(env.scratch.path, entity.path)) return false;
            return p.basename(entity.path).contains('evil') ||
                p.basename(entity.path) == 'absolute.txt' ||
                p.basename(entity.path) == 'manifest.json';
          })
          .toList();
      expect(leaked, isEmpty, reason: 'Zip Slip 条目不得在临时根之外落地：$leaked');
    });

    test('D1-I08b 重名条目与符号链接：整包拒绝且不碰旧数据', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      final dbBytes = await _validV2Db(env, label: 'dup');
      final photo = photoBytes('P', length: 32);

      final dupDb = writeStoredZipFile(env, 'dup_db.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', dbBytes),
        RawZipEntry('food_map.db', dbBytes),
      ]);
      await _expectRejected(env, dupDb, msgBadPackage, before: snap);

      final dupPhoto = writeStoredZipFile(env, 'dup_photo.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', dbBytes),
        RawZipEntry('photos/a.jpg', photo),
        RawZipEntry('photos/a.jpg', photo),
      ]);
      await _expectRejected(env, dupPhoto, msgBadPackage, before: snap);

      final symlink = writeStoredZipFile(env, 'symlink.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', dbBytes),
        RawZipEntry(
          'photos/link.jpg',
          utf8.encode('/etc/passwd'),
          mode: modeSymlink,
        ),
      ]);
      await _expectRejected(env, symlink, msgBadPackage, before: snap);
      expect(
        File(p.join(env.livePhotosPath, 'link.jpg')).existsSync(),
        isFalse,
      );
    });

    test('D1-I09 库内照片引用越界/非字符串：拒绝，不按该路径读写外部文件', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      // 外面放一张「诱饵」照片，若按路径逃逸会被看到。
      await writeDocumentFile(env, 'outside.jpg', photoBytes('X', length: 20));
      final snap = await _snapData(env);

      final badRefs = <String>[
        '../outside.jpg',
        'photos/../outside.jpg',
        '/photos/outside.jpg',
        'photos/sub/outside.jpg',
        'photos/..',
        r'photos/a\b.jpg',
        'photos/a:b.jpg',
        'file:///outside.jpg',
        ' photos/ok.jpg',
        'photos/ok.jpg ',
      ];
      var index = 0;
      for (final ref in badRefs) {
        final dbBytes = await _validV2Db(
          env,
          label: 'ref_${index++}',
          tablePhotoPath: ref,
        );
        final zip = writeZipFile(env, 'bad_ref_$index.zip', <String, List<int>>{
          'food_map.db': dbBytes,
        });
        await _expectRejected(env, zip, msgMissingPhoto, before: snap);
      }

      final nonString = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await insertShopRows(
          db,
          id: 1,
          name: '非字符串引用',
          createdAt: 1,
          updatedAt: 2,
        );
        await db.execute(
          "UPDATE shops SET table_photo_path = 12345 WHERE id = 1",
        );
      }, label: 'ref_int');
      final nonStringZip = writeStoredZipFile(env, 'ref_int.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', nonString),
      ]);
      await _expectRejected(env, nonStringZip, msgMissingPhoto, before: snap);
      expect(File(p.join(env.sandbox.path, 'outside.jpg')).existsSync(), isFalse);
      expect(
        File(p.join(env.documents.path, 'outside.jpg')).readAsBytesSync(),
        photoBytes('X', length: 20),
      );
    });

    test('D1-I10 库引用的照片缺失 / 照片条目 0 字节：整包拒绝', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final missingDb = await _validV2Db(
        env,
        label: 'missing_photo',
        dishes: const <Map<String, Object?>>[
          <String, Object?>{
            'name': '带照片菜',
            'verdict': 2,
            'photo_path': 'photos/missing.jpg',
          },
        ],
      );
      final onlyDb = writeZipFile(env, 'missing_photo.zip', <String, List<int>>{
        'food_map.db': missingDb,
      });
      await _expectRejected(env, onlyDb, msgMissingPhoto, before: snap);

      // 引用缺图，但包里有另一张孤儿照片：仍然拒绝。
      final otherOrphan = writeZipFile(env, 'missing_with_orphan.zip', <String, List<int>>{
        'food_map.db': missingDb,
        'photos/other.jpg': photoBytes('O', length: 30),
      });
      await _expectRejected(env, otherOrphan, msgMissingPhoto, before: snap);

      final emptyReferencedDb = await _validV2Db(
        env,
        label: 'empty_ref',
        dishes: const <Map<String, Object?>>[
          <String, Object?>{
            'name': '空照片菜',
            'verdict': 2,
            'photo_path': 'photos/empty.jpg',
          },
        ],
      );
      final emptyReferenced = writeStoredZipFile(env, 'empty_ref.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', emptyReferencedDb),
        RawZipEntry('photos/empty.jpg', const <int>[]),
      ]);
      await _expectRejected(env, emptyReferenced, msgEmptyPhoto, before: snap);

      final emptyOrphan = writeStoredZipFile(env, 'empty_orphan.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', emptyReferencedDb),
        RawZipEntry('photos/orphan_empty.jpg', const <int>[]),
      ]);
      await _expectRejected(env, emptyOrphan, msgEmptyPhoto, before: snap);
    });

    test('D1-I11 photos/ 孤儿照片与目录条目：随包带入并计入预览，库引用不被污染', () async {
      final env = await _targetEnv();
      addTearDown(env.dispose);
      final dbBytes = await _validV2Db(
        env,
        label: 'orphan_ok',
        dishes: const <Map<String, Object?>>[
          <String, Object?>{
            'name': '被引用菜',
            'verdict': 3,
            'photo_path': 'photos/ref.jpg',
          },
        ],
      );
      final refBytes = photoBytes('R', length: 88);
      final orphanBytes = photoBytes('Z', length: 55);
      final zip = writeStoredZipFile(env, 'orphan_ok.zip', <RawZipEntry>[
        RawZipEntry('food_map.db', dbBytes),
        RawZipEntry('photos/', const <int>[], mode: modeDirectory),
        RawZipEntry('photos/ref.jpg', refBytes),
        RawZipEntry('photos/orphan.jpg', orphanBytes),
      ]);

      final preview = await env.service.stageImport(zip);
      expect(preview.shopCount, 1);
      expect(preview.dishCount, 1);
      expect(preview.photoCount, 2, reason: '交付口径：照片数=包内 photos/ 文件数（含孤儿）');
      expect(preview.toString(), 'BackupPreview(shops: 1, dishes: 1, photos: 2)');

      await env.service.commitImport(preview);
      final photosDir = Directory(env.livePhotosPath);
      expect(
        photosDir.listSync().map((e) => p.basename(e.path)).toSet(),
        <String>{'ref.jpg', 'orphan.jpg'},
      );
      expect(File(p.join(photosDir.path, 'ref.jpg')).readAsBytesSync(), refBytes);
      expect(
        File(p.join(photosDir.path, 'orphan.jpg')).readAsBytesSync(),
        orphanBytes,
      );
      final shops = await env.store.getShops();
      expect(shops.single.dishes.single.photoPath, 'photos/ref.jpg');
      expect(shops.single.tablePhotoPath, isNull);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);
    });
  });

  group('D1 预览、确认与替换', () {
    test('D1-P01/P02/P03/I12 预览准确、只读；丢弃后临时目录清干净', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final preview = await env.service.stageImport(zipPath);
      expect(preview.shopCount, 2);
      expect(preview.dishCount, 3);
      expect(preview.photoCount, 3);
      expect(preview.toString(), 'BackupPreview(shops: 2, dishes: 3, photos: 3)');

      await _expectDataUnchanged(env, snap, reason: '仅暂存/预览不得改任何现有数据或 .bak');
      final tempAfterStage = treeManifest(env.tempRoot);
      expect(
        tempAfterStage.keys.where((k) => k.startsWith('crave_backup_import_')),
        isNotEmpty,
        reason: '暂存内容应在独立临时目录里',
      );

      // 用对不上的预览对象丢弃：忽略，不误清当前暂存。
      await env.service.discardImport(
        const BackupPreview(shopCount: 0, dishCount: 0, photoCount: 0),
      );
      expect(
        treeManifest(env.tempRoot).keys.where(
          (k) => k.startsWith('crave_backup_import_'),
        ),
        isNotEmpty,
      );

      await env.service.discardImport(preview);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectDataUnchanged(env, snap, reason: '取消/丢弃后数据仍不变');

      await BackupService.discardExportZip(zipPath);
    });

    test('D1-P04/P05 必须显式确认：非同一预览被拒；空包确认后替换；重复确认不二次替换', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final oldRaw = await rawLiveFingerprint(env);
      final oldBak = await bakDigest(env);
      final snap = await _snapData(env);

      final emptyDb = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
      }, label: 'empty_valid');
      final zip = writeZipFile(env, 'empty_valid.zip', <String, List<int>>{
        'food_map.db': emptyDb,
      });

      // 没有暂存时直接确认：拒绝，不改数据。
      await _expectBackupError(
        () => env.service.commitImport(
          const BackupPreview(shopCount: 0, dishCount: 0, photoCount: 0),
        ),
        msgStalePreviewActual,
      );
      await _expectDataUnchanged(env, snap);

      final preview = await env.service.stageImport(zip);
      expect(preview.shopCount, 0);
      expect(preview.dishCount, 0);
      expect(preview.photoCount, 0);

      // 数量一样但对象不同：不算确认了同一份预览。
      await _expectBackupError(
        () => env.service.commitImport(
          const BackupPreview(shopCount: 0, dishCount: 0, photoCount: 0),
        ),
        msgStalePreviewActual,
      );
      await _expectDataUnchanged(env, snap);
      expect(
        treeManifest(env.tempRoot).keys.where(
          (k) => k.startsWith('crave_backup_import_'),
        ),
        isNotEmpty,
        reason: '拿错预览提交通知不能丢掉正确的暂存',
      );

      await env.service.commitImport(preview);
      expect(treeManifest(env.tempRoot), isEmpty);
      expect((await env.store.getShops()), isEmpty);
      final raw = await readRawTables(env.liveDbPath);
      expect(raw['user_version'], 3);
      expect(raw['shops'], isEmpty);
      expect(raw['dishes'], isEmpty);
      expect(await rawFileFingerprint(env.backupPath), oldRaw);
      expect(Directory(env.livePhotosPath).existsSync(), isTrue);
      expect(Directory(env.livePhotosPath).listSync(), isEmpty);

      final newRaw = await rawLiveFingerprint(env);
      final newBak = await bakDigest(env);
      expect(newBak, isNotNull);
      expect(
        await rawFileFingerprint(env.backupPath),
        oldRaw,
        reason: '替换后新 .bak 应是被替换前的旧库；旧 .bak 本来就与旧库同字节，'
            '因此摘要允许与 $oldBak 相同',
      );

      // 再点一次确认（同一 preview）：已被清掉，拒绝且二次不改动新库/新 .bak。
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgStalePreviewActual,
      );
      expect(await rawLiveFingerprint(env), newRaw);
      expect(await bakDigest(env), newBak);
      expect((await env.store.getShops()), isEmpty);
    });

    test('D1-P05b 替换前预复制失败：现有记录与 .bak 不动，可重试、可丢弃', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      // 缺候选库文件。
      var preview = await env.service.stageImport(zipPath);
      final importRoot1 = Directory(env.tempRoot.path)
          .listSync()
          .whereType<Directory>()
          .single;
      File(p.join(importRoot1.path, 'food_map.db')).deleteSync();
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgPreCopyFailed,
      );
      await _expectDataUnchanged(env, snap);
      await _expectNoStagingLeftovers(env);
      expect(treeManifest(env.tempRoot), isNotEmpty, reason: '待丢弃的暂存仍在');

      // 同一预览再确认仍失败，随后丢弃清干净。
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgPreCopyFailed,
      );
      await _expectDataUnchanged(env, snap);
      await env.service.discardImport(preview);
      expect(treeManifest(env.tempRoot), isEmpty);

      // 缺候选照片目录。
      preview = await env.service.stageImport(zipPath);
      final importRoot2 = Directory(env.tempRoot.path)
          .listSync()
          .whereType<Directory>()
          .single;
      Directory(p.join(importRoot2.path, 'photos')).deleteSync(recursive: true);
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgPreCopyFailed,
      );
      await _expectDataUnchanged(env, snap);
      await _expectNoStagingLeftovers(env);
      await env.service.discardPendingImport();
      expect(treeManifest(env.tempRoot), isEmpty);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-P05c 操作进行中：并发导出/暂存/确认都被拒绝，不打断当前操作', () async {
      final env = await _targetEnv();
      addTearDown(env.dispose);
      final started = Completer<void>();
      final gate = Completer<void>();
      env.store.onCheckpoint = () {
        if (!started.isCompleted) started.complete();
        return gate.future;
      };

      final exporting = env.service.createExportArchive();
      await started.future;
      final snap = await _snapData(env);

      await _expectBackupError(
        () => env.service.createExportArchive(),
        msgBusy,
      );
      await _expectBackupError(
        () => env.service.stageImport('/nonexistent/should_not_be_read.zip'),
        msgBusy,
      );
      await _expectBackupError(
        () => env.service.commitImport(
          const BackupPreview(shopCount: 0, dishCount: 0, photoCount: 0),
        ),
        msgBusy,
      );
      await env.service.discardPendingImport();

      gate.complete();
      final zipPath = await exporting;
      env.store.onCheckpoint = null;
      expect(File(zipPath).existsSync(), isTrue);
      await _expectDataUnchanged(env, snap);
      expect(File(zipPath).lengthSync(), greaterThan(0));
      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(env.tempRoot), isEmpty);
    });
  });

  group('D1 替换成功、回滚与边界', () {
    test('D1-R01/R02/R03/R07 换机往返全对上；旧库留 .bak；旧照片清理；重开可读', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final sourceDb = await databaseFactoryFfi.openDatabase(
        source.liveDbPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final photoT1 = await writePhoto(source, 'table_1.jpg', photoBytes('T1', length: 128));
        final photoD1 = await writePhoto(source, 'dish_1.jpg', photoBytes('D1', length: 180));
        final photoD2 = await writePhoto(source, 'dish_2.jpg', photoBytes('D2', length: 96));
        final photoT2 = await writePhoto(source, 'table_2.jpg', photoBytes('T2', length: 150));
        expect(photoT1, 'photos/table_1.jpg');
        expect(photoD1, 'photos/dish_1.jpg');
        expect(photoD2, 'photos/dish_2.jpg');
        expect(photoT2, 'photos/table_2.jpg');

        await insertShopRows(
          sourceDb,
          id: 7,
          name: '老字号·面馆 "A"',
          lat: 31.2304,
          lng: 121.4737,
          address: '黄浦区某路 1 号',
          category: '面馆',
          verdict: 3,
          note: '汤头浓\n下次还来',
          tablePhotoPath: photoT1,
          createdAt: 1700000000100,
          updatedAt: 1700000000900,
          dishes: <Map<String, Object?>>[
            <String, Object?>{
              'name': '招牌面',
              'verdict': 3,
              'note': '加辣',
              'photo_path': photoD1,
              'created_at': 1700000000101,
            },
            <String, Object?>{
              'name': '小菜',
              'verdict': null,
              'note': null,
              'photo_path': null,
              'created_at': 1700000000102,
            },
          ],
        );
        await insertShopRows(
          sourceDb,
          id: 3,
          name: '无坐标小店',
          createdAt: 1700000000000,
          updatedAt: 1700000000001,
          dishes: <Map<String, Object?>>[
            <String, Object?>{
              'name': '凉菜',
              'verdict': 1,
              'note': '清爽',
              'photo_path': photoD2,
              'created_at': 1700000000002,
            },
          ],
        );
        await insertShopRows(
          sourceDb,
          id: 9,
          name: '只有同席照的店',
          lat: 30.0,
          lng: 120.0,
          address: '另一地址',
          verdict: 1,
          note: '整桌照',
          tablePhotoPath: photoT2,
          createdAt: 1700000000500,
          updatedAt: 1700000000500,
          dishes: <Map<String, Object?>>[
            <String, Object?>{
              'name': '空菜',
              'verdict': 2,
              'note': null,
              'photo_path': null,
              'created_at': 1700000000501,
            },
          ],
        );
      } finally {
        await sourceDb.close();
      }

      final sourceLogical = await liveFingerprint(source);
      final sourceRaw = await rawLiveFingerprint(source);
      final sourceDocs = documentsManifest(source);
      final sourceShopsJson = (await source.store.getShops()).map(shopToJson).toList();

      final zipPath = await source.service.createExportArchive();

      final target = await _targetEnv();
      addTearDown(target.dispose);
      final oldRaw = await rawLiveFingerprint(target);
      final oldDocs = documentsManifest(target);

      final preview = await target.service.stageImport(zipPath);
      expect(preview.shopCount, 3);
      expect(preview.dishCount, 4);
      expect(preview.photoCount, 4);

      await target.service.commitImport(preview);
      await BackupService.discardExportZip(zipPath);
      expect(treeManifest(target.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(target);

      expect(await liveFingerprint(target), sourceLogical);
      expect(await rawLiveFingerprint(target), sourceRaw);
      expect(documentsManifest(target), sourceDocs);
      expect(documentsManifest(target), isNot(oldDocs));

      // 旧照片文件已清理（交付口径：替换后旧照片目录整体清掉）。
      expect(File(p.join(target.livePhotosPath, 'old_dish.jpg')).existsSync(), isFalse);
      expect(File(p.join(target.livePhotosPath, 'old_table.jpg')).existsSync(), isFalse);
      // 新包照片逐字节一致。
      for (final name in <String>['table_1.jpg', 'dish_1.jpg', 'dish_2.jpg', 'table_2.jpg']) {
        final srcBytes = File(p.join(source.livePhotosPath, name)).readAsBytesSync();
        final dstBytes = File(p.join(target.livePhotosPath, name)).readAsBytesSync();
        expect(dstBytes, srcBytes, reason: '$name 字节一致');
      }

      // .bak 是替换前的旧库，完整且 integrity ok。
      expect(await rawFileFingerprint(target.backupPath), oldRaw);
      final bakInfo = await _inspectDbFile(target.backupPath);
      expect(bakInfo.integrity, 'ok');
      expect(bakInfo.foreignKeyErrors, isEmpty);
      expect(bakInfo.userVersion, 3);

      // 现役库状态。
      expect(target.store.isOpen, isTrue);
      final info = await _inspectDbFile(target.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, 3);

      // 关掉现役连接，用新开的 LocalShopStore 读回同一路径，数据与源一致。
      await target.rawStore.close();
      final reopened = await LocalShopStore.open(
        path: target.liveDbPath,
        factory: databaseFactoryFfi,
      );
      try {
        expect(reopened.isOpen, isTrue);
        final shops = await reopened.getShops();
        expect(shops.map(shopToJson).toList(), sourceShopsJson);
      } finally {
        await reopened.close();
      }
    });

    test('D1-R04/R05 注入重开失败：回滚点在新库落位并可读之后，旧库/旧照片/旧 .bak 全恢复', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);
      final packageRaw = await rawLiveFingerprint(source);
      final packagePhotos = treeManifest(Directory(source.livePhotosPath));

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final preview = await env.service.stageImport(zipPath);
      String? observedLiveRaw;
      String? observedBak;
      Map<String, String>? observedDocs;
      var reopenHookCalls = 0;
      env.store.onReopen = () async {
        if (reopenHookCalls == 0) {
          observedLiveRaw = await rawLiveFingerprint(env);
          observedBak = await bakDigest(env);
          observedDocs = treeManifest(Directory(env.livePhotosPath));
        }
        reopenHookCalls++;
      };
      env.store.reopenFailuresRemaining = 1;
      final beforeCloseCalls = env.store.closeCalls;
      final beforeReopenCalls = env.store.reopenCalls;

      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgRollbackOk,
      );

      // 证明失败注入发生在替换已落位、新库确实能读之后（R05）。
      expect(observedLiveRaw, packageRaw, reason: '重开前磁盘上的现役库已是包内新库');
      expect(observedBak, snap.bakDigest, reason: '重开前 .bak 已就位为替换前的旧库');
      expect(observedDocs, packagePhotos, reason: '重开前照片目录已换成新包照片');
      expect(reopenHookCalls, 2, reason: '第一次重开注入失败，回滚收尾再重开一次');

      // 回滚完成：现役库/照片/.bak/目录全部回到替换前（R04）。
      await _expectDataUnchanged(env, snap, reason: '回滚后旧库、旧照片、旧 .bak 应全恢复');
      expect(env.store.isOpen, isTrue);
      expect(env.store.closeCalls, greaterThan(beforeCloseCalls));
      expect(env.store.reopenCalls, greaterThan(beforeReopenCalls));
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);

      // 暂存已被清掉：同一预览不能再点。
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgStalePreviewActual,
      );
      await _expectDataUnchanged(env, snap);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-R04b 无旧 .bak 时回滚成功会撤掉本次新装的 .bak（口径差异，照实断言）', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(); // 故意不预置旧 .bak
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      expect(snap.bakDigest, isNull);

      final preview = await env.service.stageImport(zipPath);
      env.store.reopenFailuresRemaining = 1;
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgRollbackOk,
      );

      // 实现口径：newBakInstalled 在回滚里被删；替换前本来就没有 .bak，
      // 所以回滚成功后 `.bak` 不存在，而不是清单 R04 字面写的「.bak 仍在」。
      // 旧库本体已回到 live 路径，下列快照断言覆盖数据、照片、目录、.bak(空)。
      expect(await bakDigest(env), isNull);
      await _expectDataUnchanged(env, snap);
      expect(env.store.isOpen, isTrue);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-R04c 替换前 checkpoint 失败：按回滚成功收口，旧数据可读、无残留', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(); // 无旧 .bak
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      final preview = await env.service.stageImport(zipPath);

      env.store.onCheckpoint = () {
        env.store.onCheckpoint = null;
        throw StateError('injected checkpoint failure during commit');
      };
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgRollbackOk,
      );

      expect(await bakDigest(env), isNull);
      await _expectDataUnchanged(env, snap);
      expect(env.store.isOpen, isTrue);
      expect((await env.store.getShops()).length, 2);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);

      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgStalePreviewActual,
      );
      await _expectDataUnchanged(env, snap);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-R04d 连续回滚失败（两次重开都失败）：严重文案、连接不回、磁盘旧库仍可读', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(); // 无旧 .bak，观察严重文案与磁盘实际
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      final preview = await env.service.stageImport(zipPath);

      env.store.reopenFailuresRemaining = 2;
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgRollbackFailed,
      );

      expect(env.store.isOpen, isFalse, reason: '两次 reopen 都失败，连接保持关闭');
      // 数据目录已退回去：新库删除、旧库改名回 live、旧照片恢复。
      expect(treeManifest(env.documents), snap.documents);
      expect(await rawFileFingerprint(env.liveDbPath), snap.raw);
      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      // 用一个全新打开的 store 读旧数据。
      final fresh = await LocalShopStore.open(
        path: env.liveDbPath,
        factory: databaseFactoryFfi,
      );
      try {
        final shops = await fresh.getShops();
        expect(shops.length, 2);
        expect(shops.map((s) => s.name).toSet(), <String>{'旧店·甲', '旧店·乙'});
      } finally {
        await fresh.close();
      }
      // O-02 复验：无旧 .bak 时回滚撤掉了本次新 .bak，O-02 后的新文案不再声称「旧库备份还留着」，
      // 只提醒旧记录不一定在原位、先停手，两种磁盘情形下都成立。
      expect(msgRollbackFailed, isNot(contains('旧库备份还留着')));
      expect(msgRollbackFailed, isNot(contains('还留着')));
      expect(
        await bakDigest(env),
        isNull,
        reason: '无旧 .bak 时实现删除了新 .bak；新文案不宣称备份仍在，与磁盘实际一致',
      );
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-R04e 有旧 .bak 时连续回滚失败：同一提示不夸大，旧库与旧 .bak 实际可读', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      expect(snap.bakDigest, isNotNull);
      final preview = await env.service.stageImport(zipPath);

      env.store.reopenFailuresRemaining = 2;
      await _expectBackupError(
        () => env.service.commitImport(preview),
        msgRollbackFailed,
      );

      // 连接保持关闭（不假装已恢复可用），旧库/旧照片/既有 .bak 回到替换前，
      // 提示仍是「旧记录不一定回到了原位」的谨慎口径，不宣称任何恢复成果。
      expect(env.store.isOpen, isFalse);
      expect(treeManifest(env.documents), snap.documents);
      expect(await rawFileFingerprint(env.liveDbPath), snap.raw);
      expect(await bakDigest(env), snap.bakDigest);
      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);
      await BackupService.discardExportZip(zipPath);
    });

    test('D1-R06 连续导入：成功后数据取第二包，.bak 是第一包；失败的包不污染 .bak', () async {
      final source1 = await BackupEnv.create();
      addTearDown(source1.dispose);
      final zip1 = await _seedSourceEnv(source1);
      final raw1 = await rawLiveFingerprint(source1);

      final source2 = await BackupEnv.create();
      addTearDown(source2.dispose);
      await writePhoto(source2, 'table_second.jpg', photoBytes('S', length: 140));
      await source2.store.addShop(
        const Shop(
          name: '第二包唯一店',
          lat: 29.0,
          lng: 119.0,
          verdict: 1,
          tablePhotoPath: 'photos/table_second.jpg',
          dishes: <Dish>[Dish(name: '第二包菜', verdict: 0)],
        ),
      );
      final zip2 = await source2.service.createExportArchive();
      final raw2 = await rawLiveFingerprint(source2);
      final docs2 = documentsManifest(source2);

      final env = await _targetEnv();
      addTearDown(env.dispose);
      final oldRaw = await rawLiveFingerprint(env);

      final preview1 = await env.service.stageImport(zip1);
      await env.service.commitImport(preview1);
      expect(await rawLiveFingerprint(env), raw1);
      expect(await rawFileFingerprint(env.backupPath), oldRaw);
      final afterFirstRaw = await rawLiveFingerprint(env);

      // 中间来一个坏包（缺照片），不得改写已经就位的 .bak。
      final bakBeforeBad = await bakDigest(env);
      final badDb = await _validV2Db(
        env,
        label: 'bad_mid',
        dishes: const <Map<String, Object?>>[
          <String, Object?>{'name': '坏', 'photo_path': 'photos/nope.jpg'},
        ],
      );
      final badZip = writeZipFile(env, 'bad_mid.zip', <String, List<int>>{
        'food_map.db': badDb,
      });
      await _expectRejected(env, badZip, msgMissingPhoto);
      expect(await bakDigest(env), bakBeforeBad);
      expect(await rawLiveFingerprint(env), raw1);

      final preview2 = await env.service.stageImport(zip2);
      expect(preview2.shopCount, 1);
      expect(preview2.dishCount, 1);
      expect(preview2.photoCount, 1);
      await env.service.commitImport(preview2);

      expect(await rawLiveFingerprint(env), raw2);
      expect(await liveFingerprint(env), await liveFingerprint(source2));
      expect(documentsManifest(env), docs2);
      expect(
        await rawFileFingerprint(env.backupPath),
        afterFirstRaw,
        reason: '.bak 应为第二包替换前的现役库（即第一包）',
      );
      expect(await rawFileFingerprint(env.backupPath), isNot(oldRaw));
      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);

      await BackupService.discardExportZip(zip1);
      await BackupService.discardExportZip(zip2);
    });

    test('D1-R07 换库后连接指向新库：写入只进新库，.bak 不被触碰', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final closeBefore = env.store.closeCalls;
      final reopenBefore = env.store.reopenCalls;

      final preview = await env.service.stageImport(zipPath);
      await env.service.commitImport(preview);
      await BackupService.discardExportZip(zipPath);

      expect(env.store.closeCalls, greaterThan(closeBefore));
      expect(env.store.reopenCalls, greaterThan(reopenBefore));
      expect(env.store.isOpen, isTrue);

      final bakDigestBefore = await bakDigest(env);
      final bakRawBefore = await rawFileFingerprint(env.backupPath);
      await env.store.addShop(
        const Shop(
          name: '导入后新写',
          verdict: 3,
          dishes: <Dish>[Dish(name: '导入后新菜', verdict: 3)],
        ),
      );
      final shops = await env.store.getShops();
      expect(shops.any((shop) => shop.name == '导入后新写'), isTrue);
      expect(shops.length, 3);

      expect(await bakDigest(env), bakDigestBefore, reason: '新写入不得进 .bak');
      expect(await rawFileFingerprint(env.backupPath), bakRawBefore);
      final bakTables = await readRawTables(env.backupPath);
      final bakNames = (bakTables['shops'] as List)
          .map((row) => (row as Map)['name'])
          .toList();
      expect(bakNames, isNot(contains('导入后新写')));
      expect(bakNames.toSet(), <String>{'旧店·甲', '旧店·乙'});
    });

    test('D1-R08 导出导入不碰 Key、隐私同意、定位缓存偏好', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final fakeKey = syntheticKeyA;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'amap_android_key_v1': fakeKey,
        'amap_privacy_consent_v1': true,
        'last_location_lat_v1': 31.2304,
        'last_location_lng_v1': 121.4737,
      });
      final prefsBefore = await SharedPreferences.getInstance();
      final keysBefore = prefsBefore.getKeys().toList()..sort();

      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final zipPath = await _seedSourceEnv(source);

      final env = await _targetEnv();
      addTearDown(env.dispose);
      final preview = await env.service.stageImport(zipPath);
      await env.service.commitImport(preview);
      await BackupService.discardExportZip(zipPath);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('amap_android_key_v1'), fakeKey);
      expect(prefs.getBool('amap_privacy_consent_v1'), isTrue);
      expect(prefs.getDouble('last_location_lat_v1'), 31.2304);
      expect(prefs.getDouble('last_location_lng_v1'), 121.4737);
      final keysAfter = prefs.getKeys().toList()..sort();
      expect(keysAfter, keysBefore);
      final serviceSource =
          File('lib/data/backup_service.dart').readAsStringSync();
      expect(serviceSource.contains('SharedPreferences'), isFalse);
      expect(serviceSource.contains('amap'), isFalse);
    });

    test('D1-R09 大包：30 店 / 150 菜 / 30 照导出导入全对', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      for (var i = 0; i < 30; i++) {
        final tablePhoto = i < 10
            ? await writePhoto(
                source,
                'table_$i.jpg',
                photoBytes('T$i', length: 240 + i),
              )
            : null;
        final dishes = <Dish>[];
        for (var j = 0; j < 5; j++) {
          final idx = i * 5 + j;
          final dishPhoto = idx < 20
              ? await writePhoto(
                  source,
                  'dish_$idx.jpg',
                  photoBytes('D$idx', length: 180 + idx),
                )
              : null;
          dishes.add(
            Dish(
              name: '大包菜 $i-$j',
              verdict: (i + j) % 4,
              note: j.isEven ? '备注 $i/$j' : null,
              photoPath: dishPhoto,
            ),
          );
        }
        await source.store.addShop(
          Shop(
            name: '大包店 $i',
            lat: 30.0 + i * 0.01,
            lng: 120.0 + i * 0.01,
            address: '地址 $i',
            category: i.isEven ? '面馆' : '小吃',
            verdict: i % 4,
            note: i % 3 == 0 ? null : '店备注 $i',
            tablePhotoPath: tablePhoto,
            dishes: dishes,
          ),
        );
      }
      expect((await source.store.getShops()).length, 30);
      expect(
        Directory(source.livePhotosPath).listSync().whereType<File>().length,
        30,
      );
      final expectedLogical = await liveFingerprint(source);
      final expectedRaw = await rawLiveFingerprint(source);
      final expectedDocs = documentsManifest(source);

      final zipPath = await source.service.createExportArchive();
      final archive = readArchiveFile(zipPath);
      expect(
        archiveEntryNames(archive).where((name) => name.startsWith('photos/')).length,
        30,
      );

      final target = await _targetEnv();
      addTearDown(target.dispose);
      final oldRaw = await rawLiveFingerprint(target);
      final preview = await target.service.stageImport(zipPath);
      expect(preview.shopCount, 30);
      expect(preview.dishCount, 150);
      expect(preview.photoCount, 30);

      await target.service.commitImport(preview);
      await BackupService.discardExportZip(zipPath);
      expect(await liveFingerprint(target), expectedLogical);
      expect(await rawLiveFingerprint(target), expectedRaw);
      expect(documentsManifest(target), expectedDocs);
      expect(await rawFileFingerprint(target.backupPath), oldRaw);
      final info = await _inspectDbFile(target.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(treeManifest(target.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(target);
    });

    test('N2 同席人往返保真：导出带 shop_companions，导入后读回与源一致', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      await source.store.addShop(
        const Shop(
          name: '同席往返店',
          lat: 31.2304,
          lng: 121.4737,
          category: '面馆',
          verdict: 3,
          note: '带同席人',
          companions: <String>['老王', '小李', '阿敏'],
          dishes: <Dish>[Dish(name: '招牌面', verdict: 2)],
        ),
      );
      await source.store.addShop(
        const Shop(
          name: '没记同席人的店',
          dishes: <Dish>[Dish(name: '小菜')],
        ),
      );
      final expectedLogical = await liveFingerprint(source);
      final expectedRaw = await rawLiveFingerprint(source);
      final sourceRaw = await readRawTables(source.liveDbPath);
      final rawCompanions =
          (sourceRaw['shop_companions'] as List).cast<Map<String, Object?>>();
      expect(
        rawCompanions.map((row) => row['name']).toList(),
        <Object?>['老王', '小李', '阿敏'],
      );

      final zipPath = await source.service.createExportArchive();
      final target = await _targetEnv(withBak: true);
      addTearDown(target.dispose);
      final oldRaw = await rawLiveFingerprint(target);
      final preview = await target.service.stageImport(zipPath);
      expect(preview.shopCount, 2);
      expect(preview.dishCount, 2);
      expect(preview.photoCount, 0);

      await target.service.commitImport(preview);
      await BackupService.discardExportZip(zipPath);
      expect(await liveFingerprint(target), expectedLogical);
      expect(await rawLiveFingerprint(target), expectedRaw);
      expect(await rawFileFingerprint(target.backupPath), oldRaw);
      final info = await _inspectDbFile(target.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, 3);

      final shops = await target.store.getShops();
      final byName = <String, Shop>{
        for (final shop in shops) shop.name: shop,
      };
      expect(byName['同席往返店']!.companions, <String>['老王', '小李', '阿敏']);
      expect(byName['没记同席人的店']!.companions, isEmpty);
      expect(treeManifest(target.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(target);
    });

    test('N2 回归 AY-002/AY-003：Unicode 空白名、首尾空白名、同店重复名按畸形 v3 拒收', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final badCases = <String, List<String>>{
        'tab_blank': <String>['\t'],
        'nbsp_blank': <String>['\u00A0'],
        'ideographic_blank': <String>['\u3000'],
        'mixed_blank': <String>[' \t\u3000 '],
        'leading_trailing_space': <String>[' 老王 ', '小李 '],
        'duplicate_same_shop': <String>['老王', '老王', '小李'],
      };
      var index = 0;
      for (final entry in badCases.entries) {
        final bytes = await buildDbBytes(env, (db) async {
          await applyV2Schema(db);
          await insertShopRows(
            db,
            id: 1,
            name: '畸形同席人店',
            createdAt: 1,
            updatedAt: 1,
            companions: entry.value,
          );
        }, label: 'companion_${entry.key}');
        final zip = writeZipFile(
          env,
          'companion_names_${index++}.zip',
          <String, List<int>>{'food_map.db': bytes},
        );
        await _expectRejected(env, zip, msgSchema, before: snap);
      }
    });

    test('N2 回归 AY-003 边界：不同店同名同席人合法，预览放行后可弃置', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);
      final bytes = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await insertShopRows(
          db,
          id: 1,
          name: '甲店',
          createdAt: 1,
          updatedAt: 1,
          companions: const <String>['老王', '小李'],
        );
        await insertShopRows(
          db,
          id: 2,
          name: '乙店',
          createdAt: 2,
          updatedAt: 2,
          companions: const <String>['老王'],
        );
      }, label: 'companion_cross_shop_same_name');
      final zip = writeZipFile(
        env,
        'companion_cross_shop.zip',
        <String, List<int>>{'food_map.db': bytes},
      );

      final preview = await env.service.stageImport(zip);
      expect(preview.shopCount, 2);
      await env.service.discardImport(preview);
      await _expectDataUnchanged(env, snap, reason: '弃置预览后现役数据不变');
      expect(treeManifest(env.tempRoot), isEmpty);
    });
  });
}
