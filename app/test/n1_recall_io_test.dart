// N1「回味」独立验收：只读零留痕、unlocked 不进备份、schema 保持 v3（B50–B52）。
// 只用真实实现跑在系统临时沙箱（BackupEnv）里：真实 sqflite、真实照片目录、
// 真实 SharedPreferences（测试内存盘）；全部数据为合成，结束即删沙箱，不碰真机与真实记录。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:food_map/app.dart';
import 'package:food_map/core/recall_unlock_store.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/db.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/screens/recall_page.dart';
import 'package:food_map/screens/xatie_preview_page.dart';
import 'package:food_map/xatie/xatie_fonts.dart';

import 'support/backup_fixtures.dart';

ValueKey<String> _k(String value) => ValueKey<String>(value);

// 仅在测试进程内存盘里的合成偏好：不是任何真实 Key，也不读真实 Key。
const String _prefProbeKey = 'ay_b50_probe_pref';
const String _prefProbeValue = 'ay-probe-value-7c1e-not-a-secret';

Uint8List _pngTable = Uint8List(0);
Uint8List _pngDish = Uint8List(0);

Future<Map<String, String>> _prefsSnapshot() async {
  final prefs = await SharedPreferences.getInstance();
  final keys = prefs.getKeys().toList()..sort();
  return <String, String>{
    for (final key in keys) key: '${prefs.get(key).runtimeType}:${prefs.get(key)}',
  };
}

Future<void> _letIoRun(
  WidgetTester tester, {
  int steps = 16,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < steps; i++) {
    await Future<void>.delayed(step);
    await tester.pump();
  }
}

Future<bool> _waitFor(
  WidgetTester tester,
  bool Function() condition, {
  int tries = 240,
  Duration step = const Duration(milliseconds: 25),
}) async {
  for (var i = 0; i < tries; i++) {
    if (condition()) return true;
    await Future<void>.delayed(step);
    await tester.pump();
  }
  return condition();
}

Future<bool> _waitForWidget(
  WidgetTester tester,
  Finder finder, {
  int tries = 240,
}) => _waitFor(tester, () => finder.evaluate().isNotEmpty, tries: tries);

String _shownShop(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_k('recall-shop-name'))).data!;

Future<void> _pumpApp(
  WidgetTester tester,
  BackupEnv env, {
  FakeBackupFileGateway? gateway,
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    FoodMapApp(
      store: env.rawStore,
      photoStore: env.photos,
      backupService: env.service,
      fileGateway: gateway ?? FakeBackupFileGateway(),
      recallUnlockStore: SharedPreferencesRecallUnlockStore(),
    ),
  );
  await _letIoRun(tester, steps: 12);
  await tester.pumpAndSettle(
    const Duration(milliseconds: 50),
    EnginePhase.sendSemanticsUpdate,
    const Duration(seconds: 20),
  );
  expect(tester.takeException(), isNull, reason: 'FoodMapApp 启动不应抛异常');
}

Future<void> _disposeEnv(BackupEnv env) async {
  if (!env.sandboxCleaned) await env.dispose();
}

void main() {
  // 真实图片解码（Image.memory）与席帖预览 prepare 依赖引擎侧异步，
  // 与 N1 其余验收文件同一做法：live 绑定走真实事件循环，不改生产代码。
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await XatieFonts.ensureLoaded();
    _pngTable = File('test/fixtures/xatie/valid_1080x1440.png').readAsBytesSync();
    _pngDish = File('test/fixtures/xatie/synth_dish_photo.png').readAsBytesSync();
  });

  group('N1 只读 · 备份 · schema（B50–B52）', () {
    testWidgets('B50 只读不留痕：真实库+真实照片+真实 SharedPreferences 下翻 20 次、看长文、留一帖后返回，库/照片/prefs/文档/临时目录全等', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SharedPreferencesRecallUnlockStore.key: true,
        _prefProbeKey: _prefProbeValue,
      });
      final env = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(env));
      try {
        final byName = <String, Shop>{};
        for (var i = 1; i <= 10; i++) {
          final tag = i.toString().padLeft(2, '0');
          final tableRef = await writePhoto(env, 'ay_b50_table_$tag.png', _pngTable);
          final dishRef = await writePhoto(env, 'ay_b50_dish_$tag.png', _pngDish);
          final note = List<String>.generate(
            14,
            (line) => '只读取样第$tag家第${line + 1}行：那天的汤面还冒着热气，窗外下着雨，桌上有一碟没吃完的小菜。',
          ).join('\n');
          final dishNote = List<String>.generate(
            8,
            (line) => '菜一笔记第$tag家第${line + 1}行：汤头厚，面有嚼劲，辣子香而不燥。',
          ).join('\n');
          final shop = Shop(
            name: '只读合成店$tag',
            lat: 30.0 + i * 0.001,
            lng: 120.0 + i * 0.001,
            address: '合成路$tag号',
            category: i.isEven ? '面馆' : '小馆',
            verdict: i % 4,
            note: note,
            tablePhotoPath: tableRef,
            companions: const <String>['同席甲', '同席乙'],
            dishes: <Dish>[
              Dish(id: i * 10 + 1, name: '合成菜一$tag', verdict: 1, note: dishNote, photoPath: dishRef),
              Dish(id: i * 10 + 2, name: '合成菜二$tag', verdict: 2),
            ],
            createdAt: DateTime(2026, 1, i, 12, 30).millisecondsSinceEpoch,
          );
          await env.rawStore.addShop(shop);
          byName[shop.name] = shop;
        }
        await env.rawStore.checkpoint();

        final dbSha0 = await fileDigestOrNull(env.liveDbPath);
        final raw0 = jsonEncode(await readRawTables(env.liveDbPath));
        final docs0 = jsonEncode(documentsManifest(env));
        final tmp0 = jsonEncode(treeManifest(env.tempRoot));
        final prefs0 = await _prefsSnapshot();
        expect(dbSha0, isNotNull);
        expect(prefs0[SharedPreferencesRecallUnlockStore.key], 'bool:true');
        expect(docs0, contains('ay_b50_table_10.png'));
        expect((jsonDecode(raw0) as Map)['shops'], hasLength(10));

        await _pumpApp(tester, env);

        await tester.tap(find.byKey(_k('nav-all')));
        await _letIoRun(tester, steps: 10);
        expect(
          await _waitForWidget(tester, find.byKey(_k('recall-entry-button'))),
          isTrue,
          reason: '已解锁时「全部」页应出现回味入口',
        );
        await tester.tap(find.byKey(_k('recall-entry-button')));
        await _letIoRun(tester, steps: 6);
        expect(
          await _waitForWidget(tester, find.byKey(_k('recall-shop-name'))),
          isTrue,
          reason: '回味页应翻出第一家',
        );
        expect(
          await _waitForWidget(tester, find.byKey(_k('recall-photo-table'))),
          isTrue,
          reason: '同席照应真实解码显示',
        );
        expect(
          await _waitForWidget(tester, find.byKey(_k('recall-photo-dish-0'))),
          isTrue,
          reason: '菜一照片应真实解码显示',
        );

        var previous = _shownShop(tester);
        expect(byName.containsKey(previous), isTrue, reason: '首张应来自合成库');
        final seen = <String>{previous};

        for (var round = 1; round <= 20; round++) {
          // 看长文：滚到正文中段再回到顶部，全程不应抛异常。
          await tester.drag(find.byKey(_k('recall-scroll')), const Offset(0, -420));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '第$round次翻页前滚动长文不应抛异常');
          await tester.drag(find.byKey(_k('recall-scroll')), const Offset(0, 420));
          await tester.pump();
          expect(tester.takeException(), isNull);

          await tester.tap(find.byKey(_k('recall-next-button')));
          await tester.pump();
          final changed = await _waitFor(tester, () {
            final finder = find.byKey(_k('recall-shop-name'));
            if (finder.evaluate().isEmpty) return false;
            return _shownShop(tester) != previous;
          });
          expect(changed, isTrue, reason: '第$round次点「再翻一个」后应换成另一家');

          final current = _shownShop(tester);
          expect(current, isNot(previous), reason: '相邻两张不得相同');
          final shop = byName[current];
          expect(shop, isNotNull, reason: '第$round次翻出的店应在 10 家合成店内：$current');
          expect(shop!.note, isNotNull);
          final noteWidget = tester.widget<Text>(find.byKey(_k('recall-shop-note')));
          expect(noteWidget.data, shop.note, reason: '第$round次翻到 $current，应显示这家自己的完整笔记');
          expect(
            await _waitForWidget(tester, find.byKey(_k('recall-photo-table'))),
            isTrue,
            reason: '第$round次翻到 $current 同席照应显示',
          );
          expect(
            await _waitForWidget(tester, find.byKey(_k('recall-photo-dish-0'))),
            isTrue,
            reason: '第$round次翻到 $current 菜一照片应显示',
          );
          expect(tester.takeException(), isNull, reason: '第$round次翻页不应抛异常');
          seen.add(current);
          previous = current;
        }
        expect(seen.length, greaterThan(1), reason: '20 次翻页应确实翻到过多家，而不是停在原地');

        // 留一帖：进真实默认渲染的席帖预览，不点存、不点发，返回后仍停在刚才那张。
        final beforePreview = _shownShop(tester);
        await tester.tap(find.byKey(_k('recall-xatie-button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(XatiePreviewPage), findsOneWidget, reason: '点留一帖应推入席帖预览');
        await tester.pumpAndSettle(
          const Duration(milliseconds: 50),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 30),
        );
        expect(tester.takeException(), isNull, reason: '席帖预览真实渲染不应抛异常');
        expect(
          find.byType(CircularProgressIndicator),
          findsNothing,
          reason: '预览应已结束加载（出图或产品自己的失败态），不挂在转圈',
        );
        await tester.pageBack();
        await _letIoRun(tester, steps: 8);
        expect(
          await _waitFor(tester, () => find.byType(XatiePreviewPage).evaluate().isEmpty),
          isTrue,
          reason: '从预览返回后预览页应离场',
        );
        await _letIoRun(tester, steps: 8);
        expect(find.byType(RecallPage), findsOneWidget, reason: '返回后仍留在回味页');
        expect(_shownShop(tester), beforePreview, reason: '返回后仍停在刚才那一张，不复位');
        expect(tester.takeException(), isNull);

        // 返回「全部」页。
        await tester.tap(find.byKey(_k('recall-back-button')));
        await _letIoRun(tester, steps: 6);
        expect(
          await _waitFor(tester, () => find.byType(RecallPage).evaluate().isEmpty),
          isTrue,
          reason: '点返回应离开回味页',
        );
        await _letIoRun(tester, steps: 4);
        expect(find.byKey(_k('recall-entry-button')), findsOneWidget, reason: '应回到「全部」页且入口仍在');

        // 卸掉整棵树，让所有图片/预览资源释放，再复核对账。
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        await env.rawStore.checkpoint();

        expect(await fileDigestOrNull(env.liveDbPath), dbSha0, reason: '主库文件字节零变化');
        expect(jsonEncode(await readRawTables(env.liveDbPath)), raw0, reason: '逐表全行零变化');
        expect(jsonEncode(documentsManifest(env)), docs0, reason: '文档目录（含 photos/）零增删改');
        expect(jsonEncode(treeManifest(env.tempRoot)), tmp0, reason: '不该产生任何临时文件');
        expect(await _prefsSnapshot(), prefs0, reason: 'prefs 全部键值原封不动（含 unlocked 与本进程合成探针）');

        await env.dispose();
        expect(env.sandboxCleaned, isTrue, reason: '合成沙箱应清干净');
      } finally {
        await _disposeEnv(env);
      }
    });

    test('B51 已解锁库真实导出：zip 只有库+photos，不含 unlocked/prefs；导入新机后数据复原且仍为 false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SharedPreferencesRecallUnlockStore.key: true,
        _prefProbeKey: _prefProbeValue,
      });
      final src = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(src));
      final dst = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(dst));
      try {
        expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isTrue, reason: '源机前提：已解锁');

        final expectedNames = <String>{'food_map.db'};
        for (var i = 1; i <= 10; i++) {
          final tag = i.toString().padLeft(2, '0');
          final tableName = 'ay_b51_table_$tag.png';
          final dishName = 'ay_b51_dish_$tag.png';
          final tableRef = await writePhoto(src, tableName, photoBytes('T', length: 240 + i));
          final dishRef = await writePhoto(src, dishName, photoBytes('D', length: 180 + i));
          expectedNames.add('photos/$tableName');
          expectedNames.add('photos/$dishName');
          await src.rawStore.addShop(
            Shop(
              name: '备份合成店$tag',
              lat: 31.0 + i * 0.001,
              lng: 121.0 + i * 0.001,
              address: '合成备份路$tag号',
              category: '面馆',
              verdict: i % 4,
              note: '备份合成笔记$tag',
              tablePhotoPath: tableRef,
              companions: <String>['同席甲$tag', '同席乙$tag'],
              dishes: <Dish>[
                Dish(id: i * 10 + 1, name: '备份合成菜$tag', verdict: 1, note: '菜笔记$tag', photoPath: dishRef),
              ],
              createdAt: DateTime(2026, 2, i, 19, 0).millisecondsSinceEpoch,
            ),
          );
        }
        await src.rawStore.checkpoint();
        final srcRaw = jsonEncode(await readRawTables(src.liveDbPath));
        final srcDocs = documentsManifest(src);
        final srcPrefs = await _prefsSnapshot();
        expect(srcPrefs[SharedPreferencesRecallUnlockStore.key], 'bool:true');
        expect((jsonDecode(srcRaw) as Map)['shops'], hasLength(10));
        expect((jsonDecode(srcRaw) as Map)['shop_companions'], hasLength(20));

        final zipPath = await src.service.createExportArchive();
        final archive = readArchiveFile(zipPath);
        final names = archiveEntryNames(archive);
        expect(names.toSet(), expectedNames, reason: '条目只能是库与 photos 下照片，逐项对齐');
        expect(names.length, expectedNames.length, reason: '不得有重名条目');
        final entries = archiveEntryBytes(archive);

        // 解包后的每个条目逐字节扫：不得夹带解锁标志、prefs 键或本进程合成偏好探针。
        for (final entry in entries.entries) {
          final text = latin1.decode(entry.value, allowInvalid: true).toLowerCase();
          final lowerName = entry.key.toLowerCase();
          for (final marker in <String>[
            'recall_unlocked',
            'unlocked',
            'recall',
            'shared_preferences',
            _prefProbeKey.toLowerCase(),
            _prefProbeValue.toLowerCase(),
          ]) {
            expect(lowerName.contains(marker), isFalse, reason: '条目名不得含 $marker：${entry.key}');
            expect(text.contains(marker), isFalse, reason: '条目 ${entry.key} 内容不得含 $marker');
          }
        }

        // 解出库，独立只读连接核对结构与全行。
        final extracted = File('${src.scratch.path}${Platform.pathSeparator}extracted_b51.db');
        await extracted.writeAsBytes(entries['food_map.db']!, flush: true);
        final zipRaw = jsonEncode(await readRawTables(extracted.path));
        expect(zipRaw, srcRaw, reason: '备份里的库逐表全行应与源库一致');
        final db = await databaseFactoryFfi.openDatabase(
          extracted.path,
          options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
        );
        try {
          final objects = await db.rawQuery(
            "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name",
          );
          final tables = objects.where((r) => r['type'] == 'table').map((r) => r['name']).toList();
          final indexes = objects.where((r) => r['type'] == 'index').map((r) => r['name']).toList();
          expect(tables, <String>['dishes', 'shop_companions', 'shops'], reason: '库表恰为 v3 原有三张');
          expect(indexes, <String>['idx_dishes_shop_id', 'idx_shop_companions_shop_id', 'idx_shops_lat_lng']);
          final marker = RegExp('unlock|recall|pref', caseSensitive: false);
          for (final row in objects) {
            expect(marker.hasMatch(row['name'] as String), isFalse, reason: '对象名不得含解锁/回味/prefs：${row['name']}');
            expect(marker.hasMatch((row['sql'] as String?) ?? ''), isFalse, reason: '定义不得含解锁/回味/prefs：${row['name']}');
          }
          for (final table in tables) {
            final cols = await db.rawQuery('PRAGMA table_info($table)');
            for (final col in cols) {
              expect(marker.hasMatch(col['name'] as String), isFalse, reason: '$table 不得有解锁相关列：${col['name']}');
            }
          }
        } finally {
          await db.close();
        }
        expect(zipRaw.contains('unlocked'), isFalse);

        // 新机：空 prefs，走真实 stageImport → commitImport。
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final dstPrefsBefore = await _prefsSnapshot();
        expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isFalse);
        final preview = await dst.service.stageImport(zipPath);
        expect(preview.shopCount, 10);
        expect(preview.photoCount, 20);
        expect(await _prefsSnapshot(), dstPrefsBefore, reason: 'stage 阶段不得写 prefs');
        await dst.service.commitImport(preview);
        expect(await _prefsSnapshot(), dstPrefsBefore, reason: '导入服务层不得写任何 prefs（静默置位是 UI 层的事）');
        expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isFalse, reason: '新机 prefs 里没有 unlocked，读回默认 false');
        expect(jsonEncode(await readRawTables(dst.liveDbPath)), srcRaw, reason: '新机库逐表全行等于源库');
        expect(jsonEncode(documentsManifest(dst)), jsonEncode(srcDocs), reason: '新机照片清单与哈希等于源机');

        await BackupService.discardExportZip(zipPath);
        expect(File(zipPath).existsSync(), isFalse, reason: '临时导出包应清掉');
      } finally {
        await _disposeEnv(src);
        await _disposeEnv(dst);
        expect(src.sandboxCleaned, isTrue);
        expect(dst.sandboxCleaned, isTrue);
      }
    });

    test('B51 不足 10 家且源机已解锁：导出再导入新机，数据复原、unlocked 仍为 false', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        SharedPreferencesRecallUnlockStore.key: true,
      });
      final src = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(src));
      final dst = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(dst));
      try {
        expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isTrue);
        final ref1 = await writePhoto(src, 'ay_b51_small_01.png', photoBytes('S', length: 200));
        for (var i = 1; i <= 3; i++) {
          await src.rawStore.addShop(
            Shop(
              name: '三家合成店$i',
              verdict: i,
              note: '三家合成笔记$i',
              tablePhotoPath: i == 1 ? ref1 : null,
              dishes: <Dish>[Dish(id: i, name: '三家合成菜$i')],
              createdAt: DateTime(2026, 3, i).millisecondsSinceEpoch,
            ),
          );
        }
        await src.rawStore.checkpoint();
        final srcRaw = jsonEncode(await readRawTables(src.liveDbPath));
        final zipPath = await src.service.createExportArchive();
        final names = archiveEntryNames(readArchiveFile(zipPath)).toSet();
        expect(names, <String>{'food_map.db', 'photos/ay_b51_small_01.png'});

        SharedPreferences.setMockInitialValues(<String, Object>{});
        final preview = await dst.service.stageImport(zipPath);
        expect(preview.shopCount, 3);
        expect(preview.photoCount, 1);
        await dst.service.commitImport(preview);
        expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isFalse, reason: '服务层不会替新机置 true');
        expect((await _prefsSnapshot()).containsKey(SharedPreferencesRecallUnlockStore.key), isFalse);
        expect(jsonEncode(await readRawTables(dst.liveDbPath)), srcRaw);
        expect(documentsManifest(dst).keys.where((k) => k.endsWith('ay_b51_small_01.png')), hasLength(1));
        await BackupService.discardExportZip(zipPath);
      } finally {
        await _disposeEnv(src);
        await _disposeEnv(dst);
        expect(src.sandboxCleaned, isTrue);
        expect(dst.sandboxCleaned, isTrue);
      }
    });

    test('B52 schema 保持 v3：新建库 user_version=3、三表三索引定义与 v0.5.0 原样一致、无解锁相关表列', () async {
      expect(AppDatabase.schemaVersion, 3, reason: '生产常量 schemaVersion 应为 3');
      final env = await BackupEnv.create();
      addTearDown(() async => _disposeEnv(env));
      try {
        final db = await databaseFactoryFfi.openDatabase(
          env.liveDbPath,
          options: OpenDatabaseOptions(singleInstance: false, readOnly: true),
        );
        try {
          final version = await db.rawQuery('PRAGMA user_version');
          expect(version.first.values.first, 3, reason: 'PRAGMA user_version 应仍为 3');

          final objects = await db.rawQuery(
            "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name",
          );
          final tables = objects.where((r) => r['type'] == 'table').map((r) => r['name'] as String).toList();
          final indexes = objects.where((r) => r['type'] == 'index').map((r) => r['name'] as String).toList();
          expect(tables, <String>['dishes', 'shop_companions', 'shops'], reason: '表集合与 v0.5.0 相同，无新表');
          expect(indexes, <String>['idx_dishes_shop_id', 'idx_shop_companions_shop_id', 'idx_shops_lat_lng'], reason: '索引集合与 v0.5.0 相同');

          // v0.5.0 tag 的 lib/data/db.dart 与当前文件哈希一致（报告附录），以下为其建库 SQL 归一化后的逐字快照。
          String norm(Object? sql) => (sql as String).replaceAll(RegExp(r'\s+'), ' ').trim();
          final byName = <String, String>{
            for (final row in objects) row['name'] as String: norm(row['sql']),
          };
          expect(
            byName['shops'],
            'CREATE TABLE shops ( id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, lat REAL, lng REAL, address TEXT, category TEXT, verdict INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3), note TEXT, table_photo_path TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL )',
          );
          expect(
            byName['dishes'],
            'CREATE TABLE dishes ( id INTEGER PRIMARY KEY AUTOINCREMENT, shop_id INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE, name TEXT NOT NULL, verdict INTEGER CHECK (verdict IS NULL OR verdict BETWEEN 0 AND 3), note TEXT, photo_path TEXT, created_at INTEGER NOT NULL )',
          );
          expect(
            byName['shop_companions'],
            'CREATE TABLE shop_companions ( id INTEGER PRIMARY KEY AUTOINCREMENT, shop_id INTEGER NOT NULL REFERENCES shops(id) ON DELETE CASCADE, name TEXT NOT NULL, created_at INTEGER NOT NULL )',
          );
          expect(byName['idx_shops_lat_lng'], 'CREATE INDEX idx_shops_lat_lng ON shops(lat, lng)');
          expect(byName['idx_dishes_shop_id'], 'CREATE INDEX idx_dishes_shop_id ON dishes(shop_id)');
          expect(byName['idx_shop_companions_shop_id'], 'CREATE INDEX idx_shop_companions_shop_id ON shop_companions(shop_id)');

          final expectedColumns = <String, List<String>>{
            'shops': <String>['id', 'name', 'lat', 'lng', 'address', 'category', 'verdict', 'note', 'table_photo_path', 'created_at', 'updated_at'],
            'dishes': <String>['id', 'shop_id', 'name', 'verdict', 'note', 'photo_path', 'created_at'],
            'shop_companions': <String>['id', 'shop_id', 'name', 'created_at'],
          };
          final marker = RegExp('unlock|recall|pref', caseSensitive: false);
          for (final table in tables) {
            final cols = await db.rawQuery('PRAGMA table_info($table)');
            final names = cols.map((c) => c['name'] as String).toList();
            expect(names, expectedColumns[table], reason: '$table 列集合与顺序应与 v0.5.0 完全一致');
            for (final name in names) {
              expect(marker.hasMatch(name), isFalse, reason: '$table 不应有解锁相关列：$name');
            }
          }
          for (final row in objects) {
            expect(marker.hasMatch(row['name'] as String), isFalse);
            expect(marker.hasMatch((row['sql'] as String?) ?? ''), isFalse);
          }
        } finally {
          await db.close();
        }
      } finally {
        await _disposeEnv(env);
        expect(env.sandboxCleaned, isTrue);
      }
    });
  });
}
