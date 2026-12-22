import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/geo.dart';
import 'db.dart';
import 'models.dart';
import 'shop_repository.dart';

/// 应用自己的本地店铺库。和 [ShopRepository] 的区别只有一条：
/// 库连接可以关掉再打开——换机导入时要在同一个路径上把整份库换掉。
///
/// UI 仍然只通过 [ShopStore] 的六个方法用它；备份服务额外用 [dbPath]、
/// [close]、[reopen]、[checkpoint] 控制文件替换的时机。
class LocalShopStore implements ShopStore {
  LocalShopStore._({
    required this.dbPath,
    required DatabaseFactory databaseFactory,
    required Database database,
  }) : _factory = databaseFactory,
       _db = database,
       _repo = ShopRepository(database);

  /// 打开应用库；[path] 不传就落在平台默认数据库目录的 [AppDatabase.dbFileName]。
  static Future<LocalShopStore> open({
    String? path,
    DatabaseFactory? factory,
  }) async {
    final resolvedFactory = factory ?? databaseFactory;
    final dbPath =
        path ??
        p.join(await resolvedFactory.getDatabasesPath(), AppDatabase.dbFileName);
    final database = await AppDatabase.open(
      path: dbPath,
      factory: resolvedFactory,
    );
    return LocalShopStore._(
      dbPath: dbPath,
      databaseFactory: resolvedFactory,
      database: database,
    );
  }

  final String dbPath;
  final DatabaseFactory _factory;
  Database? _db;
  ShopRepository? _repo;

  DatabaseFactory get factory => _factory;

  bool get isOpen => _db != null;

  ShopRepository _requireRepo() {
    final repo = _repo;
    if (repo == null) throw StateError('local database is closed');
    return repo;
  }

  /// 把 WAL 里已经提交的内容并回主库文件并截断 WAL，导出和换库前调用。
  /// 忙的话抛错，调用方不能拿一份不完整的快照继续。
  Future<void> checkpoint() async {
    final db = _db;
    if (db == null) throw StateError('local database is closed');
    final rows = await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    if (rows.isEmpty) {
      throw StateError('wal checkpoint returned no result');
    }
    final busy = rows.first['busy'];
    if (busy is! int || busy != 0) {
      throw StateError('wal checkpoint is busy');
    }
  }

  /// 关掉当前连接。已经关了就什么也不做。
  Future<void> close() async {
    final db = _db;
    _db = null;
    _repo = null;
    if (db != null) await db.close();
  }

  /// 用同一个路径重新打开库（换库或回滚之后）。
  Future<void> reopen() async {
    if (_db != null) await close();
    final database = await AppDatabase.open(
      path: dbPath,
      factory: _factory,
    );
    _db = database;
    _repo = ShopRepository(database);
  }

  @override
  Future<List<Shop>> getShops() => _requireRepo().getShops();

  @override
  Future<Shop?> getShop(int id) => _requireRepo().getShop(id);

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) => _requireRepo().getNearbyShops(
    origin: origin,
    radiusMeters: radiusMeters,
  );

  @override
  Future<int> addShop(Shop shop) => _requireRepo().addShop(shop);

  @override
  Future<void> updateShop(Shop shop) => _requireRepo().updateShop(shop);

  @override
  Future<void> deleteShop(int id) => _requireRepo().deleteShop(id);
}

/// 换库前把候选文件搬到正式目录旁；只处理传进来的这一个文件。
Future<void> copyRegularFile(File source, String destination) async {
  final target = File(destination);
  if (await target.exists()) await target.delete();
  await source.copy(destination);
}

/// 递归复制一个目录；目标已存在时合并进去（调用方保证目标是全新的）。
Future<void> copyDirectoryContents(Directory source, Directory target) async {
  await target.create(recursive: true);
  if (!await source.exists()) return;
  await for (final entity in source.list(followLinks: false)) {
    final name = p.basename(entity.path);
    final destination = p.join(target.path, name);
    if (entity is Directory) {
      await copyDirectoryContents(entity, Directory(destination));
    } else if (entity is File) {
      await entity.copy(destination);
    }
  }
}
