import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:path/path.dart' as p;

import 'package:food_map/core/amap_key_store.dart';
import 'package:food_map/core/geo.dart';
import 'package:food_map/data/backup_file_gateway.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/db.dart';
import 'package:food_map/data/dish_photo_store.dart';
import 'package:food_map/data/local_shop_store.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/data/shop_repository.dart';

/// 仅用于测试的合成 Key：形状合法，但不是任何真实高德 Key。
const String syntheticKeyA = '0123456789abcdef0123456789abcdef';
const String syntheticKeyB = 'FEDCBA9876543210fedcba9876543210';

/// 坏包/导出失败等路径的精确文案（与 backup_service.dart 对照）。
const String msgBadPackage = '这个备份包坏了或不完整，现有记录没动。';
const String msgExportFailed = '备份没打成，原记录没动。再试一次。';
const String msgExportMissingPhoto = '有照片文件找不到了，备份没做成；先把那张照片补回来。';
const String msgExportEmptyPhoto = '有照片文件是空的，备份没做成；先把那张照片补回来。';
const String msgNoDb = '这个备份包里没有找到记录库，现有记录没动。';
const String msgEmptyDb = '备份里的数据库是空的，现有记录没动。';
const String msgDbUnreadable = '备份里的数据库读不了，现有记录没动。';
const String msgIntegrity = '备份里的数据库校验没通过，现有记录没动。';
const String msgForeignKey = '备份里的菜品记录挂不到店上，现有记录没动。';
const String msgFutureVersion = '这个备份来自更新的版本，这个版本的应用还打不开。';
const String msgSchema = '备份里的数据库结构不对，现有记录没动。';
const String msgMissingPhoto = '备份里少了一张记录引用的照片，现有记录没动。';
const String msgEmptyPhoto = '备份里有空的照片文件，现有记录没动。';
const String msgStalePreview = '这份预览已经失效了，请重新选一个备份包，现有记录没动。';
const String msgStalePreviewActual = '这份预览已经失效了，请重新选包。';
const String msgPickMissing = '没找到选中的备份包，现有记录没动。';
const String msgPreCopyFailed = '导入没成，现有记录没动。';
const String msgBusy = '上一个操作还没做完，稍等一下。';
const String msgRollbackOk = '替换没有成功，旧记录已退回去了。';
const String msgRollbackFailed =
    '替换没有成功，自动回退也没走完。先停手，别继续用这个应用；旧记录不一定回到了原位，别自己删改应用数据。';

/// 包在 [BackupService] 的 `LocalShopStore` 外面，用来注入 checkpoint / close /
/// reopen 的失败或阻塞，并记录调用次数。其余行为全部委托给真实的 [LocalShopStore]。
class HookedLocalShopStore implements LocalShopStore {
  HookedLocalShopStore(this.inner);

  final LocalShopStore inner;

  FutureOr<void> Function()? onCheckpoint;
  FutureOr<void> Function()? onClose;
  FutureOr<void> Function()? onReopen;

  /// 接下来多少次 reopen 在真正打开前注入失败。
  int reopenFailuresRemaining = 0;

  int checkpointCalls = 0;
  int closeCalls = 0;
  int reopenCalls = 0;
  int reopenAttempts = 0;

  @override
  String get dbPath => inner.dbPath;

  @override
  DatabaseFactory get factory => inner.factory;

  @override
  bool get isOpen => inner.isOpen;

  @override
  Future<void> checkpoint() async {
    checkpointCalls++;
    await onCheckpoint?.call();
    await inner.checkpoint();
  }

  @override
  Future<void> close() async {
    closeCalls++;
    await onClose?.call();
    await inner.close();
  }

  @override
  Future<void> reopen() async {
    reopenCalls++;
    reopenAttempts++;
    await onReopen?.call();
    if (reopenFailuresRemaining > 0) {
      reopenFailuresRemaining--;
      throw StateError('injected reopen failure');
    }
    await inner.reopen();
  }

  @override
  Future<List<Shop>> getShops() => inner.getShops();

  @override
  Future<Shop?> getShop(int id) => inner.getShop(id);

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) => inner.getNearbyShops(origin: origin, radiusMeters: radiusMeters);

  @override
  Future<int> addShop(Shop shop) => inner.addShop(shop);

  @override
  Future<void> updateShop(Shop shop) => inner.updateShop(shop);

  @override
  Future<void> deleteShop(int id) => inner.deleteShop(id);
}

/// 只提交内存状态、不写磁盘的店铺库替身，用于 UI 拼装测试。
class BudgetMemoryStore implements ShopStore {
  final List<Shop> shops = <Shop>[];
  int _nextId = 1;

  @override
  Future<int> addShop(Shop shop) async {
    final id = _nextId++;
    shops.add(
      Shop(
        id: id,
        name: shop.name,
        lat: shop.lat,
        lng: shop.lng,
        address: shop.address,
        category: shop.category,
        verdict: shop.verdict,
        note: shop.note,
        tablePhotoPath: shop.tablePhotoPath,
        dishes: shop.dishes,
      ),
    );
    return id;
  }

  @override
  Future<void> deleteShop(int id) async =>
      shops.removeWhere((Shop shop) => shop.id == id);

  @override
  Future<Shop?> getShop(int id) async {
    for (final shop in shops) {
      if (shop.id == id) return shop;
    }
    return null;
  }

  @override
  Future<List<NearbyShop>> getNearbyShops({
    required LatLng origin,
    required double radiusMeters,
  }) async => const <NearbyShop>[];

  @override
  Future<List<Shop>> getShops() async => List<Shop>.unmodifiable(shops);

  @override
  Future<void> updateShop(Shop shop) async {
    final index = shops.indexWhere((Shop item) => item.id == shop.id);
    if (index >= 0) shops[index] = shop;
  }
}

/// 假的系统文件面板：可排队返回值、注入错误、用 Completer 卡住调用。
class FakeBackupFileGateway implements BackupFileGateway {
  final List<String?> pickQueue = <String?>[];
  final List<bool> saveQueue = <bool>[];
  Object? pickError;
  Object? saveError;
  Completer<void>? pickGate;
  Completer<void>? saveGate;

  int pickCalls = 0;
  int saveCalls = 0;
  String? lastSourcePath;
  String? lastSuggestedName;
  bool? sourceExistedThen;
  Uint8List? sourceBytesThen;

  @override
  Future<String?> pickBackupZip() async {
    pickCalls++;
    final gate = pickGate;
    if (gate != null) await gate.future;
    final error = pickError;
    if (error != null) throw error;
    if (pickQueue.isEmpty) return null;
    return pickQueue.removeAt(0);
  }

  @override
  Future<bool> saveBackupZip({
    required String sourcePath,
    required String suggestedName,
  }) async {
    saveCalls++;
    lastSourcePath = sourcePath;
    lastSuggestedName = suggestedName;
    final file = File(sourcePath);
    sourceExistedThen = await file.exists();
    if (sourceExistedThen == true) {
      sourceBytesThen = await file.readAsBytes();
    }
    final gate = saveGate;
    if (gate != null) await gate.future;
    final error = saveError;
    if (error != null) throw error;
    if (saveQueue.isEmpty) return false;
    return saveQueue.removeAt(0);
  }
}

/// 可注入读/写失败的 Key 存储替身，同时记录每次收到的值。
class FlakyKeyStore implements AmapKeyStore {
  FlakyKeyStore([this.value]);

  String? value;
  int failNextSaves = 0;
  Object? readError;
  int readCalls = 0;
  int saveCalls = 0;
  final List<String> savedValues = <String>[];

  @override
  Future<String?> readKey() async {
    readCalls++;
    final error = readError;
    if (error != null) throw error;
    return value;
  }

  @override
  Future<void> saveKey(String key) async {
    saveCalls++;
    if (failNextSaves > 0) {
      failNextSaves--;
      throw StateError('injected save failure');
    }
    value = key;
    savedValues.add(key);
  }
}

int _dbCounter = 0;

/// 一套完全隔离的备份环境：临时沙箱、真实文件库、真实照片目录、真实 [BackupService]。
class BackupEnv {
  BackupEnv._({
    required this.sandbox,
    required this.dbDir,
    required this.documents,
    required this.tempRoot,
    required this.scratch,
  });

  final Directory sandbox;
  final Directory dbDir;
  final Directory documents;
  final Directory tempRoot;
  final Directory scratch;

  late final LocalShopStore rawStore;
  late final HookedLocalShopStore store;
  late final FileDishPhotoStore photos;
  late final BackupService service;

  String get liveDbPath => p.join(dbDir.path, AppDatabase.dbFileName);
  String get livePhotosPath => p.join(documents.path, 'photos');
  String get backupPath => '$liveDbPath.bak';

  static Future<BackupEnv> create() async {
    sqfliteFfiInit();
    final sandbox = await Directory.systemTemp.createTemp('crave_v03_verify_');
    final dbDir = Directory(p.join(sandbox.path, 'db'))
      ..createSync(recursive: true);
    final documents = Directory(p.join(sandbox.path, 'documents'))
      ..createSync(recursive: true);
    final tempRoot = Directory(p.join(sandbox.path, 'tmp'))
      ..createSync(recursive: true);
    final scratch = Directory(p.join(sandbox.path, 'scratch'))
      ..createSync(recursive: true);
    final env = BackupEnv._(
      sandbox: sandbox,
      dbDir: dbDir,
      documents: documents,
      tempRoot: tempRoot,
      scratch: scratch,
    );
    env.rawStore = await LocalShopStore.open(
      path: env.liveDbPath,
      factory: databaseFactoryFfi,
    );
    env.store = HookedLocalShopStore(env.rawStore);
    env.photos = FileDishPhotoStore(documentsDirectory: documents);
    await env.photos.photosDirectory.create(recursive: true);
    env.service = BackupService(
      store: env.store,
      photoStore: env.photos,
      factory: databaseFactoryFfi,
      tempRoot: tempRoot,
    );
    return env;
  }

  /// 关闭连接并删除整个沙箱；测试结束时必须调用。
  Future<void> dispose() async {
    try {
      await rawStore.close();
    } catch (_) {}
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        if (await sandbox.exists()) await sandbox.delete(recursive: true);
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
      }
    }
  }

  bool get sandboxCleaned => !sandbox.existsSync();
}

Future<String> writePhoto(BackupEnv env, String name, List<int> bytes) async {
  final dir = env.photos.photosDirectory;
  await dir.create(recursive: true);
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes, flush: true);
  return 'photos/$name';
}

Future<void> writeDocumentFile(
  BackupEnv env,
  String relativePath,
  List<int> bytes,
) async {
  final file = File(p.join(env.documents.path, relativePath));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
}

String sha256Hex(List<int> bytes) {
  final digest = Sha256.of(Uint8List.fromList(bytes));
  final buffer = StringBuffer();
  for (final byte in digest) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// 目录树清单：相对路径（`/` 分隔）→ `dir` / `file:<len>:<sha256>` / `link:<目标>` / `other`。
/// 不跟随链接；键按字典序排好，便于整串比较。
Map<String, String> treeManifest(Directory root) {
  final entries = <String, String>{};
  if (!root.existsSync()) return entries;
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    final rel = p.relative(entity.path, from: root.path).replaceAll('\\', '/');
    if (entity is Link) {
      entries[rel] = 'link:${entity.targetSync()}';
    } else if (entity is Directory) {
      entries[rel] = 'dir';
    } else if (entity is File) {
      final bytes = entity.readAsBytesSync();
      entries[rel] = 'file:${bytes.length}:${sha256Hex(bytes)}';
    } else {
      entries[rel] = 'other';
    }
  }
  final keys = entries.keys.toList()..sort();
  return <String, String>{
    for (final key in keys) key: entries[key]!,
  };
}

Map<String, String> documentsManifest(BackupEnv env) =>
    treeManifest(env.documents);

Map<String, String> dbDirManifest(BackupEnv env) => treeManifest(env.dbDir);

/// 整沙箱清单（含 db、documents、tmp、scratch）——用于证明可疑路径在沙箱外零落地。
Future<Map<String, String>> wholeSandboxManifest(BackupEnv env) async =>
    treeManifest(env.sandbox);

Map<String, Object?> shopToJson(Shop shop) => <String, Object?>{
  'id': shop.id,
  'name': shop.name,
  'lat': shop.lat,
  'lng': shop.lng,
  'address': shop.address,
  'category': shop.category,
  'verdict': shop.verdict,
  'note': shop.note,
  'tablePhotoPath': shop.tablePhotoPath,
  'companions': shop.companions,
  'dishes': <Map<String, Object?>>[
    for (final dish in shop.dishes)
      <String, Object?>{
        'id': dish.id,
        'name': dish.name,
        'verdict': dish.verdict,
        'note': dish.note,
        'photoPath': dish.photoPath,
      },
  ],
};

/// 现役数据的逻辑指纹：仓储层读到的店/菜全字段 + documents 目录清单与哈希。
Future<String> liveFingerprint(BackupEnv env) async {
  final shops = await env.store.getShops();
  return jsonEncode(<String, Object?>{
    'shops': <Map<String, Object?>>[
      for (final shop in shops) shopToJson(shop),
    ],
    'documents': documentsManifest(env),
  });
}

/// 用独立的只读连接读库里的原始行与 user_version；连接用完即关。
Future<Map<String, Object?>> readRawTables(String dbPath) async {
  final db = await databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
  );
  try {
    final versionRows = await db.rawQuery('PRAGMA user_version');
    final result = <String, Object?>{
      'user_version': versionRows.first.values.first,
    };
    final tables =
        (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN ('shops', 'dishes', 'shop_companions') ORDER BY name",
        )).map((row) => row['name'] as String).toList();
    for (final table in tables) {
      final order = table == 'shops' ? 'updated_at DESC, id DESC' : 'id ASC';
      final rows = await db.rawQuery('SELECT * FROM $table ORDER BY $order');
      result[table] = <Map<String, Object?>>[
        for (final row in rows) Map<String, Object?>.of(row),
      ];
    }
    return result;
  } finally {
    await db.close();
  }
}

Future<String> rawLiveFingerprint(BackupEnv env) async =>
    jsonEncode(await readRawTables(env.liveDbPath));

/// 单个库文件的逻辑指纹（任意路径），用于导出包/备份副本内容对比。
Future<String> rawFileFingerprint(String dbPath) async =>
    jsonEncode(await readRawTables(dbPath));

Future<String?> fileDigestOrNull(String path) async {
  final file = File(path);
  if (!await file.exists()) return null;
  return sha256Hex(await file.readAsBytes());
}

Future<String?> bakDigest(BackupEnv env) => fileDigestOrNull(env.backupPath);

// ---------------------------------------------------------------------------
// 读 zip
// ---------------------------------------------------------------------------

Archive readArchiveBytes(List<int> bytes) =>
    ZipDecoder().decodeBytes(Uint8List.fromList(bytes), verify: true);

Archive readArchiveFile(String path) =>
    readArchiveBytes(File(path).readAsBytesSync());

Map<String, Uint8List> archiveEntryBytes(Archive archive) {
  final map = <String, Uint8List>{};
  for (final file in archive.files) {
    final bytes = file.readBytes();
    map[file.name] = bytes == null ? Uint8List(0) : Uint8List.fromList(bytes);
  }
  return map;
}

List<String> archiveEntryNames(Archive archive) =>
    archive.files.map((file) => file.name).toList();

// ---------------------------------------------------------------------------
// 造 zip
// ---------------------------------------------------------------------------

/// 用 archive 包正常压出的 zip（deflate）。
Uint8List buildZipBytes(Map<String, List<int>> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    archive.add(ArchiveFile.bytes(entry.key, entry.value));
  }
  return ZipEncoder().encodeBytes(archive);
}

String writeZipFile(
  BackupEnv env,
  String name,
  Map<String, List<int>> entries,
) {
  final file = File(p.join(env.scratch.path, name));
  file.writeAsBytesSync(buildZipBytes(entries), flush: true);
  return file.path;
}

String writeRawFile(BackupEnv env, String name, List<int> bytes) {
  final file = File(p.join(env.scratch.path, name));
  file.writeAsBytesSync(bytes, flush: true);
  return file.path;
}

class RawZipEntry {
  const RawZipEntry(
    this.name,
    this.data, {
    this.mode = 0x81A4,
    this.crc32,
    this.declaredSize,
    this.flags = 0x0800,
  });

  final String name;
  final List<int> data;
  final int mode;
  final int? crc32;
  final int? declaredSize;
  final int flags;
}

/// 符号链接条目（Unix fileType 0xA000）。
const int modeSymlink = 0xA1FF;

/// 目录条目（Unix fileType 0x4000 + 0755）。
const int modeDirectory = 0x41ED;

void _u16(BytesBuilder out, int value) {
  final data = ByteData(2)..setUint16(0, value & 0xFFFF, Endian.little);
  out.add(data.buffer.asUint8List());
}

void _u32(BytesBuilder out, int value) {
  final data = ByteData(4)..setUint32(0, value & 0xFFFFFFFF, Endian.little);
  out.add(data.buffer.asUint8List());
}

/// 手写 stored（不压缩）zip：能造出重名、反斜杠、绝对路径、`../`、符号链接、
/// 错误 CRC 等正常压缩器不会生成、但校验方必须顶住的输入。
Uint8List storedZip(List<RawZipEntry> entries) {
  final local = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  final offsets = <int>[];
  for (final entry in entries) {
    offsets.add(local.length);
    final name = utf8.encode(entry.name);
    final data = entry.data;
    final crc = entry.crc32 ?? (getCrc32(data) & 0xFFFFFFFF);
    final size = entry.declaredSize ?? data.length;
    _u32(local, 0x04034b50);
    _u16(local, 20);
    _u16(local, entry.flags);
    _u16(local, 0); // method: stored
    _u16(local, 0); // time
    _u16(local, 0); // date
    _u32(local, crc);
    _u32(local, data.length);
    _u32(local, size);
    _u16(local, name.length);
    _u16(local, 0);
    local.add(name);
    local.add(data);
  }
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final name = utf8.encode(entry.name);
    final data = entry.data;
    final crc = entry.crc32 ?? (getCrc32(data) & 0xFFFFFFFF);
    final size = entry.declaredSize ?? data.length;
    _u32(central, 0x02014b50);
    _u16(central, (3 << 8) | 20); // version made by: Unix
    _u16(central, 20);
    _u16(central, entry.flags);
    _u16(central, 0); // method: stored
    _u16(central, 0); // time
    _u16(central, 0); // date
    _u32(central, crc);
    _u32(central, data.length);
    _u32(central, size);
    _u16(central, name.length);
    _u16(central, 0); // extra length
    _u16(central, 0); // comment length
    _u16(central, 0); // disk number start
    _u16(central, 0); // internal attributes
    _u32(central, (entry.mode & 0xFFFF) << 16);
    _u32(central, offsets[i]);
    central.add(name);
  }
  final localBytes = local.toBytes();
  final centralBytes = central.toBytes();
  final out = BytesBuilder(copy: false)
    ..add(localBytes)
    ..add(centralBytes);
  _u32(out, 0x06054b50);
  _u16(out, 0); // disk number
  _u16(out, 0); // central directory start disk
  _u16(out, entries.length);
  _u16(out, entries.length);
  _u32(out, centralBytes.length);
  _u32(out, localBytes.length);
  _u16(out, 0); // comment length
  return out.toBytes();
}

String writeStoredZipFile(BackupEnv env, String name, List<RawZipEntry> entries) {
  final file = File(p.join(env.scratch.path, name));
  file.writeAsBytesSync(storedZip(entries), flush: true);
  return file.path;
}

// ---------------------------------------------------------------------------
// 造库
// ---------------------------------------------------------------------------

Future<void> _deleteWithSidecars(String path) async {
  for (final suffix in const <String>['', '-wal', '-shm', '-journal']) {
    final file = File('$path$suffix');
    if (await file.exists()) await file.delete();
  }
}

/// 在 scratch 里用独立连接造一个库文件，返回字节；临时库文件与 sidecar 随后清掉。
Future<Uint8List> buildDbBytes(
  BackupEnv env,
  Future<void> Function(Database db) body, {
  String label = 'fixture',
}) async {
  final file = File(p.join(env.scratch.path, '${label}_${_dbCounter++}.db'));
  final db = await databaseFactoryFfi.openDatabase(
    file.path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await db.execute('PRAGMA journal_mode = DELETE');
    await body(db);
  } finally {
    await db.close();
  }
  final bytes = await file.readAsBytes();
  await _deleteWithSidecars(file.path);
  return bytes;
}

/// 按 AppDatabase 的真实建库 SQL 建当前版本结构并写 user_version。
Future<void> applyV2Schema(Database db) async {
  await AppDatabase.createSchema(db, AppDatabase.schemaVersion);
  await db.execute('PRAGMA user_version = ${AppDatabase.schemaVersion}');
}

/// 手工建 v1 结构（shops 没有 table_photo_path）并写 user_version=1。
Future<void> createV1Schema(Database db) async {
  await db.execute('''
    CREATE TABLE shops (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      name       TEXT    NOT NULL,
      lat        REAL,
      lng        REAL,
      address    TEXT,
      category   TEXT,
      verdict    INTEGER,
      note       TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''');
  await db.execute('CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)');
  await db.execute('''
    CREATE TABLE dishes (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
      name       TEXT    NOT NULL,
      verdict    INTEGER,
      note       TEXT,
      photo_path TEXT,
      created_at INTEGER NOT NULL
    )
  ''');
  await db.execute('CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)');
  await db.execute('PRAGMA user_version = 1');
}

/// 向一个已建好结构的库插入一条店 + 若干菜（直接走 SQL，可指定任意 id/时间/挂靠）。
Future<void> insertShopRows(
  Database db, {
  required int id,
  required String name,
  double? lat,
  double? lng,
  String? address,
  String? category,
  int? verdict,
  String? note,
  String? tablePhotoPath,
  List<String> companions = const <String>[],
  required int createdAt,
  required int updatedAt,
  List<Map<String, Object?>> dishes = const <Map<String, Object?>>[],
}) async {
  await db.insert('shops', <String, Object?>{
    'id': id,
    'name': name,
    'lat': lat,
    'lng': lng,
    'address': address,
    'category': category,
    'verdict': verdict,
    'note': note,
    'table_photo_path': tablePhotoPath,
    'created_at': createdAt,
    'updated_at': updatedAt,
  });
  for (final dish in dishes) {
    await db.insert('dishes', <String, Object?>{
      'shop_id': id,
      'name': dish['name'],
      'verdict': dish['verdict'],
      'note': dish['note'],
      'photo_path': dish['photo_path'],
      'created_at': dish['created_at'] ?? createdAt,
    });
  }
  for (final companion in companions) {
    await db.insert('shop_companions', <String, Object?>{
      'shop_id': id,
      'name': companion,
      'created_at': createdAt,
    });
  }
}

// ---------------------------------------------------------------------------
// 合成导出包 / 照片载荷（固定字节，便于哈希比对）
// ---------------------------------------------------------------------------

List<int> photoBytes(String tag, {int length = 96}) => List<int>.generate(
  length,
  (int index) => (index * 31 + tag.codeUnitAt(0) + index ~/ 7) & 0xFF,
);
