// N1「回味」独立验收：解锁状态机、弹窗、入口、Settings 导入状态联动。
// 只用合成内存库、替身存储与临时内存 SharedPreferences；不碰真机与真实记录。
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_map/app.dart';
import 'package:food_map/core/recall_unlock_store.dart';
import 'package:food_map/data/backup_file_gateway.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/screens/recall_page.dart';

import 'support/fakes.dart';

ValueKey<String> _k(String value) => ValueKey<String>(value);
const _dialogKey = ValueKey<String>('recall-unlock-dialog');
const _entryKey = ValueKey<String>('recall-entry-button');

List<Shop> _shops(
  int count, {
  bool oneNamedMian = false,
  int startId = 1,
}) => <Shop>[
  for (var i = 0; i < count; i++)
    Shop(
      id: startId + i,
      name: oneNamedMian && i == 0 ? '合成面馆${startId + i}' : '合成店${startId + i}',
      category: i.isEven ? '面馆' : '小馆',
      verdict: i % 4,
      dishes: <Dish>[
        Dish(id: (startId + i) * 10, name: '合成菜${startId + i}'),
      ],
    ),
];

class _RecordingUnlockStore extends MemoryRecallUnlockStore {
  _RecordingUnlockStore({
    super.unlocked,
    this.failWrites = 0,
    this.throwOnWrite = false,
  });

  int writes = 0;
  int failWrites;
  bool throwOnWrite;
  Completer<bool>? gate;
  final List<bool> values = <bool>[];

  @override
  Future<bool> writeUnlocked(bool value) async {
    writes++;
    values.add(value);
    final g = gate;
    if (g != null) await g.future;
    if (throwOnWrite) throw StateError('synthetic unlock write failure');
    if (failWrites > 0) {
      failWrites--;
      return false;
    }
    return super.writeUnlocked(value);
  }
}

class _FakeGateway implements BackupFileGateway {
  _FakeGateway(this.pickResult);
  final String? pickResult;
  int pickCalls = 0;
  int saveCalls = 0;

  @override
  Future<String?> pickBackupZip() async {
    pickCalls++;
    return pickResult;
  }

  @override
  Future<bool> saveBackupZip({
    required String sourcePath,
    required String suggestedName,
  }) async {
    saveCalls++;
    return false;
  }
}

class _ImportService implements BackupService {
  _ImportService(this.target, this.batches);

  final MemoryShopStore target;
  final List<List<Shop>> batches;
  BackupPreview preview = const BackupPreview(
    shopCount: 0,
    dishCount: 0,
    photoCount: 0,
  );
  Object? stageError;
  Object? commitError;
  int stageCalls = 0;
  int commitCalls = 0;
  int discardCalls = 0;
  int importCalls = 0;

  @override
  Future<String> createExportArchive() async => 'unused.zip';

  @override
  Future<BackupPreview> stageImport(String zipPath) async {
    stageCalls++;
    final error = stageError;
    if (error != null) throw error;
    final batch = batches.isEmpty ? <Shop>[] : batches.first;
    preview = BackupPreview(
      shopCount: batch.length,
      dishCount: batch.fold<int>(0, (sum, shop) => sum + shop.dishes.length),
      photoCount: 0,
    );
    return preview;
  }

  @override
  Future<void> commitImport(BackupPreview preview) async {
    commitCalls++;
    importCalls++;
    final error = commitError;
    if (error != null) throw error;
    final batch = batches.isEmpty ? <Shop>[] : batches.removeAt(0);
    target.shops
      ..clear()
      ..addAll(batch);
  }

  @override
  Future<void> discardImport([BackupPreview? preview]) async {
    discardCalls++;
  }

  @override
  Future<void> discardPendingImport() async {
    discardCalls++;
  }
}

Future<void> _pump(
  WidgetTester tester,
  MemoryShopStore store, {
  RecallUnlockStore? unlock,
  BackupService? backup,
  BackupFileGateway? gateway,
}) async {
  await tester.binding.setSurfaceSize(const Size(900, 1500));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    FoodMapApp(
      store: store,
      recallUnlockStore: unlock,
      backupService: backup,
      fileGateway: gateway,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _goAll(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('nav-all')));
  await tester.pumpAndSettle();
}

Future<void> _goMap(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('nav-map')));
  await tester.pumpAndSettle();
}

Future<void> _createShop(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(_k('nav-add')));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(_k('shop-name-field')), name);
  await tester.enterText(find.byKey(_k('dish-name-field-0')), '合成菜');
  await tester.tap(find.byKey(_k('save-shop-button')));
  await tester.pumpAndSettle();
}

Future<void> _pullRefresh(WidgetTester tester) async {
  await tester.drag(find.byKey(_k('all-shops-scroll')), const Offset(0, 320));
  await tester.pumpAndSettle();
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('open-settings')));
  await tester.pumpAndSettle();
  expect(find.text('设置'), findsOneWidget);
}

/// 导入进行中按钮上会转圈，pumpAndSettle 永远等不到静止；按帧推进。
Future<void> _pumpFrames(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

Future<void> _tapImport(WidgetTester tester) async {
  await tester.tap(find.byKey(_k('settings-import-backup')));
  await _pumpFrames(tester);
}

Future<void> _confirmImport(WidgetTester tester) async {
  await _tapImport(tester);
  expect(find.byKey(_k('import-confirm-button')), findsOneWidget);
  await tester.tap(find.byKey(_k('import-confirm-button')));
  await _pumpFrames(tester);
  await tester.pumpAndSettle();
}

/// 列表是 sliver，滚下去后页头可能不在树里；核对页头前先回到顶部。
Future<void> _scrollAllToTop(WidgetTester tester) async {
  final scrollable = tester.state<ScrollableState>(
    find
        .descendant(
          of: find.byKey(_k('all-shops-scroll')),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  scrollable.position.jumpTo(0);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('N1 解锁状态机 B01–B15', () {
    testWidgets('B01 八→九：不写、不弹、无入口，只有「记下了。」', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(8));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      await _createShop(tester, '第九家');

      expect(store.shops, hasLength(9));
      expect(unlock.unlocked, isFalse);
      expect(unlock.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.byKey(_entryKey), findsNothing);
      expect(find.text('记下了。'), findsOneWidget);
    });

    testWidgets('B02/B05/B22 九→十：先落盘后弹，定稿文案逐字，背景已 10 家且入口已在', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore()..gate = Completer<bool>();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      expect(unlock.writes, 0);

      await _createShop(tester, '第十家');
      // 写请求已发出且被闸住：此时不能弹、不能假装已解锁。
      expect(store.shops, hasLength(10));
      expect(unlock.writes, 1);
      expect(unlock.values, <bool>[true]);
      expect(unlock.unlocked, isFalse);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.byKey(_entryKey), findsNothing);

      unlock.gate!.complete(true);
      await tester.pumpAndSettle();
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 1);
      expect(find.byKey(_dialogKey), findsOneWidget);
      expect(find.byKey(_entryKey), findsOneWidget);

      final texts = tester
          .widgetList<Text>(
            find.descendant(of: find.byKey(_dialogKey), matching: find.byType(Text)),
          )
          .map((Text text) => text.data)
          .toList();
      expect(texts, <String?>[
        '回味，开了',
        '攒满十家，吃过的那些顿，就能回头翻了。',
        '以后想翻，去「全部」页右上角，点「回味」。',
        '知道了',
        '去翻翻',
      ]);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('我的馋单'), findsOneWidget);
      expect(find.text('吃过的 10 家店，都收在这儿。'), findsOneWidget);
    });

    testWidgets('B03 计数按全量而非筛选后的可见数；清空搜索入口在', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9, oneNamedMian: true));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      await tester.enterText(find.byKey(_k('shop-search-field')), '面');
      await tester.pumpAndSettle();
      expect(find.byKey(_k('shop-card-1')), findsOneWidget);
      expect(find.byKey(_k('shop-card-2')), findsNothing);

      await _createShop(tester, '第十家不带关键字');
      expect(store.shops, hasLength(10));
      expect(unlock.unlocked, isTrue);
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-unlock-know')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_k('clear-search-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.text('吃过的 10 家店，都收在这儿。'), findsOneWidget);
    });

    testWidgets('B04 地图页新建第 10 家也弹；知道了留在地图，切全部入口在且不二次弹', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      expect(find.text('地图还没配 Key'), findsOneWidget);

      await _createShop(tester, '地图页第十家');
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-unlock-know')));
      await tester.pumpAndSettle();
      expect(find.text('地图还没配 Key'), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);

      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(unlock.writes, 1);
    });

    testWidgets('B06 弹窗恰一次：知道了、切 tab、下拉刷新、编辑、第 11 家、同 prefs 重建', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      await _createShop(tester, '第十家');
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-unlock-know')));
      await tester.pumpAndSettle();
      expect(find.byKey(_dialogKey), findsNothing);

      await _goMap(tester);
      await _goAll(tester);
      await _pullRefresh(tester);
      expect(find.byKey(_dialogKey), findsNothing);

      await tester.ensureVisible(find.byKey(_k('edit-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('edit-shop-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_k('shop-name-field')), '合成店1改');
      await tester.tap(find.byKey(_k('save-shop-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(_dialogKey), findsNothing);
      expect(unlock.unlocked, isTrue);

      await _createShop(tester, '第十一家');
      expect(find.byKey(_dialogKey), findsNothing);
      expect(store.shops, hasLength(11));
      expect(unlock.writes, 1);

      // 丢弃整棵树，用同一个持久值模拟杀进程重建。
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pump(tester, store, unlock: MemoryRecallUnlockStore(unlocked: true));
      expect(find.byKey(_dialogKey), findsNothing);
      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);
    });

    testWidgets('B07 三路关闭：知道了 / 系统返回 / 去翻翻进回味再退一层', (tester) async {
      for (final route in <String>['know', 'back', 'go']) {
        final unlock = _RecordingUnlockStore();
        final store = MemoryShopStore(_shops(9));
        await _pump(tester, store, unlock: unlock);
        await _goAll(tester);
        await _createShop(tester, '第十家-$route');
        expect(find.byKey(_dialogKey), findsOneWidget);

        if (route == 'know') {
          await tester.tap(find.byKey(_k('recall-unlock-know')));
          await tester.pumpAndSettle();
          expect(find.text('我的馋单'), findsOneWidget);
        } else if (route == 'back') {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.text('我的馋单'), findsOneWidget);
        } else {
          await tester.tap(find.byKey(_k('recall-unlock-go')));
          await tester.pumpAndSettle();
          expect(find.byType(RecallPage), findsOneWidget);
          expect(find.byKey(_dialogKey), findsNothing);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(RecallPage), findsNothing);
          expect(find.text('我的馋单'), findsOneWidget);
        }
        expect(find.byKey(_dialogKey), findsNothing);
        expect(unlock.unlocked, isTrue);
        expect(unlock.writes, 1);
        expect(find.text('吃过的 10 家店，都收在这儿。'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('B08 写失败（返 false / 抛错）不弹不置位；恢复后静默置位不弹', (tester) async {
      for (final throwMode in <bool>[false, true]) {
        final unlock = _RecordingUnlockStore(
          failWrites: throwMode ? 0 : 1,
          throwOnWrite: throwMode,
        );
        final store = MemoryShopStore(_shops(9));
        await _pump(tester, store, unlock: unlock);
        await _goAll(tester);
        await _createShop(tester, '第十家-${throwMode ? 'throw' : 'false'}');
        expect(store.shops, hasLength(10));
        expect(find.byKey(_dialogKey), findsNothing);
        expect(unlock.unlocked, isFalse);
        expect(find.byKey(_entryKey), findsNothing);
        expect(unlock.writes, 1);

        unlock.throwOnWrite = false;
        unlock.failWrites = 0;
        await _pullRefresh(tester);
        expect(unlock.unlocked, isTrue);
        expect(find.byKey(_dialogKey), findsNothing);
        expect(find.byKey(_entryKey), findsOneWidget);
        expect(unlock.writes, 2);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('B09 编辑保存、取消新建、保存失败、删除：9 家时都不解锁、不弹', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);

      // 编辑保存成功
      await tester.ensureVisible(find.byKey(_k('edit-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('edit-shop-1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(_k('shop-name-field')), '合成店1已改');
      await tester.tap(find.byKey(_k('save-shop-button')));
      await tester.pumpAndSettle();
      expect(find.text('改好了。'), findsOneWidget);
      expect(unlock.unlocked, isFalse);
      expect(find.byKey(_dialogKey), findsNothing);

      // 新建后直接返回
      await tester.tap(find.byKey(_k('nav-add')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(store.shops, hasLength(9));

      // 新建保存失败：替换 store.addShop 抛错
      final failing = _FailAddStore(_shops(9));
      final unlock2 = _RecordingUnlockStore();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      await _pump(tester, failing, unlock: unlock2);
      await _goAll(tester);
      await _createShop(tester, '存不上的第十家');
      expect(failing.shops, hasLength(9));
      expect(find.textContaining('没存上'), findsOneWidget);
      expect(unlock2.unlocked, isFalse);
      expect(unlock2.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);

      // 删除成功
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(_k('delete-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('delete-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('confirm-delete-button')));
      await tester.pumpAndSettle();
      expect(failing.shops, hasLength(8));
      expect(unlock2.unlocked, isFalse);
      expect(find.byKey(_dialogKey), findsNothing);
    });

    testWidgets('B10 已解锁删至 9、1、0：一直 true 不弹；空库入口仍在且可点见空态', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore(unlocked: true);
      final store = MemoryShopStore(_shops(10));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);

      for (var remaining = 9; remaining >= 1; remaining--) {
        final id = 10 - remaining + 1;
        await tester.ensureVisible(find.byKey(_k('delete-shop-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_k('delete-shop-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_k('confirm-delete-button')));
        await tester.pumpAndSettle();
        expect(store.shops, hasLength(remaining));
        expect(unlock.unlocked, isTrue);
        expect(find.byKey(_dialogKey), findsNothing);
        if (remaining == 9 || remaining == 1) {
          await _scrollAllToTop(tester);
          expect(find.byKey(_entryKey), findsOneWidget);
        }
      }

      // 删最后一家：列表会切到空态，入口仍在页头。
      expect(store.shops.map((Shop shop) => shop.id), <int>[1]);
      await _scrollAllToTop(tester);
      await tester.ensureVisible(find.byKey(_k('delete-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('delete-shop-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_k('confirm-delete-button')));
      await tester.pumpAndSettle();
      expect(store.shops, isEmpty);
      expect(unlock.unlocked, isTrue);
      expect(find.byKey(_dialogKey), findsNothing);
      await _scrollAllToTop(tester);
      expect(find.byKey(_entryKey), findsOneWidget);

      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_k('recall-empty-state')), findsOneWidget);
    });

    testWidgets('B11/B12 老库 12 家冷启动即静默写 true，无弹窗，只有全部页出现入口', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(12));
      await _pump(tester, store, unlock: unlock);
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 1);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.byKey(_entryKey), findsNothing);
      expect(find.text('地图还没配 Key'), findsOneWidget);

      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);
    });

    testWidgets('B12 非新建路径：库 10 家 false，通过下拉刷新静默置位，不弹', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      expect(unlock.unlocked, isFalse);
      // 页面外数据源涨到 10（模拟别处写入后下拉刷新触发的全量重载）。
      store.shops.addAll(_shops(1, startId: 10));
      await _pullRefresh(tester);
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 1);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.byKey(_entryKey), findsOneWidget);
    });

    testWidgets('B13 旧用户恰好 9 家不提前解锁；B14 空库零占位零提示', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      expect(unlock.unlocked, isFalse);
      expect(unlock.writes, 0);
      expect(find.byKey(_entryKey), findsNothing);
      expect(find.text('回味'), findsNothing);
      expect(find.byTooltip('回味'), findsNothing);
      expect(find.byKey(_dialogKey), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      final unlock0 = _RecordingUnlockStore();
      final empty = MemoryShopStore();
      await _pump(tester, empty, unlock: unlock0);
      await _goAll(tester);
      expect(unlock0.unlocked, isFalse);
      expect(unlock0.writes, 0);
      expect(find.byKey(_entryKey), findsNothing);
      expect(find.text('回味'), findsNothing);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.text('还没记下第一口馋'), findsOneWidget);
      expect(find.text('吃过的 0 家店，都收在这儿。'), findsNothing);
    });

    testWidgets('B15 真实 SharedPreferences：bool true、跨树重建仍解锁、不重弹', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isFalse);

      final unlock = SharedPreferencesRecallUnlockStore();
      final store = MemoryShopStore(_shops(9));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      await _createShop(tester, '第十家');
      expect(find.byKey(_dialogKey), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-unlock-know')));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('recall_unlocked_v1'), isA<bool>());
      expect(prefs.get('recall_unlocked_v1'), isTrue);

      // 丢弃整棵树与存储对象，重新 new 一个真实实现再读。
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(await SharedPreferencesRecallUnlockStore().readUnlocked(), isTrue);

      await _pump(
        tester,
        store,
        unlock: SharedPreferencesRecallUnlockStore(),
      );
      expect(find.byKey(_dialogKey), findsNothing);
      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);
    });
  });

  group('N1 导入联动 B16–B21 与入口 B25–B29', () {
    testWidgets('B16 导入 10 家成功：静默置位，提示不变，不弹；返回列表和回味池都是 10 家', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore();
      final backup = _ImportService(store, <List<Shop>>[_shops(10)]);
      final gateway = _FakeGateway('synthetic://backup10.zip');
      await _pump(
        tester,
        store,
        unlock: unlock,
        backup: backup,
        gateway: gateway,
      );
      await _goAll(tester);
      await _openSettings(tester);
      await _confirmImport(tester);

      expect(backup.stageCalls, 1);
      expect(backup.commitCalls, 1);
      expect(store.shops, hasLength(10));
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 1);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.text('导入好了，现在是包里的记录。'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.text('吃过的 10 家店，都收在这儿。'), findsOneWidget);

      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      final page = tester.widget<RecallPage>(find.byType(RecallPage));
      expect(page.store, same(store));
      expect((await page.store.getShops()), hasLength(10));
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);
    });

    testWidgets('B17 导入少于 10 家：9→3 与 0→9 都保持 false、无入口、不弹', (tester) async {
      for (final start in <int>[9, 0]) {
        final unlock = _RecordingUnlockStore();
        final store = MemoryShopStore(_shops(start));
        final batch = _shops(start == 9 ? 3 : 9, startId: 100);
        final backup = _ImportService(store, <List<Shop>>[batch]);
        final gateway = _FakeGateway('synthetic://small.zip');
        await _pump(
          tester,
          store,
          unlock: unlock,
          backup: backup,
          gateway: gateway,
        );
        await _goAll(tester);
        await _openSettings(tester);
        await _confirmImport(tester);
        expect(store.shops, hasLength(batch.length));
        expect(unlock.unlocked, isFalse);
        expect(unlock.writes, 0);
        expect(find.byKey(_dialogKey), findsNothing);
        expect(find.text('导入好了，现在是包里的记录。'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(_entryKey), findsNothing);
        expect(find.byKey(_dialogKey), findsNothing);
        expect(find.text('吃过的 ${batch.length} 家店，都收在这儿。'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('B18 已 true：先导入 2 家再导入 15 家都保持 true、不弹，回味池跟着库走', (
      tester,
    ) async {
      final unlock = _RecordingUnlockStore(unlocked: true);
      final store = MemoryShopStore(_shops(10));
      final two = _shops(2, startId: 200);
      final fifteen = _shops(15, startId: 300);
      final backup = _ImportService(store, <List<Shop>>[two, fifteen]);
      final gateway = _FakeGateway('synthetic://two.zip');
      await _pump(
        tester,
        store,
        unlock: unlock,
        backup: backup,
        gateway: gateway,
      );
      await _goAll(tester);
      await _openSettings(tester);
      await _confirmImport(tester);
      expect(store.shops, hasLength(2));
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsOneWidget);
      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      final firstPage = tester.widget<RecallPage>(find.byType(RecallPage));
      expect(await firstPage.store.getShops(), hasLength(2));
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-back-button')));
      await tester.pumpAndSettle();

      await _openSettings(tester);
      await _confirmImport(tester);
      expect(store.shops, hasLength(15));
      expect(unlock.unlocked, isTrue);
      expect(unlock.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsOneWidget);
      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      final secondPage = tester.widget<RecallPage>(find.byType(RecallPage));
      expect(await secondPage.store.getShops(), hasLength(15));
    });

    testWidgets('B19 选文件阶段取消：无导入、无状态变化', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      final backup = _ImportService(store, <List<Shop>>[]);
      final gateway = _FakeGateway(null);
      await _pump(
        tester,
        store,
        unlock: unlock,
        backup: backup,
        gateway: gateway,
      );
      await _goAll(tester);
      await _openSettings(tester);
      await tester.tap(find.byKey(_k('settings-import-backup')));
      await tester.pumpAndSettle();
      expect(gateway.pickCalls, 1);
      expect(backup.stageCalls, 0);
      expect(store.shops, hasLength(9));
      expect(unlock.unlocked, isFalse);
      expect(unlock.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);
      expect(find.text('导入好了，现在是包里的记录。'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsNothing);
    });

    testWidgets('B20 确认框取消：preview 被丢弃，库仍 9、false、无入口不弹', (tester) async {
      final unlock = _RecordingUnlockStore();
      final store = MemoryShopStore(_shops(9));
      final backup = _ImportService(store, <List<Shop>>[_shops(12)]);
      final gateway = _FakeGateway('synthetic://twelve.zip');
      await _pump(
        tester,
        store,
        unlock: unlock,
        backup: backup,
        gateway: gateway,
      );
      await _goAll(tester);
      await _openSettings(tester);
      await _tapImport(tester);
      expect(find.text('用这个备份包覆盖？'), findsOneWidget);
      expect(find.text('将导入 12 家店、12 道菜、0 张照片。'), findsOneWidget);
      await tester.tap(find.byKey(_k('import-cancel-button')));
      await _pumpFrames(tester);
      await tester.pumpAndSettle();
      expect(backup.stageCalls, 1);
      expect(backup.commitCalls, 0);
      expect(backup.discardCalls, 1);
      expect(store.shops, hasLength(9));
      expect(unlock.unlocked, isFalse);
      expect(unlock.writes, 0);
      expect(find.byKey(_dialogKey), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(_entryKey), findsNothing);
    });

    testWidgets('B21 两路失败：stage 失败 / commit 失败；false 保持 false，true 保持 true 且不弹', (
      tester,
    ) async {
      // ① false + 9：stage 抛 BackupException
      {
        final unlock = _RecordingUnlockStore();
        final store = MemoryShopStore(_shops(9));
        final backup = _ImportService(store, <List<Shop>>[_shops(12)])
          ..stageError = const BackupException('这个包读不了。');
        await _pump(
          tester,
          store,
          unlock: unlock,
          backup: backup,
          gateway: _FakeGateway('synthetic://broken.zip'),
        );
        await _goAll(tester);
        await _openSettings(tester);
        await _tapImport(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(_k('import-confirm-button')), findsNothing);
        expect(backup.commitCalls, 0);
        expect(unlock.unlocked, isFalse);
        expect(find.text('这个包读不了。'), findsOneWidget);
        expect(find.byKey(_dialogKey), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(_entryKey), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }

      // ② false + 9：commit 抛错，目标库未替换
      {
        final unlock = _RecordingUnlockStore();
        final store = MemoryShopStore(_shops(9));
        final backup = _ImportService(store, <List<Shop>>[_shops(12)])
          ..commitError = StateError('synthetic commit failure');
        await _pump(
          tester,
          store,
          unlock: unlock,
          backup: backup,
          gateway: _FakeGateway('synthetic://commit-fail.zip'),
        );
        await _goAll(tester);
        await _openSettings(tester);
        await _confirmImport(tester);
        expect(backup.commitCalls, 1);
        expect(store.shops, hasLength(9));
        expect(unlock.unlocked, isFalse);
        expect(unlock.writes, 0);
        expect(find.byKey(_dialogKey), findsNothing);
        expect(find.text('导入没成，现有记录没动。'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(_entryKey), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }

      // ③ true：同样两路失败保持不变
      for (final stageBroken in <bool>[true, false]) {
        final unlock = _RecordingUnlockStore(unlocked: true);
        final store = MemoryShopStore(_shops(10));
        final backup = _ImportService(store, <List<Shop>>[_shops(12)]);
        if (stageBroken) {
          backup.stageError = const BackupException('这个包读不了。');
        } else {
          backup.commitError = StateError('synthetic commit failure');
        }
        await _pump(
          tester,
          store,
          unlock: unlock,
          backup: backup,
          gateway: _FakeGateway('synthetic://fail-true.zip'),
        );
        await _goAll(tester);
        await _openSettings(tester);
        if (stageBroken) {
          await _tapImport(tester);
          await tester.pumpAndSettle();
        } else {
          await _confirmImport(tester);
        }
        expect(store.shops, hasLength(10));
        expect(unlock.unlocked, isTrue);
        expect(find.byKey(_dialogKey), findsNothing);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byKey(_entryKey), findsOneWidget);
        expect(find.byKey(_dialogKey), findsNothing);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('B25/B27/B28 入口印章位置、底栏仍三项、筛选 1/0 家与唯一可点', (tester) async {
      final unlock = _RecordingUnlockStore(unlocked: true);
      final store = MemoryShopStore(_shops(10, oneNamedMian: true));
      await _pump(
        tester,
        store,
        unlock: unlock,
        backup: _ImportService(store, <List<Shop>>[]),
        gateway: _FakeGateway(null),
      );
      // 未解锁前先看底栏：仍只有三项。
      expect(find.byKey(_k('nav-map')), findsOneWidget);
      expect(find.byKey(_k('nav-add')), findsOneWidget);
      expect(find.byKey(_k('nav-all')), findsOneWidget);
      expect(find.text('回味'), findsNothing);

      await _goAll(tester);
      expect(find.byKey(_entryKey), findsOneWidget);
      expect(find.byKey(_k('open-settings')), findsOneWidget);
      final titleRect = tester.getRect(find.text('我的馋单'));
      final entryRect = tester.getRect(find.byKey(_entryKey));
      final gearRect = tester.getRect(find.byKey(_k('open-settings')));
      expect(entryRect.left, greaterThan(titleRect.left));
      expect(entryRect.center.dy, closeTo(gearRect.center.dy, 2));
      expect(entryRect.right, lessThanOrEqualTo(gearRect.left + 0.5));
      expect(find.byKey(_entryKey).evaluate().length, 1);

      // 筛选到 1 家，入口仍在且唯一。
      await tester.enterText(find.byKey(_k('shop-search-field')), '合成面馆');
      await tester.pumpAndSettle();
      expect(find.byKey(_k('shop-card-1')), findsOneWidget);
      expect(find.byKey(_k('shop-card-2')), findsNothing);
      expect(find.byKey(_entryKey), findsOneWidget);

      // 筛选到 0 家，入口仍在且可点进回味页。
      await tester.enterText(find.byKey(_k('shop-search-field')), '绝对不存在的关键字');
      await tester.pumpAndSettle();
      expect(find.byKey(_k('clear-filters-button')), findsOneWidget);
      expect(find.byKey(_entryKey), findsOneWidget);
      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      expect(find.byType(RecallPage), findsOneWidget);
      expect(find.byKey(_k('recall-shop-name')), findsOneWidget);
    });

    testWidgets('B29 设关键字筛选进入回味再返回一层：条件与结果保留', (tester) async {
      final unlock = _RecordingUnlockStore(unlocked: true);
      final store = MemoryShopStore(_shops(10, oneNamedMian: true));
      await _pump(tester, store, unlock: unlock);
      await _goAll(tester);
      await tester.enterText(find.byKey(_k('shop-search-field')), '面');
      await tester.pumpAndSettle();
      expect(find.byKey(_k('shop-card-1')), findsOneWidget);
      expect(find.byKey(_k('shop-card-2')), findsNothing);

      await tester.tap(find.byKey(_entryKey));
      await tester.pumpAndSettle();
      expect(find.byType(RecallPage), findsOneWidget);
      await tester.tap(find.byKey(_k('recall-back-button')));
      await tester.pumpAndSettle();
      expect(find.byType(RecallPage), findsNothing);
      expect(find.text('我的馋单'), findsOneWidget);
      final field = tester.widget<TextField>(find.byKey(_k('shop-search-field')));
      expect(field.controller?.text, '面');
      expect(find.byKey(_k('shop-card-1')), findsOneWidget);
      expect(find.byKey(_k('shop-card-2')), findsNothing);
      expect(find.byKey(_entryKey), findsOneWidget);
    });
  });
}

class _FailAddStore extends MemoryShopStore {
  _FailAddStore(super.initial);

  @override
  Future<int> addShop(Shop shop) async {
    throw StateError('synthetic addShop failure');
  }
}
