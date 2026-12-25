import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// 本地 SQLite：建库、版本迁移、外键开关都在这里。
abstract final class AppDatabase {
  static const String dbFileName = 'food_map.db';
  static const int schemaVersion = 3;

  static Future<Database> open({String? path, DatabaseFactory? factory}) async {
    final resolvedFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? p.join(await resolvedFactory.getDatabasesPath(), dbFileName);
    return resolvedFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: _configure,
        onCreate: createSchema,
        onUpgrade: upgradeSchema,
      ),
    );
  }

  static Future<void> _configure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  static Future<void> createSchema(Database db, int version) async {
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
    await db.execute('CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)');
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
    await db.execute('CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)');
    // v3：一家店可以记下「那天和谁」，一人一行，删店时随店一起走。
    await db.execute('''
      CREATE TABLE shop_companions (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
        name       TEXT    NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)',
    );
  }

  /// 每次加表结构都在这里按版本递增迁移，不重建用户的库。
  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    // v1 是首版；v2 给每家店补一张选填的同席照；v3 记下「那天和谁」。
    // 两步都只加东西，旧记录一条不动。
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE shops ADD COLUMN table_photo_path TEXT');
    }
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE shop_companions (
          id         INTEGER PRIMARY KEY AUTOINCREMENT,
          shop_id    INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE,
          name       TEXT    NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)',
      );
    }
  }
}
