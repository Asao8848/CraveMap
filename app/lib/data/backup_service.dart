import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'backup_file_gateway.dart';
import 'db.dart';
import 'dish_photo_store.dart';
import 'local_shop_store.dart';
import 'models.dart';

/// 用户在确认框里看到的三项数字。导入前对这一份预览确认，提交时也核对它。
class BackupPreview {
  const BackupPreview({
    required this.shopCount,
    required this.dishCount,
    required this.photoCount,
  });

  final int shopCount;
  final int dishCount;

  /// 包里 `photos/` 下的照片文件数，含没有被任何记录引用的照片。
  final int photoCount;

  @override
  String toString() =>
      'BackupPreview(shops: $shopCount, dishes: $dishCount, photos: $photoCount)';
}

/// 备份包的读写。
///
/// 备份包是一个 zip：`food_map.db`（快照）+ `photos/<文件名>`（照片原件）。
/// 包里含真实位置和照片，只在用户自己选的本机位置落地：不上传服务器、不写日志，
/// 所有错误文案都不带坐标、店名、照片名或 Key。
///
/// 导入分两步：先 [stageImport] 在隔离临时目录里解包、校验、升级候选库，
/// 返回预览；用户确认后再 [commitImport] 备份旧库为 `.bak` 并替换。
/// 在提交之前，现有库、照片目录和 `.bak` 都不会被碰。
class BackupService {
  BackupService({
    required LocalShopStore store,
    required FileDishPhotoStore photoStore,
    DatabaseFactory? factory,
    Directory? tempRoot,
  }) : _store = store,
       _photos = photoStore,
       _factory = factory ?? store.factory,
       _tempRoot = tempRoot ?? Directory.systemTemp;

  final LocalShopStore _store;
  final FileDishPhotoStore _photos;
  final DatabaseFactory _factory;
  final Directory _tempRoot;
  final Random _random = Random();

  _PendingImport? _pending;
  bool _mutating = false;

  static const String _exportPrefix = 'crave_backup_export_';
  static const String _importPrefix = 'crave_backup_import_';

  /// 防压缩炸弹的上限：条目数、单条声明/实际大小、全部解压后的大小。
  static const int _maxEntries = 20000;
  static const int _maxSingleEntryBytes = 256 * 1024 * 1024;
  static const int _maxTotalBytes = 4 * 1024 * 1024 * 1024;

  static const String _msgBadPackage = '这个备份包坏了或不完整，现有记录没动。';
  static const String _msgExportFailed = '备份没打成，原记录没动。再试一次。';

  void _ensureNotBusy() {
    if (_mutating) {
      throw const BackupException('上一个操作还没做完，稍等一下。');
    }
  }

  // ---------------------------------------------------------------------------
  // 导出
  // ---------------------------------------------------------------------------

  /// 生成一个备份 zip，返回它的临时路径；调用方交给系统保存面板后，
  /// 用 [discardExportZip] 清掉临时包。不移动、不改写原库和原照片。
  Future<String> createExportArchive() async {
    _ensureNotBusy();
    _mutating = true;
    Directory? tempDir;
    ZipFileEncoder? encoder;
    try {
      try {
        await _store.checkpoint();
      } catch (_) {
        throw const BackupException(_msgExportFailed);
      }
      tempDir = await _createTempDir(_exportPrefix);
      final snapshotPath = p.join(tempDir.path, 'food_map.db');
      try {
        await copyRegularFile(File(_store.dbPath), snapshotPath);
      } catch (_) {
        throw const BackupException(_msgExportFailed);
      }

      final List<Shop> shops;
      try {
        shops = await _store.getShops();
      } catch (_) {
        throw const BackupException(_msgExportFailed);
      }

      // 每一条记录引用的照片都必须在照片目录里、是普通文件、且不是空文件。
      final referencedNames = <String>{};
      for (final shop in shops) {
        final tablePhoto = shop.tablePhotoPath;
        if (tablePhoto != null && tablePhoto.trim().isNotEmpty) {
          referencedNames.add(await _requireLivePhoto(tablePhoto));
        }
        for (final dish in shop.dishes) {
          final photo = dish.photoPath;
          if (photo != null && photo.trim().isNotEmpty) {
            referencedNames.add(await _requireLivePhoto(photo));
          }
        }
      }

      final photosDir = _photos.photosDirectory;
      final regularFiles = <File>[];
      if (await photosDir.exists()) {
        try {
          await for (final entity in photosDir.list(followLinks: false)) {
            if (entity is File) regularFiles.add(entity);
          }
        } catch (_) {
          throw const BackupException(_msgExportFailed);
        }
      }
      regularFiles.sort((File a, File b) => a.path.compareTo(b.path));

      final toPack = <File>[];
      final packedNames = <String>{};
      for (final file in regularFiles) {
        final name = p.basename(file.path);
        final referenced = referencedNames.contains(name);
        if (!_isSafePhotoFileName(name)) {
          // 不是自己起的照片名：被记录引用的不能悄悄漏掉，没被引用的不捎带。
          if (referenced) throw const BackupException(_msgExportFailed);
          continue;
        }
        final int size;
        try {
          size = await file.length();
        } catch (_) {
          throw const BackupException(_msgExportFailed);
        }
        if (size <= 0) {
          if (referenced) throw const BackupException(_msgExportEmptyPhoto);
          continue;
        }
        packedNames.add(name);
        toPack.add(file);
      }
      if (!_coversAllReferenced(referencedNames, packedNames)) {
        throw const BackupException(_msgExportMissingPhoto);
      }

      final zipPath = p.join(tempDir.path, 'crave_backup.zip');
      encoder = ZipFileEncoder();
      encoder.create(zipPath);
      await encoder.addFile(File(snapshotPath), 'food_map.db');
      for (final file in toPack) {
        await encoder.addFile(file, 'photos/${p.basename(file.path)}');
      }
      await encoder.close();
      encoder = null;

      final zipped = File(zipPath);
      if (!await zipped.exists() || await zipped.length() <= 0) {
        throw const BackupException(_msgExportFailed);
      }
      return zipPath;
    } on BackupException {
      if (encoder != null) {
        try {
          await encoder.close();
        } catch (_) {}
      }
      if (tempDir != null) await _deleteQuietly(tempDir);
      rethrow;
    } catch (_) {
      if (encoder != null) {
        try {
          await encoder.close();
        } catch (_) {}
      }
      if (tempDir != null) await _deleteQuietly(tempDir);
      throw const BackupException(_msgExportFailed);
    } finally {
      _mutating = false;
    }
  }

  Future<String> _requireLivePhoto(String relativePath) async {
    final local = _photos.localPath(relativePath);
    if (local == null) throw const BackupException(_msgExportMissingPhoto);
    final file = File(local);
    if (!await file.exists()) {
      throw const BackupException(_msgExportMissingPhoto);
    }
    final size = await file.length();
    if (size <= 0) throw const BackupException(_msgExportEmptyPhoto);
    return p.basename(local);
  }

  static bool _coversAllReferenced(Set<String> referenced, Set<String> packed) {
    for (final name in referenced) {
      if (!packed.contains(name)) return false;
    }
    return true;
  }

  /// 清掉 [createExportArchive] 产生的临时目录。只认自己起的目录名前缀，
  /// 别处传进来的路径一律不动；失败不抛。
  static Future<void> discardExportZip(String zipPath) async {
    try {
      final parent = File(zipPath).parent;
      if (!p.basename(parent.path).startsWith(_exportPrefix)) return;
      if (p.dirname(p.normalize(zipPath)) != p.normalize(parent.path)) return;
      if (await parent.exists()) await parent.delete(recursive: true);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // 导入：解包校验（不碰现有数据）
  // ---------------------------------------------------------------------------

  /// 把选中的 zip 解到隔离临时目录并做完整校验；通过后返回预览。
  /// 任何一步失败都清掉临时目录并抛 [BackupException]，现有数据原样不动。
  Future<BackupPreview> stageImport(String zipPath) async {
    _ensureNotBusy();
    _mutating = true;
    Directory? root;
    try {
      final old = _pending;
      _pending = null;
      if (old != null) await _deleteQuietly(old.root);
      root = await _createTempDir(_importPrefix);
      final preview = await _extractAndInspect(zipPath, root);
      _pending = _PendingImport(root: root, preview: preview);
      return preview;
    } on BackupException {
      if (root != null) await _deleteQuietly(root);
      rethrow;
    } catch (_) {
      if (root != null) await _deleteQuietly(root);
      throw const BackupException(_msgBadPackage);
    } finally {
      if (_isNativePickedCache(zipPath)) {
        await _deleteQuietly(File(zipPath));
      }
      _mutating = false;
    }
  }

  /// 原生文件选择把用户选中的文件复制到 `cacheDir/backup_import/picked_*.zip`；
  /// 那是我们自己的临时副本，用完就删。其它路径（比如测试夹具）不归这里管。
  static bool _isNativePickedCache(String path) {
    final normalized = p.normalize(path);
    final base = p.basename(normalized);
    return p.basename(p.dirname(normalized)) == 'backup_import' &&
        base.startsWith('picked_') &&
        base.endsWith('.zip');
  }

  Future<BackupPreview> _extractAndInspect(
    String zipPath,
    Directory root,
  ) async {
    final zipFile = File(zipPath);
    if (!await zipFile.exists()) {
      throw const BackupException('没找到选中的备份包，现有记录没动。');
    }
    if (await zipFile.length() <= 0) {
      throw const BackupException(_msgBadPackage);
    }

    final input = InputFileStream(zipPath);
    try {
      final names = <String>{};
      var entryCount = 0;
      var declaredTotal = 0;
      var duplicateName = false;
      final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(
          input,
          verify: true,
          callback: (ArchiveFile entry) {
            entryCount++;
            if (entryCount > _maxEntries) throw const _DecodeAbort();
            final size = entry.size;
            if (size < 0 || size > _maxSingleEntryBytes) {
              throw const _DecodeAbort();
            }
            declaredTotal += size;
            if (declaredTotal > _maxTotalBytes) throw const _DecodeAbort();
            if (!names.add(entry.name)) duplicateName = true;
          },
        );
      } catch (_) {
        throw const BackupException(_msgBadPackage);
      }
      if (duplicateName || entryCount != archive.files.length) {
        throw const BackupException(_msgBadPackage);
      }

      // 先整包分类，任何一条不在白名单里的条目都让整包作废，不写半截。
      ArchiveFile? dbEntry;
      final photoEntries = <String, ArchiveFile>{};
      for (final entry in archive.files) {
        final kind = _classifyEntry(entry);
        if (kind == null) throw const BackupException(_msgBadPackage);
        switch (kind) {
          case _EntryKind.database:
            if (dbEntry != null) throw const BackupException(_msgBadPackage);
            dbEntry = entry;
          case _EntryKind.photosDir:
            break;
          case _EntryKind.photo:
            final filename = entry.name.substring('photos/'.length);
            if (photoEntries.containsKey(filename)) {
              throw const BackupException(_msgBadPackage);
            }
            photoEntries[filename] = entry;
        }
      }
      if (dbEntry == null) {
        throw const BackupException('这个备份包里没有找到记录库，现有记录没动。');
      }
      if (dbEntry.size <= 0) {
        throw const BackupException('备份里的数据库是空的，现有记录没动。');
      }
      for (final entry in photoEntries.values) {
        if (entry.size <= 0) throw const BackupException(_msgEmptyPhoto);
      }

      await root.create(recursive: true);
      final photosDir = Directory(p.join(root.path, 'photos'));
      await photosDir.create(recursive: true);

      // 数据库：写后核对实际字节数等于声明大小。
      await _extractEntry(dbEntry, p.join(root.path, 'food_map.db'));
      for (final entry in photoEntries.values) {
        await _extractEntry(entry, photosDir);
      }

      final rootDb = File(p.join(root.path, 'food_map.db'));
      if (!await rootDb.exists() || await rootDb.length() <= 0) {
        throw const BackupException(_msgBadPackage);
      }
      return await _inspectCandidate(root.path, photoEntries.keys.toSet());
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException(_msgBadPackage);
    } finally {
      try {
        await input.close();
      } catch (_) {}
    }
  }

  Future<void> _extractEntry(ArchiveFile entry, Object destination) async {
    // `photos/` 的目录条目没有内容，不必落盘。
    if (entry.isDirectory) return;
    final path = destination is String
        ? destination
        : p.join(
            (destination as Directory).path,
            entry.name.substring('photos/'.length),
          );
    final target = File(path);
    final output = OutputFileStream(path);
    var closed = false;
    try {
      entry.writeContent(output);
      final written = output.length;
      await output.close();
      closed = true;
      if (written != entry.size) throw const _DecodeAbort();
      if (await target.length() != entry.size) throw const _DecodeAbort();
    } finally {
      if (!closed) {
        try {
          await output.close();
        } catch (_) {}
      }
    }
  }

  _EntryKind? _classifyEntry(ArchiveFile entry) {
    final name = entry.name;
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.contains('\\') ||
        name.contains(':') ||
        name.contains('//')) {
      return null;
    }
    for (final unit in name.codeUnits) {
      if (unit < 0x20 || unit == 0x7f) return null;
    }
    final fileType = entry.mode & 0xf000;
    if (entry.isSymbolicLink || fileType == 0xa000) return null;
    if (entry.isDirectory) {
      // 只允许包内 `photos/` 这一个目录条目（有的工具会写成不带斜杠的 `photos`）。
      if (name == 'photos/' || name == 'photos') return _EntryKind.photosDir;
      return null;
    }
    if (!entry.isFile) return null;
    if (fileType != 0 && fileType != 0x8000) return null;
    if (name == 'food_map.db') return _EntryKind.database;
    if (name.startsWith('photos/')) {
      final filename = name.substring('photos/'.length);
      if (!_isSafePhotoFileName(filename)) return null;
      return _EntryKind.photo;
    }
    return null;
  }

  /// 只读探针看完整性、版本；需要时在隔离候选上让 [AppDatabase.open] 把旧库升到当前版本，
  /// 然后逐项核对结构、外键、照片引用，最后把候选库落成干净的单文件。
  Future<BackupPreview> _inspectCandidate(
    String rootPath,
    Set<String> photoNames,
  ) async {
    final rootDb = p.join(rootPath, 'food_map.db');
    final factory = _factory;

    int userVersion;
    Database? probe;
    try {
      probe = await factory.openDatabase(
        rootDb,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final integrity = await probe.rawQuery('PRAGMA integrity_check');
      if (!_integrityOk(integrity)) throw const BackupException(_msgIntegrity);
      final versionRows = await probe.rawQuery('PRAGMA user_version');
      final value = versionRows.isEmpty || versionRows.first.values.isEmpty
          ? null
          : versionRows.first.values.first;
      if (value is! int) throw const BackupException(_msgDbUnreadable);
      userVersion = value;
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException(_msgDbUnreadable);
    } finally {
      if (probe != null) await _closeQuietly(probe);
    }

    if (userVersion > AppDatabase.schemaVersion) {
      throw const BackupException(_msgFutureVersion);
    }
    if (userVersion < 1) {
      throw const BackupException(_msgSchema);
    }

    Database? candidate;
    try {
      try {
        // v1/v2：onUpgrade 在隔离候选上补列建表并升到 v3；v3：直接打开。
        candidate = await AppDatabase.open(path: rootDb, factory: factory);
      } catch (_) {
        throw const BackupException(_msgSchema);
      }

      final integrity = await candidate.rawQuery('PRAGMA integrity_check');
      if (!_integrityOk(integrity)) throw const BackupException(_msgIntegrity);

      final fkErrors = await candidate.rawQuery('PRAGMA foreign_key_check');
      if (fkErrors.isNotEmpty) throw const BackupException(_msgForeignKey);

      await _checkSchemaObjects(candidate);
      await _checkColumns(candidate, 'shops', _shopColumns);
      await _checkColumns(candidate, 'dishes', _dishColumns);
      await _checkDishForeignKey(candidate);
      await _checkColumns(candidate, 'shop_companions', _companionColumns);
      await _checkCompanionForeignKey(candidate);

      final orphans = await _scalar(
        candidate,
        'SELECT COUNT(*) FROM dishes WHERE shop_id NOT IN (SELECT id FROM shops)',
      );
      if (orphans != 0) throw const BackupException(_msgForeignKey);
      final companionOrphans = await _scalar(
        candidate,
        'SELECT COUNT(*) FROM shop_companions '
        'WHERE shop_id NOT IN (SELECT id FROM shops)',
      );
      if (companionOrphans != 0) throw const BackupException(_msgForeignKey);
      await _checkCompanionNames(candidate);

      final shopCount = await _scalar(candidate, 'SELECT COUNT(*) FROM shops');
      final dishCount = await _scalar(candidate, 'SELECT COUNT(*) FROM dishes');

      final refs = await candidate.rawQuery(
        'SELECT table_photo_path AS path FROM shops '
        'WHERE table_photo_path IS NOT NULL '
        'UNION ALL '
        'SELECT photo_path AS path FROM dishes WHERE photo_path IS NOT NULL',
      );
      for (final row in refs) {
        final value = row['path'];
        if (value == null) continue;
        if (value is! String) throw const BackupException(_msgMissingPhoto);
        if (value.isEmpty) continue;
        final filename = _photoRefFileName(value);
        if (filename == null || !photoNames.contains(filename)) {
          throw const BackupException(_msgMissingPhoto);
        }
      }
      // 验证完引用后确认每张照片都实际落盘且非空。
      for (final filename in photoNames) {
        final file = File(p.join(rootPath, 'photos', filename));
        if (!await file.exists() || await file.length() <= 0) {
          throw const BackupException(_msgEmptyPhoto);
        }
      }

      // 把候选库并成单文件：不留 -wal/-shm/-journal，替换时只搬一个文件。
      final checkpoint = await candidate.rawQuery(
        'PRAGMA wal_checkpoint(TRUNCATE)',
      );
      if (checkpoint.isEmpty) throw const BackupException(_msgDbUnreadable);
      final busy = checkpoint.first['busy'];
      if (busy is! int || busy != 0) {
        throw const BackupException(_msgDbUnreadable);
      }
      final modeRows = await candidate.rawQuery('PRAGMA journal_mode=DELETE');
      final mode = modeRows.isEmpty || modeRows.first.values.isEmpty
          ? null
          : modeRows.first.values.first;
      if (mode is! String || mode.toLowerCase() != 'delete') {
        throw const BackupException(_msgDbUnreadable);
      }
      await candidate.close();
      candidate = null;
      await _deleteSidecars(rootDb);

      return BackupPreview(
        shopCount: shopCount,
        dishCount: dishCount,
        photoCount: photoNames.length,
      );
    } on BackupException {
      rethrow;
    } catch (_) {
      throw const BackupException(_msgDbUnreadable);
    } finally {
      final db = candidate;
      if (db != null) await _closeQuietly(db);
    }
  }

  static Future<void> _checkSchemaObjects(Database db) async {
    final rows = await db.rawQuery(
      "SELECT type, name, tbl_name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'",
    );
    const expected = <String>{
      'table|shops|shops',
      'index|idx_shops_lat_lng|shops',
      'table|dishes|dishes',
      'index|idx_dishes_shop_id|dishes',
      'table|shop_companions|shop_companions',
      'index|idx_shop_companions_shop_id|shop_companions',
    };
    const androidMetadata = 'table|android_metadata|android_metadata';
    if (rows.length < expected.length || rows.length > expected.length + 1) {
      throw const BackupException(_msgSchema);
    }
    final seen = <String>{};
    var hasAndroidMetadata = false;
    for (final row in rows) {
      final key = '${row['type']}|${row['name']}|${row['tbl_name']}';
      if (!seen.add(key)) throw const BackupException(_msgSchema);
      if (!expected.contains(key)) {
        if (key != androidMetadata) {
          throw const BackupException(_msgSchema);
        }
        hasAndroidMetadata = true;
      }
    }
    if (!seen.containsAll(expected) ||
        rows.length != expected.length + (hasAndroidMetadata ? 1 : 0)) {
      throw const BackupException(_msgSchema);
    }
    if (hasAndroidMetadata) await _checkAndroidMetadata(db);
  }

  /// Android sqflite 会自动建 `android_metadata`，系统建的表固定只有
  /// `locale TEXT` 一列。这里只放行这个形状，同名但结构不对的表仍然拒绝。
  static Future<void> _checkAndroidMetadata(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(android_metadata)');
    if (columns.length != 1) throw const BackupException(_msgSchema);
    final column = columns.first;
    final type = column['type'];
    if (column['name'] != 'locale' ||
        type is! String ||
        type.toUpperCase() != 'TEXT' ||
        column['notnull'] != 0 ||
        column['dflt_value'] != null ||
        column['pk'] != 0) {
      throw const BackupException(_msgSchema);
    }
    final count = await _scalar(db, 'SELECT COUNT(*) FROM android_metadata');
    if (count > 1) {
      throw const BackupException(_msgSchema);
    }
  }

  static Future<void> _checkColumns(
    Database db,
    String table,
    Map<String, _ColumnSpec> expected,
  ) async {
    // 只接受已知表名，PRAGMA 不能带参数占位。
    if (table != 'shops' && table != 'dishes' && table != 'shop_companions') {
      throw const BackupException(_msgSchema);
    }
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    if (rows.length != expected.length) throw const BackupException(_msgSchema);
    final seen = <String>{};
    for (final row in rows) {
      final name = row['name'];
      if (name is! String) throw const BackupException(_msgSchema);
      final spec = expected[name];
      if (spec == null || !seen.add(name)) {
        throw const BackupException(_msgSchema);
      }
      final type = row['type'];
      final notNull = row['notnull'];
      final pk = row['pk'];
      if (type is! String ||
          type.toUpperCase() != spec.type ||
          notNull is! int ||
          (notNull != 0) != spec.notNull ||
          pk is! int ||
          (pk != 0) != spec.pk) {
        throw const BackupException(_msgSchema);
      }
    }
  }

  static Future<void> _checkDishForeignKey(Database db) async {
    final rows = await db.rawQuery('PRAGMA foreign_key_list(dishes)');
    if (rows.length != 1) throw const BackupException(_msgSchema);
    final row = rows.first;
    if (row['table'] != 'shops' ||
        row['from'] != 'shop_id' ||
        row['to'] != 'id' ||
        row['on_delete'] != 'CASCADE') {
      throw const BackupException(_msgSchema);
    }
  }

  static Future<void> _checkCompanionForeignKey(Database db) async {
    final rows = await db.rawQuery('PRAGMA foreign_key_list(shop_companions)');
    if (rows.length != 1) throw const BackupException(_msgSchema);
    final row = rows.first;
    if (row['table'] != 'shops' ||
        row['from'] != 'shop_id' ||
        row['to'] != 'id' ||
        row['on_delete'] != 'CASCADE') {
      throw const BackupException(_msgSchema);
    }
  }

  /// 同席人名按应用层 [String.trim]（覆盖 Unicode 空白）核对：只含空白的名字、
  /// 带首尾空白的名字、同一家店重复的名字都算畸形备份，预览阶段整包拒收，
  /// 候选库不会落成现役库。正常录入与导出的人名已按同一口径归一化。
  static Future<void> _checkCompanionNames(Database db) async {
    final rows = await db.rawQuery(
      'SELECT shop_id, name FROM shop_companions ORDER BY shop_id ASC, id ASC',
    );
    final seenByShop = <int, Set<String>>{};
    for (final row in rows) {
      final shopId = row['shop_id'];
      final name = row['name'];
      if (shopId is! int || name is! String) {
        throw const BackupException(_msgSchema);
      }
      if (name.isEmpty || name != name.trim()) {
        throw const BackupException(_msgSchema);
      }
      final seen = seenByShop.putIfAbsent(shopId, () => <String>{});
      if (!seen.add(name)) throw const BackupException(_msgSchema);
    }
  }

  /// `PRAGMA user_version` 之外再取计数；COUNT 一定返回整数。
  static Future<int> _scalar(Database db, String sql) async {
    final rows = await db.rawQuery(sql);
    if (rows.isEmpty) throw const BackupException(_msgDbUnreadable);
    final value = rows.first.values.first;
    if (value is! int) throw const BackupException(_msgDbUnreadable);
    return value;
  }

  static bool _integrityOk(List<Map<String, Object?>> rows) {
    if (rows.length != 1) return false;
    final values = rows.first.values;
    if (values.length != 1) return false;
    final value = values.first;
    return value is String && value == 'ok';
  }

  // ---------------------------------------------------------------------------
  // 导入：确认后替换（失败回滚）
  // ---------------------------------------------------------------------------

  /// 执行替换。只有与当前暂存预览是同一份时才继续；成功后旧库留在 `<库>.bak`。
  Future<void> commitImport(BackupPreview preview) async {
    _ensureNotBusy();
    _mutating = true;
    try {
      final pending = _pending;
      if (pending == null || !identical(pending.preview, preview)) {
        throw const BackupException('这份预览已经失效了，请重新选包。');
      }

      final liveDb = _store.dbPath;
      final documents = _photos.documentsDirectory.path;
      final livePhotos = _photos.photosDirectory.path;
      final suffix =
          '${DateTime.now().microsecondsSinceEpoch}_'
          '${_random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0')}';
      final stagingDb = '$liveDb.import_new_$suffix';
      final stagingPhotos = p.join(documents, 'photos.import_new_$suffix');
      final bakPath = '$liveDb.bak';
      final bakTmp = '$liveDb.bak.tmp_$suffix';
      final bakPrev = '$liveDb.bak.prev_$suffix';
      final oldDb = '$liveDb.old_$suffix';
      final oldPhotos = p.join(documents, 'photos.import_old_$suffix');

      final candidateDb = File(p.join(pending.root.path, 'food_map.db'));
      final candidatePhotos = Directory(p.join(pending.root.path, 'photos'));

      // ① 先预复制到正式位置旁边。这一步失败时现役库、照片、.bak 都没动过。
      try {
        if (!await candidateDb.exists() || !await candidatePhotos.exists()) {
          throw const _DecodeAbort();
        }
        await copyRegularFile(candidateDb, stagingDb);
        await copyDirectoryContents(candidatePhotos, Directory(stagingPhotos));
      } catch (_) {
        await _deleteQuietly(File(stagingDb));
        await _deleteQuietly(Directory(stagingPhotos));
        throw const BackupException('导入没成，现有记录没动。');
      }

      var movedOldDb = false;
      var placedNewDb = false;
      var movedOldPhotos = false;
      var placedNewPhotos = false;
      var oldBakMoved = false;
      var newBakInstalled = false;

      try {
        // ② 落盘并关掉现役连接。
        if (_store.isOpen) {
          await _store.checkpoint();
          await _store.close();
        }

        // ③ 现役库复制成备份临时文件；已有的 .bak 先挪开，新 .bak 就位。
        await copyRegularFile(File(liveDb), bakTmp);
        if (await File(bakPath).exists()) {
          await File(bakPath).rename(bakPrev);
          oldBakMoved = true;
        }
        await File(bakTmp).rename(bakPath);
        newBakInstalled = true;

        // ④ 换照片目录。
        final livePhotosDir = Directory(livePhotos);
        if (await livePhotosDir.exists()) {
          await livePhotosDir.rename(oldPhotos);
          movedOldPhotos = true;
        }
        await Directory(stagingPhotos).rename(livePhotos);
        placedNewPhotos = true;

        // ⑤ 换库文件。旧库先挪走，现役路径的旧 WAL/SHM 残片清掉再放新库。
        await File(liveDb).rename(oldDb);
        movedOldDb = true;
        await _deleteSidecars(liveDb);
        await File(stagingDb).rename(liveDb);
        placedNewDb = true;

        // ⑥ 重开并核对：店数、菜数、照片数都得和预览一致。
        await _store.reopen();
        final shops = await _store.getShops();
        var dishTotal = 0;
        for (final shop in shops) {
          dishTotal += shop.dishes.length;
        }
        final photoFiles = await _countFiles(Directory(livePhotos));
        if (shops.length != preview.shopCount ||
            dishTotal != preview.dishCount ||
            photoFiles != preview.photoCount) {
          throw const _DecodeAbort();
        }
      } catch (_) {
        final rollbackOk = await _rollbackReplacement(
          liveDb: liveDb,
          livePhotos: livePhotos,
          stagingDb: stagingDb,
          stagingPhotos: stagingPhotos,
          bakPath: bakPath,
          bakTmp: bakTmp,
          bakPrev: bakPrev,
          oldDb: oldDb,
          oldPhotos: oldPhotos,
          movedOldDb: movedOldDb,
          placedNewDb: placedNewDb,
          movedOldPhotos: movedOldPhotos,
          placedNewPhotos: placedNewPhotos,
          oldBakMoved: oldBakMoved,
          newBakInstalled: newBakInstalled,
        );
        _pending = null;
        await _deleteQuietly(pending.root);
        if (rollbackOk) {
          throw const BackupException('替换没有成功，旧记录已退回去了。');
        }
        throw const BackupException(
          '替换没有成功，自动回退也没走完。先停手，别继续用这个应用；旧记录不一定回到了原位，别自己删改应用数据。',
        );
      }

      // ⑦ 成功后的清理：旧库实体、旧照片目录、上一份 .bak、暂存目录都不再需要。
      // 新的 `.bak`（本次替换前的现役库）保留。
      _pending = null;
      await _deleteQuietly(File(oldDb));
      await _deleteSidecars(oldDb);
      await _deleteQuietly(Directory(oldPhotos));
      await _deleteQuietly(Directory(stagingPhotos));
      await _deleteQuietly(File(stagingDb));
      await _deleteQuietly(File(bakTmp));
      if (oldBakMoved) await _deleteQuietly(File(bakPrev));
      await _deleteQuietly(pending.root);
    } finally {
      _mutating = false;
    }
  }

  Future<bool> _rollbackReplacement({
    required String liveDb,
    required String livePhotos,
    required String stagingDb,
    required String stagingPhotos,
    required String bakPath,
    required String bakTmp,
    required String bakPrev,
    required String oldDb,
    required String oldPhotos,
    required bool movedOldDb,
    required bool placedNewDb,
    required bool movedOldPhotos,
    required bool placedNewPhotos,
    required bool oldBakMoved,
    required bool newBakInstalled,
  }) async {
    var ok = true;
    Future<void> step(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {
        ok = false;
      }
    }

    // 先断开可能已经连到新库的连接。
    await step(() => _store.close());

    // 库：删掉已就位的新库及其残片，把挪走的旧库搬回原位。
    if (placedNewDb) {
      await step(() async {
        final f = File(liveDb);
        if (await f.exists()) await f.delete();
      });
    }
    if (placedNewDb || movedOldDb) {
      await step(() => _deleteSidecars(liveDb));
    }
    if (movedOldDb) {
      await step(() async {
        final old = File(oldDb);
        if (await old.exists()) await old.rename(liveDb);
      });
      // 搬回失败时退一步：用刚复制好的 `.bak`（替换前的现役库）补回原位。
      await step(() async {
        if (!await File(liveDb).exists() && await File(bakPath).exists()) {
          await copyRegularFile(File(bakPath), liveDb);
        }
      });
    }

    // 照片：删掉已就位的新照片目录，把旧照片目录搬回原位。
    if (placedNewPhotos) {
      await step(() async {
        final d = Directory(livePhotos);
        if (await d.exists()) await d.delete(recursive: true);
      });
    }
    if (movedOldPhotos) {
      await step(() async {
        final old = Directory(oldPhotos);
        if (await old.exists()) await old.rename(livePhotos);
      });
    }

    // .bak：撤掉新装上的，把原来的 .bak 搬回来。
    if (newBakInstalled) {
      await step(() async {
        final b = File(bakPath);
        if (await b.exists()) await b.delete();
      });
    }
    if (oldBakMoved) {
      await step(() async {
        final prev = File(bakPrev);
        if (await prev.exists()) await prev.rename(bakPath);
      });
    }

    // 暂存物清掉；挪走的旧库/旧照片若上面没能搬回则保留原地，不在这里删。
    await step(() => _deleteQuietly(File(stagingDb)));
    await step(() => _deleteQuietly(Directory(stagingPhotos)));
    await step(() => _deleteQuietly(File(bakTmp)));

    // 不管回退是否完全成功，都尝试把连接接回现役库路径。
    await step(() => _store.reopen());
    return ok;
  }

  // ---------------------------------------------------------------------------
  // 暂存清理
  // ---------------------------------------------------------------------------

  /// 丢弃暂存的候选包。[preview] 给了就只丢这一份，对不上就什么都不做。
  Future<void> discardImport([BackupPreview? preview]) async {
    if (_mutating) return;
    final pending = _pending;
    if (pending == null) return;
    if (preview != null && !identical(pending.preview, preview)) return;
    _pending = null;
    await _deleteQuietly(pending.root);
  }

  /// 页面销毁时的兜底清理；提交进行中不打断。
  Future<void> discardPendingImport() => discardImport();

  // ---------------------------------------------------------------------------
  // 小工具
  // ---------------------------------------------------------------------------

  Future<Directory> _createTempDir(String prefix) async {
    await _tempRoot.create(recursive: true);
    for (var attempt = 0; attempt < 8; attempt++) {
      final stamp = DateTime.now().microsecondsSinceEpoch;
      final salt = _random.nextInt(1 << 32).toRadixString(16).padLeft(8, '0');
      final dir = Directory(p.join(_tempRoot.path, '$prefix${stamp}_$salt'));
      if (await dir.exists()) continue;
      await dir.create(recursive: true);
      return dir;
    }
    throw StateError('cannot allocate a temp directory');
  }

  static Future<void> _deleteSidecars(String dbPath) async {
    for (final suffix in const <String>['-wal', '-shm', '-journal']) {
      await _deleteQuietly(File('$dbPath$suffix'));
    }
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) {
        await entity.delete(recursive: entity is Directory);
      }
    } catch (_) {}
  }

  static Future<void> _closeQuietly(Database db) async {
    try {
      await db.close();
    } catch (_) {}
  }

  static Future<int> _countFiles(Directory dir) async {
    var count = 0;
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File) count++;
    }
    return count;
  }

  static bool _isSafePhotoFileName(String name) {
    if (name.isEmpty || name == '.' || name == '..') return false;
    if (name.trim() != name) return false;
    if (name.contains('/') || name.contains('\\') || name.contains(':')) {
      return false;
    }
    for (final unit in name.codeUnits) {
      if (unit < 0x20 || unit == 0x7f) return false;
    }
    return true;
  }

  /// 库里的照片引用必须严格是 `photos/<安全文件名>`；返回文件名，不合规返回 null。
  static String? _photoRefFileName(String value) {
    if (!value.startsWith('photos/')) return null;
    final name = value.substring('photos/'.length);
    if (!_isSafePhotoFileName(name)) return null;
    return name;
  }

  static const String _msgIntegrity = '备份里的数据库校验没通过，现有记录没动。';
  static const String _msgDbUnreadable = '备份里的数据库读不了，现有记录没动。';
  static const String _msgFutureVersion = '这个备份来自更新的版本，这个版本的应用还打不开。';
  static const String _msgSchema = '备份里的数据库结构不对，现有记录没动。';
  static const String _msgForeignKey = '备份里的菜品记录挂不到店上，现有记录没动。';
  static const String _msgMissingPhoto = '备份里少了一张记录引用的照片，现有记录没动。';
  static const String _msgEmptyPhoto = '备份里有空的照片文件，现有记录没动。';
  static const String _msgExportMissingPhoto = '有照片文件找不到了，备份没做成；先把那张照片补回来。';
  static const String _msgExportEmptyPhoto = '有照片文件是空的，备份没做成；先把那张照片补回来。';

  static const Map<String, _ColumnSpec> _shopColumns = <String, _ColumnSpec>{
    'id': _ColumnSpec('INTEGER', pk: true),
    'name': _ColumnSpec('TEXT', notNull: true),
    'lat': _ColumnSpec('REAL'),
    'lng': _ColumnSpec('REAL'),
    'address': _ColumnSpec('TEXT'),
    'category': _ColumnSpec('TEXT'),
    'verdict': _ColumnSpec('INTEGER'),
    'note': _ColumnSpec('TEXT'),
    'table_photo_path': _ColumnSpec('TEXT'),
    'created_at': _ColumnSpec('INTEGER', notNull: true),
    'updated_at': _ColumnSpec('INTEGER', notNull: true),
  };

  static const Map<String, _ColumnSpec> _dishColumns = <String, _ColumnSpec>{
    'id': _ColumnSpec('INTEGER', pk: true),
    'shop_id': _ColumnSpec('INTEGER', notNull: true),
    'name': _ColumnSpec('TEXT', notNull: true),
    'verdict': _ColumnSpec('INTEGER'),
    'note': _ColumnSpec('TEXT'),
    'photo_path': _ColumnSpec('TEXT'),
    'created_at': _ColumnSpec('INTEGER', notNull: true),
  };

  static const Map<String, _ColumnSpec> _companionColumns =
      <String, _ColumnSpec>{
        'id': _ColumnSpec('INTEGER', pk: true),
        'shop_id': _ColumnSpec('INTEGER', notNull: true),
        'name': _ColumnSpec('TEXT', notNull: true),
        'created_at': _ColumnSpec('INTEGER', notNull: true),
      };
}

enum _EntryKind { database, photosDir, photo }

class _ColumnSpec {
  const _ColumnSpec(this.type, {this.notNull = false, this.pk = false});

  final String type;
  final bool notNull;
  final bool pk;
}

class _PendingImport {
  const _PendingImport({required this.root, required this.preview});

  final Directory root;
  final BackupPreview preview;
}

/// 解包阶段内部的“整包作废”信号，最终一律翻译成可读的 [BackupException]。
class _DecodeAbort implements Exception {
  const _DecodeAbort();
}
