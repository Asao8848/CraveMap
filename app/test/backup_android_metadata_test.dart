import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:food_map/data/backup_file_gateway.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/db.dart';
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

int _extractCounter = 0;

Future<String> _writeExtractedDb(BackupEnv env, Uint8List bytes) async {
  final file = File(
    p.join(env.scratch.path, 'android_meta_extracted_${_extractCounter++}.db'),
  );
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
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

Future<void> _expectRejected(
  BackupEnv env,
  String zipPath,
  String message, {
  required _TargetData before,
}) async {
  final error = await _expectBackupException(
    () => env.service.stageImport(zipPath),
  );
  expect(error.message, message, reason: '坏包应给出精确文案（$zipPath）');
  await _expectDataUnchanged(env, before, reason: '坏包被拒后现有数据必须原样');
  expect(
    treeManifest(env.tempRoot),
    isEmpty,
    reason: '坏包被拒后临时目录应清理干净',
  );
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
// android_metadata 夹具与读取
// ---------------------------------------------------------------------------

const String _standardMetadataSql = 'CREATE TABLE android_metadata (locale TEXT)';

/// 按指定建表 SQL 建 `android_metadata`，并逐行写合成 locale。
Future<void> _createAndroidMetadata(
  Database db, {
  String sql = _standardMetadataSql,
  List<List<Object?>> rows = const <List<Object?>>[],
}) async {
  await db.execute(sql);
  for (final row in rows) {
    final placeholders = List<String>.filled(row.length, '?').join(', ');
    await db.rawInsert(
      'INSERT INTO android_metadata VALUES ($placeholders)',
      row,
    );
  }
}

/// 像 Android 上的 sqflite 一样给现役库补上标准 `android_metadata`，再重新打开现役连接。
Future<void> _addAndroidMetadataToEnv(
  BackupEnv env, {
  String sql = _standardMetadataSql,
  List<List<Object?>> rows = const <List<Object?>>[],
}) async {
  await env.rawStore.close();
  final db = await databaseFactoryFfi.openDatabase(
    env.liveDbPath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await _createAndroidMetadata(db, sql: sql, rows: rows);
  } finally {
    await db.close();
  }
  await env.rawStore.reopen();
}

class _MetadataSnapshot {
  const _MetadataSnapshot({
    required this.objectCount,
    required this.columns,
    required this.locales,
  });

  final int objectCount;
  final List<Map<String, Object?>> columns;
  final List<Object?> locales;
}

/// 用独立只读连接读 `android_metadata` 是否存在、列结构与 locale 行。
Future<_MetadataSnapshot> _readAndroidMetadata(String dbPath) async {
  final db = await databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
  );
  try {
    final objects = await db.rawQuery(
      "SELECT type, name, tbl_name FROM sqlite_master "
      "WHERE name = 'android_metadata'",
    );
    final columns = objects.isEmpty
        ? const <Map<String, Object?>>[]
        : await db.rawQuery('PRAGMA table_info(android_metadata)');
    final rows = objects.isEmpty
        ? const <Map<String, Object?>>[]
        : await db.rawQuery(
            'SELECT locale FROM android_metadata ORDER BY rowid',
          );
    return _MetadataSnapshot(
      objectCount: objects.length,
      columns: columns,
      locales: <Object?>[
        for (final row in rows) row['locale'],
      ],
    );
  } finally {
    await db.close();
  }
}

void _expectStandardMetadata(_MetadataSnapshot meta, List<Object?> locales) {
  expect(meta.objectCount, 1);
  expect(meta.columns.length, 1);
  expect(meta.columns.single['name'], 'locale');
  expect(meta.columns.single['type'], 'TEXT');
  expect(meta.locales, locales);
}

Future<Uint8List> _v2WithMetadataAndExtra(
  BackupEnv env,
  String label,
  String extraSql,
) {
  return buildDbBytes(env, (db) async {
    await applyV2Schema(db);
    await _createAndroidMetadata(
      db,
      rows: const <List<Object?>>[
        <Object?>['zh_CN'],
      ],
    );
    await db.execute(extraSql);
  }, label: label);
}

// ---------------------------------------------------------------------------
// 测试
// ---------------------------------------------------------------------------

void main() {
  group('AY-001 回归：android_metadata 精确放行', () {
    test('带 android_metadata 的 v2 非空包可导出、预览 2 店/3 菜/1 照、提交并重开读回', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);

      final photo = photoBytes('M', length: 143);
      final photoPath = await writePhoto(source, 'only_dish.jpg', photo);
      expect(photoPath, 'photos/only_dish.jpg');
      await source.store.addShop(
        const Shop(
          name: '包内店·甲',
          lat: 31.2304,
          lng: 121.4737,
          address: '包内地址 1 号',
          category: '面馆',
          verdict: 3,
          note: '包内备注',
          dishes: <Dish>[
            Dish(
              name: '包内菜一',
              verdict: 2,
              note: '菜备注一',
              photoPath: 'photos/only_dish.jpg',
            ),
            Dish(name: '包内菜二', verdict: 1),
          ],
        ),
      );
      await source.store.addShop(
        const Shop(
          name: '包内店·乙',
          verdict: 0,
          dishes: <Dish>[Dish(name: '包内菜三', verdict: 3)],
        ),
      );

      await _addAndroidMetadataToEnv(
        source,
        rows: const <List<Object?>>[
          <Object?>['zh_CN'],
        ],
      );
      expect(
        (await source.store.getShops()).length,
        2,
        reason: '加表后现役连接仍能读店',
      );
      expect(
        (await source.store.getShops()).fold<int>(
          0,
          (sum, shop) => sum + shop.dishes.length,
        ),
        3,
      );

      final sourceLogical = await liveFingerprint(source);
      final sourceRaw = await rawLiveFingerprint(source);
      final sourceDocs = documentsManifest(source);
      final sourceShops = (await source.store.getShops())
          .map(shopToJson)
          .toList();
      expect(sourceDocs.keys.where((name) => name.startsWith('photos/')).length, 1);

      final zipPath = await source.service.createExportArchive();
      addTearDown(() async {
        await BackupService.discardExportZip(zipPath);
      });
      final archive = readArchiveFile(zipPath);
      expect(
        archiveEntryNames(archive).toSet(),
        <String>{'food_map.db', photoPath},
      );
      final exportedDb = archiveEntryBytes(archive)['food_map.db']!;
      final exportedDbPath = await _writeExtractedDb(source, exportedDb);
      _expectStandardMetadata(
        await _readAndroidMetadata(exportedDbPath),
        const <Object?>['zh_CN'],
      );

      final target = await _targetEnv(withBak: true);
      addTearDown(target.dispose);
      final oldRaw = await rawLiveFingerprint(target);
      final before = await _snapData(target);

      final preview = await target.service.stageImport(zipPath);
      expect(preview.shopCount, 2);
      expect(preview.dishCount, 3);
      expect(preview.photoCount, 1);
      await _expectDataUnchanged(
        target,
        before,
        reason: '仅暂存预览时现役库、照片与 .bak 都不能变',
      );

      await target.service.commitImport(preview);
      expect(treeManifest(target.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(target);

      expect(await liveFingerprint(target), sourceLogical);
      expect(await rawLiveFingerprint(target), sourceRaw);
      expect(documentsManifest(target), sourceDocs);
      expect(await rawFileFingerprint(target.backupPath), oldRaw);
      for (final oldPhoto in <String>['old_dish.jpg', 'old_table.jpg']) {
        expect(
          File(p.join(target.livePhotosPath, oldPhoto)).existsSync(),
          isFalse,
          reason: '旧照片 $oldPhoto 应随替换清理',
        );
      }

      final liveInfo = await _inspectDbFile(target.liveDbPath);
      expect(liveInfo.integrity, 'ok');
      expect(liveInfo.foreignKeyErrors, isEmpty);
      expect(liveInfo.userVersion, AppDatabase.schemaVersion);
      _expectStandardMetadata(
        await _readAndroidMetadata(target.liveDbPath),
        const <Object?>['zh_CN'],
      );

      // 关掉换库后的现役连接，用全新 LocalShopStore 从磁盘重开读回。
      expect(target.store.isOpen, isTrue);
      await target.rawStore.close();
      final reopened = await LocalShopStore.open(
        path: target.liveDbPath,
        factory: databaseFactoryFfi,
      );
      try {
        expect(reopened.isOpen, isTrue);
        final shops = await reopened.getShops();
        expect(shops.length, 2);
        expect(shops.map(shopToJson).toList(), sourceShops);
        expect(
          shops.fold<int>(0, (sum, shop) => sum + shop.dishes.length),
          3,
        );
        expect(
          shops.expand((shop) => shop.dishes).where(
            (dish) => dish.photoPath == 'photos/only_dish.jpg',
          ).length,
          1,
        );
        expect(
          File(p.join(target.livePhotosPath, 'only_dish.jpg')).readAsBytesSync(),
          photo,
        );
      } finally {
        await reopened.close();
      }
    });

    test('带 android_metadata 的 v2 空库可导入（locale 一行或零行）', () async {
      final variants = <String, List<Map<String, Object?>>>{
        'one_locale': <Map<String, Object?>>[
          <String, Object?>{'locale': 'zh_CN'},
        ],
        'no_locale_row': <Map<String, Object?>>[],
      };
      for (final entry in variants.entries) {
        final env = await _targetEnv(withBak: true);
        addTearDown(env.dispose);
        final rows = <List<Object?>>[
          for (final row in entry.value) <Object?>[row['locale']],
        ];
        final bytes = await buildDbBytes(env, (db) async {
          await applyV2Schema(db);
          await _createAndroidMetadata(db, rows: rows);
        }, label: 'empty_${entry.key}');
        final fixturePath = await _writeExtractedDb(env, bytes);
        _expectStandardMetadata(
          await _readAndroidMetadata(fixturePath),
          <Object?>[for (final row in rows) row.single],
        );

        final snap = await _snapData(env);
        final zip = writeZipFile(
          env,
          'empty_${entry.key}.zip',
          <String, List<int>>{'food_map.db': bytes},
        );
        final preview = await env.service.stageImport(zip);
        expect(preview.shopCount, 0, reason: entry.key);
        expect(preview.dishCount, 0, reason: entry.key);
        expect(preview.photoCount, 0, reason: entry.key);
        await _expectDataUnchanged(
          env,
          snap,
          reason: '${entry.key}: 预览阶段不得动旧数据',
        );

        await env.service.commitImport(preview);
        expect(
          await env.store.getShops(),
          isEmpty,
          reason: '${entry.key}: 提交后现役库应为空库',
        );
        final emptyRaw = await rawLiveFingerprint(env);
        expect(
          emptyRaw,
          contains('"user_version":${AppDatabase.schemaVersion}'),
        );
        expect(emptyRaw, contains('"shops":[]'));
        expect(emptyRaw, contains('"dishes":[]'));
        expect(emptyRaw, isNot(snap.raw));
        expect(await rawFileFingerprint(env.backupPath), snap.raw);
        expect(
          documentsManifest(env),
          <String, String>{'photos': 'dir'},
          reason: '${entry.key}: 空包只留空的照片目录，不残留旧照片',
        );
        expect(treeManifest(env.tempRoot), isEmpty);
        await _expectNoStagingLeftovers(env);

        final info = await _inspectDbFile(env.liveDbPath);
        expect(info.integrity, 'ok', reason: entry.key);
        expect(info.foreignKeyErrors, isEmpty, reason: entry.key);
        expect(info.userVersion, AppDatabase.schemaVersion, reason: entry.key);
        _expectStandardMetadata(
          await _readAndroidMetadata(env.liveDbPath),
          <Object?>[for (final row in rows) row.single],
        );
      }
    });

    test('不含 android_metadata 的旧 v2 包仍可导出并导入', () async {
      final source = await BackupEnv.create();
      addTearDown(source.dispose);
      final photo = photoBytes('P', length: 111);
      final photoPath = await writePhoto(source, 'plain_dish.jpg', photo);
      await source.store.addShop(
        const Shop(
          name: '无表旧包店',
          lat: 31.2304,
          lng: 121.4737,
          address: '旧包地址',
          category: '面馆',
          verdict: 2,
          note: '旧包备注',
          dishes: <Dish>[
            Dish(
              name: '无表旧包菜一',
              verdict: 2,
              note: '带照片',
              photoPath: 'photos/plain_dish.jpg',
            ),
            Dish(name: '无表旧包菜二', verdict: 0),
          ],
        ),
      );
      final expectedLogical = await liveFingerprint(source);
      final expectedRaw = await rawLiveFingerprint(source);
      final expectedDocs = documentsManifest(source);

      final zipPath = await source.service.createExportArchive();
      addTearDown(() async {
        await BackupService.discardExportZip(zipPath);
      });
      final archive = readArchiveFile(zipPath);
      expect(
        archiveEntryNames(archive).toSet(),
        <String>{'food_map.db', photoPath},
      );
      final extractedPath = await _writeExtractedDb(
        source,
        archiveEntryBytes(archive)['food_map.db']!,
      );
      expect(
        (await _readAndroidMetadata(extractedPath)).objectCount,
        0,
        reason: '夹具应是桌面导出的无 android_metadata 旧库',
      );

      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final oldRaw = await rawLiveFingerprint(env);
      final before = await _snapData(env);

      final preview = await env.service.stageImport(zipPath);
      expect(preview.shopCount, 1);
      expect(preview.dishCount, 2);
      expect(preview.photoCount, 1);
      await _expectDataUnchanged(env, before);

      await env.service.commitImport(preview);
      expect(await liveFingerprint(env), expectedLogical);
      expect(await rawLiveFingerprint(env), expectedRaw);
      expect(documentsManifest(env), expectedDocs);
      expect(await rawFileFingerprint(env.backupPath), oldRaw);
      expect((await _readAndroidMetadata(env.liveDbPath)).objectCount, 0);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);
      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, AppDatabase.schemaVersion);
    });

    test('带 android_metadata 的 v1 旧库经 v2 升级后导入成功，旧行与照片保留', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final oldRaw = await rawLiveFingerprint(env);
      final before = await _snapData(env);

      final photo = photoBytes('V', length: 90);
      final v1Bytes = await buildDbBytes(env, (db) async {
        await createV1Schema(db);
        await _createAndroidMetadata(
          db,
          rows: const <List<Object?>>[
            <Object?>['zh_CN'],
          ],
        );
        await db.insert('shops', <String, Object?>{
          'id': 55,
          'name': '旧版带表店',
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
          'name': '旧版带表菜',
          'verdict': 3,
          'note': '旧菜备注',
          'photo_path': 'photos/v1_dish.jpg',
          'created_at': 1000,
        });
      }, label: 'v1_with_android_metadata');
      final v1Path = await _writeExtractedDb(env, v1Bytes);
      expect(await rawFileFingerprint(v1Path), contains('"user_version":1'));
      _expectStandardMetadata(
        await _readAndroidMetadata(v1Path),
        const <Object?>['zh_CN'],
      );

      final zip = writeZipFile(
        env,
        'v1_with_android_metadata.zip',
        <String, List<int>>{
          'food_map.db': v1Bytes,
          'photos/v1_dish.jpg': photo,
        },
      );
      final preview = await env.service.stageImport(zip);
      expect(preview.shopCount, 1);
      expect(preview.dishCount, 1);
      expect(preview.photoCount, 1);
      await _expectDataUnchanged(env, before, reason: '暂存升级不得改动现役旧库');

      await env.service.commitImport(preview);
      expect(treeManifest(env.tempRoot), isEmpty);
      await _expectNoStagingLeftovers(env);

      final raw = await readRawTables(env.liveDbPath);
      expect(raw['user_version'], AppDatabase.schemaVersion);
      final shops = (raw['shops'] as List).cast<Map<String, Object?>>();
      expect(shops.length, 1);
      expect(shops.single['id'], 55);
      expect(shops.single['name'], '旧版带表店');
      expect(shops.single.containsKey('table_photo_path'), isTrue);
      expect(shops.single['table_photo_path'], isNull);
      final dishes = (raw['dishes'] as List).cast<Map<String, Object?>>();
      expect(dishes.length, 1);
      expect(dishes.single['id'], 77);
      expect(dishes.single['shop_id'], 55);
      expect(dishes.single['name'], '旧版带表菜');
      expect(dishes.single['photo_path'], 'photos/v1_dish.jpg');
      expect(await rawFileFingerprint(env.backupPath), oldRaw);
      for (final oldPhoto in <String>['old_dish.jpg', 'old_table.jpg']) {
        expect(
          File(p.join(env.livePhotosPath, oldPhoto)).existsSync(),
          isFalse,
        );
      }
      expect(
        File(p.join(env.livePhotosPath, 'v1_dish.jpg')).readAsBytesSync(),
        photo,
      );

      final info = await _inspectDbFile(env.liveDbPath);
      expect(info.integrity, 'ok');
      expect(info.foreignKeyErrors, isEmpty);
      expect(info.userVersion, AppDatabase.schemaVersion);
      _expectStandardMetadata(
        await _readAndroidMetadata(env.liveDbPath),
        const <Object?>['zh_CN'],
      );

      await env.rawStore.close();
      final reopened = await LocalShopStore.open(
        path: env.liveDbPath,
        factory: databaseFactoryFfi,
      );
      try {
        final reopenedShops = await reopened.getShops();
        expect(reopenedShops.length, 1);
        final shop = reopenedShops.single;
        expect(shop.name, '旧版带表店');
        expect(shop.tablePhotoPath, isNull);
        expect(shop.dishes.length, 1);
        expect(shop.dishes.single.name, '旧版带表菜');
        expect(shop.dishes.single.photoPath, 'photos/v1_dish.jpg');
      } finally {
        await reopened.close();
      }
    });

    test('带标准 android_metadata 再叠加未知表/视图/索引/触发器：仍全部拒绝且数据不动', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final cases = <String, Uint8List>{
        'extra_table': await _v2WithMetadataAndExtra(
          env,
          'meta_extra_table',
          'CREATE TABLE extra_notes (id INTEGER)',
        ),
        'extra_view': await _v2WithMetadataAndExtra(
          env,
          'meta_extra_view',
          'CREATE VIEW v_extra AS SELECT id, name FROM shops',
        ),
        'extra_index': await _v2WithMetadataAndExtra(
          env,
          'meta_extra_index',
          'CREATE INDEX idx_extra_shop_name ON shops(name)',
        ),
        'extra_trigger': await _v2WithMetadataAndExtra(
          env,
          'meta_extra_trigger',
          'CREATE TRIGGER trg_extra AFTER INSERT ON shops BEGIN SELECT 1; END',
        ),
      };
      for (final entry in cases.entries) {
        final zip = writeZipFile(
          env,
          'android_meta_${entry.key}.zip',
          <String, List<int>>{'food_map.db': entry.value},
        );
        await _expectRejected(env, zip, msgSchema, before: snap);
      }
    });

    test('畸形 android_metadata（额外列/列名错/类型错/DEFAULT/多行）均拒绝且数据不动', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      Future<Uint8List> variant(
        String label,
        String sql,
        List<List<Object?>> rows,
      ) {
        return buildDbBytes(env, (db) async {
          await applyV2Schema(db);
          await _createAndroidMetadata(db, sql: sql, rows: rows);
        }, label: label);
      }

      final cases = <String, Uint8List>{
        'extra_column': await variant(
          'meta_extra_column',
          'CREATE TABLE android_metadata (locale TEXT, extra TEXT)',
          const <List<Object?>>[
            <Object?>['zh_CN', 'x'],
          ],
        ),
        'wrong_column_name': await variant(
          'meta_wrong_name',
          'CREATE TABLE android_metadata (language TEXT)',
          const <List<Object?>>[
            <Object?>['zh_CN'],
          ],
        ),
        'wrong_column_type': await variant(
          'meta_wrong_type',
          'CREATE TABLE android_metadata (locale INTEGER)',
          const <List<Object?>>[
            <Object?>['zh_CN'],
          ],
        ),
        'default_value': await variant(
          'meta_default',
          "CREATE TABLE android_metadata (locale TEXT DEFAULT 'en_US')",
          const <List<Object?>>[
            <Object?>['zh_CN'],
          ],
        ),
        'multiple_rows': await variant(
          'meta_multiple_rows',
          _standardMetadataSql,
          const <List<Object?>>[
            <Object?>['zh_CN'],
            <Object?>['en_US'],
          ],
        ),
      };
      for (final entry in cases.entries) {
        final zip = writeZipFile(
          env,
          'malformed_${entry.key}.zip',
          <String, List<int>>{'food_map.db': entry.value},
        );
        await _expectRejected(env, zip, msgSchema, before: snap);
      }
    });

    test('重复对象（sqlite_master 注入重复索引）：拒绝且数据不动', () async {
      final env = await _targetEnv(withBak: true);
      addTearDown(env.dispose);
      final snap = await _snapData(env);

      final duplicate = await buildDbBytes(env, (db) async {
        await applyV2Schema(db);
        await _createAndroidMetadata(
          db,
          rows: const <List<Object?>>[
            <Object?>['zh_CN'],
          ],
        );
        await db.execute('PRAGMA writable_schema = ON');
        await db.execute(
          'INSERT INTO sqlite_master(type, name, tbl_name, rootpage, sql) '
          'SELECT type, name, tbl_name, rootpage, sql FROM sqlite_master '
          "WHERE type = 'index' AND name = 'idx_shops_lat_lng'",
        );
      }, label: 'duplicate_object');
      final zip = writeZipFile(
        env,
        'duplicate_object.zip',
        <String, List<int>>{'food_map.db': duplicate},
      );
      await _expectRejected(env, zip, msgDbUnreadable, before: snap);
    });
  });
}
