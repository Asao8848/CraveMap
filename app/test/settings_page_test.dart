import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:food_map/core/amap_key_store.dart';
import 'package:food_map/core/map_consent_store.dart';
import 'package:food_map/core/theme.dart';
import 'package:food_map/data/backup_file_gateway.dart';
import 'package:food_map/data/backup_service.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/onboarding_gate.dart';
import 'package:food_map/screens/settings_page.dart';

import 'support/backup_fixtures.dart';
import 'support/fakes.dart';

const ValueKey<String> _keyField = ValueKey<String>('settings-amap-key-field');
const ValueKey<String> _keySave = ValueKey<String>('settings-amap-key-save');
const ValueKey<String> _keyVisibility = ValueKey<String>(
  'settings-key-visibility',
);
const ValueKey<String> _exportButton = ValueKey<String>(
  'settings-export-backup',
);
const ValueKey<String> _importButton = ValueKey<String>(
  'settings-import-backup',
);
const ValueKey<String> _confirmButton = ValueKey<String>('import-confirm-button');
const ValueKey<String> _cancelButton = ValueKey<String>('import-cancel-button');

const String _msgEmptyKey = '还差一把 Key，填上才能开吃。';
const String _msgBadKey = '这把 Key 的形状不对：应是 32 位字母或数字，再核对一下。';
const String _msgKeySaveFailed = '没能存到本机，再点一次试试。';
const String _msgKeySaved = '换好了，地图会用新的 Key。';
const String _msgImportFailed = '导入没成，现有记录没动。';

/// 内存文件网关：不碰真实文件系统，避免 widget fake-async 里卡在磁盘 I/O。
class _MemoryFileGateway implements BackupFileGateway {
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
    final gate = saveGate;
    if (gate != null) await gate.future;
    final error = saveError;
    if (error != null) throw error;
    if (saveQueue.isEmpty) return false;
    return saveQueue.removeAt(0);
  }
}

/// 只记录调用、可阻塞/注入失败的备份服务替身。
///
/// 导出路径故意不用 `crave_backup_export_` 前缀，让页面 finally 里静态的
/// `discardExportZip` 不做真实文件操作；真实清理行为由 D1 单测覆盖。
class _RecordingBackupService implements BackupService {
  String exportPath = p.join(
    Directory.systemTemp.path,
    'crave_verify_fake_parent',
    'fake-export.zip',
  );
  BackupPreview preview = const BackupPreview(
    shopCount: 2,
    dishCount: 3,
    photoCount: 1,
  );

  Completer<void>? exportGate;
  Completer<void>? stageGate;
  Completer<void>? commitGate;
  Completer<void>? discardGate;

  Object? exportError;
  Object? stageError;
  Object? commitError;
  Object? discardError;

  int createCalls = 0;
  int stageCalls = 0;
  int commitCalls = 0;
  int discardCalls = 0;
  int discardPendingCalls = 0;
  final List<String> stagedPaths = <String>[];
  final List<BackupPreview> committed = <BackupPreview>[];
  final List<BackupPreview?> discarded = <BackupPreview?>[];

  @override
  Future<String> createExportArchive() async {
    createCalls++;
    final gate = exportGate;
    if (gate != null) await gate.future;
    final error = exportError;
    if (error != null) throw error;
    return exportPath;
  }

  @override
  Future<BackupPreview> stageImport(String zipPath) async {
    stageCalls++;
    stagedPaths.add(zipPath);
    final gate = stageGate;
    if (gate != null) await gate.future;
    final error = stageError;
    if (error != null) throw error;
    return preview;
  }

  @override
  Future<void> commitImport(BackupPreview preview) async {
    commitCalls++;
    committed.add(preview);
    final gate = commitGate;
    if (gate != null) await gate.future;
    final error = commitError;
    if (error != null) throw error;
  }

  @override
  Future<void> discardImport([BackupPreview? preview]) async {
    discardCalls++;
    discarded.add(preview);
    final gate = discardGate;
    if (gate != null) await gate.future;
    final error = discardError;
    if (error != null) throw error;
  }

  @override
  Future<void> discardPendingImport() async {
    discardPendingCalls++;
  }
}

/// 能数出写入次数的内存店铺库，用来证明换 Key 不写店铺记录。
class _SpyShopStore extends MemoryShopStore {
  _SpyShopStore([super.initial]);

  int addCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;

  @override
  Future<int> addShop(Shop shop) {
    addCalls++;
    return super.addShop(shop);
  }

  @override
  Future<void> updateShop(Shop shop) {
    updateCalls++;
    return super.updateShop(shop);
  }

  @override
  Future<void> deleteShop(int id) {
    deleteCalls++;
    return super.deleteShop(id);
  }
}

class _GateHarness {
  _GateHarness({
    required this.keyStore,
    required this.store,
    required this.providers,
    required this.createdKeys,
    required this.service,
    required this.gateway,
  });

  final AmapKeyStore keyStore;
  final _SpyShopStore store;
  final List<FakeMapProvider> providers;
  final List<String> createdKeys;
  final _RecordingBackupService service;
  final _MemoryFileGateway gateway;
}

Future<void> _useTallSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(900, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Widget _wrapSettings(Widget page) => MaterialApp(
  theme: buildWarmTheme(),
  home: page,
);

Future<void> _pumpSettings(
  WidgetTester tester, {
  BackupService? service,
  BackupFileGateway? gateway,
  Future<void> Function(String key)? onChangeKey,
  VoidCallback? onRestored,
}) async {
  await _useTallSurface(tester);
  await tester.pumpWidget(
    _wrapSettings(
      SettingsPage(
        backupService: service,
        fileGateway: gateway,
        onChangeKey: onChangeKey,
        onRestored: onRestored,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<_GateHarness> _pumpGateApp(
  WidgetTester tester, {
  required AmapKeyStore keyStore,
  _RecordingBackupService? service,
  _MemoryFileGateway? gateway,
}) async {
  await _useTallSurface(tester);
  final store = _SpyShopStore(<Shop>[
    const Shop(
      id: 1,
      name: '合成验收店',
      lat: 31.2304,
      lng: 121.4737,
      address: '测试路 1 号',
      category: '小吃',
      verdict: 3,
      note: '只用于界面测试的合成记录',
      dishes: <Dish>[
        Dish(id: 1, name: '合成验收菜', verdict: 2, note: '好吃'),
      ],
    ),
  ]);
  final providers = <FakeMapProvider>[];
  final createdKeys = <String>[];
  final svc = service ?? _RecordingBackupService();
  final gw = gateway ?? _MemoryFileGateway();
  await tester.pumpWidget(
    AmapOnboardingGate(
      store: store,
      keyStore: keyStore,
      createMapProvider: (String key) {
        createdKeys.add(key);
        final provider = FakeMapProvider();
        providers.add(provider);
        return provider;
      },
      consentStore: MemoryMapConsentStore(true),
      backupService: svc,
      fileGateway: gw,
    ),
  );
  await tester.pumpAndSettle();
  return _GateHarness(
    keyStore: keyStore,
    store: store,
    providers: providers,
    createdKeys: createdKeys,
    service: svc,
    gateway: gw,
  );
}

Future<void> _openSettingsFromHome(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('nav-all')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey<String>('open-settings')));
  await tester.pumpAndSettle();
  expect(find.text('设置'), findsOneWidget);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('D2 设置页：高德 Key 表单', () {
    testWidgets('D2-01/02 入口卡片与形状校验：空、短、长、非十六进制、中间空白都不保存', (
      tester,
    ) async {
      final calls = <String>[];
      await _pumpSettings(
        tester,
        onChangeKey: (String key) async {
          calls.add(key);
        },
      );

      expect(find.text('设置'), findsOneWidget);
      expect(find.text('高德地图 Key'), findsOneWidget);
      expect(find.text('备份和换机'), findsNothing);
      TextField field() => tester.widget<TextField>(find.byKey(_keyField));
      expect(field().obscureText, isTrue);

      await tester.tap(find.byKey(_keyVisibility));
      await tester.pump();
      expect(field().obscureText, isFalse);
      await tester.tap(find.byKey(_keyVisibility));
      await tester.pump();
      expect(field().obscureText, isTrue);

      await tester.tap(find.byKey(_keySave));
      await tester.pump();
      expect(calls, isEmpty);
      expect(find.text(_msgEmptyKey), findsOneWidget);

      final badInputs = <String>[
        '12345',
        'a' * 31,
        'a' * 33,
        'z' * 32,
        '${'a' * 16} ${'b' * 15}',
        '0123456789abcdef0123456789abcde中',
      ];
      for (final bad in badInputs) {
        await tester.enterText(find.byKey(_keyField), bad);
        await tester.pump();
        expect(find.text(_msgEmptyKey), findsNothing);
        await tester.tap(find.byKey(_keySave));
        await tester.pump();
        expect(calls, isEmpty, reason: '形状不对的输入不得交给保存回调');
        expect(find.text(_msgBadKey), findsOneWidget);
      }
    });

    testWidgets('D2-03/06 前后空白 trim 后提交；保存中禁用表单与重复点击，成功清空输入并提示', (
      tester,
    ) async {
      final calls = <String>[];
      final gate = Completer<void>();
      await _pumpSettings(
        tester,
        onChangeKey: (String key) async {
          calls.add(key);
          await gate.future;
        },
      );

      await tester.enterText(find.byKey(_keyField), '  $syntheticKeyA  ');
      await tester.tap(find.byKey(_keySave));
      await tester.pump();

      expect(calls, <String>[syntheticKeyA]);
      expect(find.text('正在保存…'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(_keyField)).enabled, isFalse);
      expect(tester.widget<FilledButton>(find.byKey(_keySave)).onPressed, isNull);
      expect(
        tester.widget<IconButton>(find.byKey(_keyVisibility)).onPressed,
        isNull,
      );

      await tester.tap(find.byKey(_keySave));
      await tester.pump();
      expect(calls.length, 1);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(_msgKeySaved), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(_keyField)).controller!.text,
        isEmpty,
      );
      expect(tester.widget<TextField>(find.byKey(_keyField)).enabled, isTrue);
      expect(
        tester.widget<FilledButton>(find.byKey(_keySave)).onPressed,
        isNotNull,
      );
    });

    testWidgets('D2-08 保存失败保留输入、不报成功；再点重试成功', (tester) async {
      var failOnce = true;
      final calls = <String>[];
      await _pumpSettings(
        tester,
        onChangeKey: (String key) async {
          calls.add(key);
          if (failOnce) {
            failOnce = false;
            throw StateError('injected save failure');
          }
        },
      );

      await tester.enterText(find.byKey(_keyField), syntheticKeyB);
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();
      expect(calls, <String>[syntheticKeyB]);
      expect(find.text(_msgKeySaveFailed), findsOneWidget);
      expect(find.text(_msgKeySaved), findsNothing);
      expect(find.textContaining('injected save failure'), findsNothing);
      expect(
        tester.widget<TextField>(find.byKey(_keyField)).controller!.text,
        syntheticKeyB,
      );
      expect(
        tester.widget<FilledButton>(find.byKey(_keySave)).onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();
      expect(calls, <String>[syntheticKeyB, syntheticKeyB]);
      expect(find.text(_msgKeySaved), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byKey(_keyField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('D2-10 校验失败、保存成功与保存失败路径都不把完整或片段 Key 写进日志', (
      tester,
    ) async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = original);

      var failOnce = true;
      await _pumpSettings(
        tester,
        onChangeKey: (String key) async {
          if (failOnce) {
            failOnce = false;
            throw StateError('injected save failure');
          }
        },
      );

      await tester.tap(find.byKey(_keySave));
      await tester.pump();
      await tester.enterText(
        find.byKey(_keyField),
        '${syntheticKeyA.substring(0, 8)}坏',
      );
      await tester.tap(find.byKey(_keySave));
      await tester.pump();
      await tester.enterText(find.byKey(_keyField), syntheticKeyB);
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();
      expect(find.text(_msgKeySaveFailed), findsOneWidget);
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();
      expect(find.text(_msgKeySaved), findsOneWidget);

      final joined = logs.join('\n');
      for (final key in <String>[syntheticKeyA, syntheticKeyB]) {
        expect(joined.contains(key), isFalse);
        expect(joined.contains(key.substring(0, 8)), isFalse);
        expect(joined.contains(key.substring(24)), isFalse);
      }
    });

    testWidgets('卡片按配置显示；Key 卡不显示时只显示备份卡，全无时给空态', (tester) async {
      final service = _RecordingBackupService();
      final gateway = _MemoryFileGateway();
      await _pumpSettings(tester);
      expect(find.text('这里暂时没有可以改的设置。'), findsOneWidget);
      expect(find.text('高德地图 Key'), findsNothing);
      expect(find.text('备份和换机'), findsNothing);

      await tester.pumpWidget(
        _wrapSettings(SettingsPage(backupService: service)),
      );
      await tester.pumpAndSettle();
      expect(find.text('这里暂时没有可以改的设置。'), findsOneWidget);
      expect(find.text('备份和换机'), findsNothing);

      await tester.pumpWidget(
        _wrapSettings(SettingsPage(fileGateway: gateway)),
      );
      await tester.pumpAndSettle();
      expect(find.text('这里暂时没有可以改的设置。'), findsOneWidget);
      expect(find.text('备份和换机'), findsNothing);

      await tester.pumpWidget(
        _wrapSettings(
          SettingsPage(
            backupService: service,
            fileGateway: gateway,
            onChangeKey: (String key) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('高德地图 Key'), findsOneWidget);
      expect(find.text('备份和换机'), findsOneWidget);
      expect(find.text('这里暂时没有可以改的设置。'), findsNothing);
    });
  });

  group('D2 应用内换 Key：集成与存储', () {
    test('D2-03/04/09 真实偏好只写 amap_android_key_v1，trim 并原样保留大小写，其它偏好不动', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'amap_android_key_v1': syntheticKeyA,
        'amap_privacy_consent_v1': true,
        'last_location_lat_v1': 31.2304,
      });
      final lowerB = syntheticKeyB.toLowerCase();
      final store = SharedPreferencesAmapKeyStore();
      expect(await store.readKey(), syntheticKeyA);

      await store.saveKey('  $lowerB \n');
      expect(await store.readKey(), lowerB);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('amap_android_key_v1'), lowerB);
      expect(prefs.getBool('amap_privacy_consent_v1'), isTrue);
      expect(prefs.getDouble('last_location_lat_v1'), 31.2304);
      final keys = prefs.getKeys().toList()..sort();
      expect(
        keys,
        <String>[
          'amap_android_key_v1',
          'amap_privacy_consent_v1',
          'last_location_lat_v1',
        ]..sort(),
      );
    });

    test('D2-05 换 Key 前后真实数据库、照片、备份文件与整沙箱文件清单均不变', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'amap_android_key_v1': syntheticKeyA,
        'amap_privacy_consent_v1': true,
        'last_location_lat_v1': 31.2304,
      });
      final env = await BackupEnv.create();
      try {
        final dishPhoto = await writePhoto(
          env,
          'dish_key_unchanged.jpg',
          photoBytes('key-unchanged', length: 160),
        );
        final tablePhoto = await writePhoto(
          env,
          'table_key_unchanged.jpg',
          photoBytes('table-unchanged', length: 200),
        );
        await writeDocumentFile(env, 'keep_me.txt', <int>[1, 2, 3, 4]);
        final id = await env.store.addShop(
          Shop(
            name: '换 Key 不动的店',
            lat: 31.2304,
            lng: 121.4737,
            address: '测试路 2 号',
            category: '小吃',
            verdict: 3,
            note: '合成测试记录',
            tablePhotoPath: tablePhoto,
            dishes: <Dish>[
              Dish(
                name: '换 Key 不动的菜',
                verdict: 2,
                note: '合成测试菜',
                photoPath: dishPhoto,
              ),
            ],
          ),
        );
        expect(id, isPositive);

        final rawBefore = await rawLiveFingerprint(env);
        final liveBefore = await liveFingerprint(env);
        final dbDirBefore = dbDirManifest(env);
        final docsBefore = documentsManifest(env);
        expect(await bakDigest(env), isNull);

        await SharedPreferencesAmapKeyStore().saveKey(
          '  ${syntheticKeyB.toLowerCase()}  ',
        );

        expect(
          await SharedPreferencesAmapKeyStore().readKey(),
          syntheticKeyB.toLowerCase(),
        );
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('amap_privacy_consent_v1'), isTrue);
        expect(prefs.getDouble('last_location_lat_v1'), 31.2304);

        expect(await rawLiveFingerprint(env), rawBefore);
        expect(await liveFingerprint(env), liveBefore);
        expect(dbDirManifest(env), dbDirBefore);
        expect(documentsManifest(env), docsBefore);
        expect(await bakDigest(env), isNull);
        final shops = await env.store.getShops();
        expect(shops.length, 1);
        expect(shops.single.name, '换 Key 不动的店');
        expect(shops.single.tablePhotoPath, tablePhoto);
        expect(shops.single.dishes.single.photoPath, dishPhoto);
      } finally {
        await env.dispose();
      }
      expect(env.sandboxCleaned, isTrue);
    });

    test('D2-09/10 源码核对：Key 存储只写私有偏好，Key 相关界面与存储不写日志', () {
      final keyStoreSource = File('lib/core/amap_key_store.dart')
          .readAsStringSync();
      expect(keyStoreSource, contains("'amap_android_key_v1'"));
      expect(keyStoreSource, contains('SharedPreferences.getInstance'));
      expect(keyStoreSource.contains('dart:io'), isFalse);

      final logCall = RegExp(
        r'(?<![\w.])(?:print|debugPrint)\s*\(|developer\.log\s*\(',
      );
      for (final path in <String>[
        'lib/core/amap_key_store.dart',
        'lib/screens/settings_page.dart',
        'lib/screens/onboarding_page.dart',
        'lib/onboarding_gate.dart',
      ]) {
        final source = File(path).readAsStringSync();
        expect(
          logCall.hasMatch(source),
          isFalse,
          reason: '$path 不应包含 print/debugPrint/developer.log',
        );
      }
    });

    testWidgets('D2-01/04/05/06 从主界面进设置换 Key：只写新 Key，新 provider 重建并接管地图，记录与其它偏好不动', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'amap_android_key_v1': syntheticKeyA,
        'amap_privacy_consent_v1': true,
        'last_location_lat_v1': 31.2304,
      });
      final keys = SharedPreferencesAmapKeyStore();
      final h = await _pumpGateApp(tester, keyStore: keys);
      expect(h.createdKeys, <String>[syntheticKeyA]);
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      final first = h.providers.first;
      final firstPrepareCalls = first.prepareCalls;
      final shopsBefore = h.store.snapshot.map(shopToJson).toList();

      await _openSettingsFromHome(tester);
      expect(find.text('高德地图 Key'), findsOneWidget);
      expect(find.text('备份和换机'), findsOneWidget);
      await tester.enterText(find.byKey(_keyField), '  $syntheticKeyB  ');
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();

      expect(find.text(_msgKeySaved), findsOneWidget);
      expect(await keys.readKey(), syntheticKeyB);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('amap_privacy_consent_v1'), isTrue);
      expect(prefs.getDouble('last_location_lat_v1'), 31.2304);
      expect(h.createdKeys, <String>[syntheticKeyA, syntheticKeyB]);
      expect(h.store.addCalls, 0);
      expect(h.store.updateCalls, 0);
      expect(h.store.deleteCalls, 0);
      expect(h.store.snapshot.map(shopToJson).toList(), shopsBefore);
      expect(find.text('馋有回甘　席有余人'), findsNothing);

      await tester.pageBack();
      await tester.pumpAndSettle();
      // 刚才是从「全部」页进的设置；返回后仍在「全部」，切回地图看新 provider。
      await tester.tap(find.byKey(const ValueKey<String>('nav-map')));
      await tester.pumpAndSettle();
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      expect(h.providers[1].prepareCalls, greaterThanOrEqualTo(1));
      expect(h.providers[1].buildMapCalls, greaterThanOrEqualTo(1));
      expect(first.prepareCalls, firstPrepareCalls);
    });

    testWidgets('D2-07 进入换 Key 表单后返回：旧 Key 不变、不建新 provider、不报成功', (
      tester,
    ) async {
      final keys = FlakyKeyStore(syntheticKeyA);
      final h = await _pumpGateApp(tester, keyStore: keys);
      await _openSettingsFromHome(tester);

      await tester.enterText(find.byKey(_keyField), syntheticKeyB);
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(keys.value, syntheticKeyA);
      expect(keys.saveCalls, 0);
      expect(h.createdKeys, <String>[syntheticKeyA]);
      expect(find.text(_msgKeySaved), findsNothing);
      await tester.tap(find.byKey(const ValueKey<String>('nav-map')));
      await tester.pumpAndSettle();
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      expect(h.providers.first.prepareCalls, greaterThanOrEqualTo(1));
    });

    testWidgets('D2-08 保存失败时旧 Key 保留，新 provider 不激活，界面留在原地报错', (
      tester,
    ) async {
      final keys = FlakyKeyStore(syntheticKeyA)..failNextSaves = 1;
      final h = await _pumpGateApp(tester, keyStore: keys);
      await _openSettingsFromHome(tester);

      await tester.enterText(find.byKey(_keyField), syntheticKeyB);
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();

      expect(keys.value, syntheticKeyA);
      expect(keys.saveCalls, 1);
      expect(keys.savedValues, isEmpty);
      expect(find.text(_msgKeySaveFailed), findsOneWidget);
      expect(find.text(_msgKeySaved), findsNothing);
      expect(h.createdKeys, <String>[syntheticKeyA, syntheticKeyB]);
      expect(h.providers[0].prepareCalls, greaterThanOrEqualTo(1));
      expect(h.providers[1].prepareCalls, 0);
      expect(h.providers[1].buildMapCalls, 0);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('nav-map')));
      await tester.pumpAndSettle();
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      expect(h.providers[0].prepareCalls, greaterThanOrEqualTo(1));
      expect(h.providers[1].prepareCalls, 0);
    });

    testWidgets('D2-06/11 重填与旧 Key 相同的值也保存并重建 provider', (tester) async {
      final keys = FlakyKeyStore(syntheticKeyA);
      final h = await _pumpGateApp(tester, keyStore: keys);
      await _openSettingsFromHome(tester);

      await tester.enterText(find.byKey(_keyField), syntheticKeyA);
      await tester.tap(find.byKey(_keySave));
      await tester.pumpAndSettle();

      expect(keys.saveCalls, 1);
      expect(keys.savedValues, <String>[syntheticKeyA]);
      expect(keys.value, syntheticKeyA);
      expect(h.createdKeys, <String>[syntheticKeyA, syntheticKeyA]);
      expect(find.text(_msgKeySaved), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('nav-map')));
      await tester.pumpAndSettle();
      expect(find.text('今天，馋哪一口？'), findsOneWidget);
      expect(h.providers[1].prepareCalls, greaterThanOrEqualTo(1));
      expect(h.providers[1].buildMapCalls, greaterThanOrEqualTo(1));
    });
  });

  group('设置页：备份导出与导入 UI', () {
    testWidgets('D1-E09 导出中显示打包中并禁用两个按钮；保存成功给提示并带上建议文件名', (
      tester,
    ) async {
      final service = _RecordingBackupService()
        ..exportGate = Completer<void>();
      final gateway = _MemoryFileGateway()..saveQueue.add(true);
      await _pumpSettings(tester, service: service, gateway: gateway);

      expect(find.text('备份和换机'), findsOneWidget);
      await tester.tap(find.byKey(_exportButton));
      await tester.pump();
      expect(service.createCalls, 1);
      expect(find.text('正在打包…'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(_exportButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byKey(_importButton)).onPressed,
        isNull,
      );

      await tester.tap(find.byKey(_importButton));
      await tester.tap(find.byKey(_exportButton));
      await tester.pump();
      expect(gateway.pickCalls, 0);
      expect(service.createCalls, 1);

      service.exportGate!.complete();
      await tester.pumpAndSettle();
      expect(gateway.saveCalls, 1);
      expect(gateway.lastSourcePath, service.exportPath);
      expect(
        RegExp(r'^馋-备份-\d{8}-\d{4}\.zip$').hasMatch(gateway.lastSuggestedName!),
        isTrue,
      );
      expect(find.text('备份存好了，收好这个文件。'), findsOneWidget);
      expect(find.text('正在打包…'), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byKey(_exportButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('D1-E09 保存面板返回取消：提示没保存，不报导出成功', (tester) async {
      final service = _RecordingBackupService();
      final gateway = _MemoryFileGateway()..saveQueue.add(false);
      await _pumpSettings(tester, service: service, gateway: gateway);

      await tester.tap(find.byKey(_exportButton));
      await tester.pumpAndSettle();
      expect(service.createCalls, 1);
      expect(gateway.saveCalls, 1);
      expect(find.text('没保存，备份没导出。'), findsOneWidget);
      expect(find.text('备份存好了，收好这个文件。'), findsNothing);
    });

    testWidgets('导出失败：可读错误原文直出，未知异常用兜底文案且不露异常原文', (
      tester,
    ) async {
      final readable = _RecordingBackupService()
        ..exportError = const BackupException('导出位置不可用，换一个位置。');
      await _pumpSettings(
        tester,
        service: readable,
        gateway: _MemoryFileGateway(),
      );
      await tester.tap(find.byKey(_exportButton));
      await tester.pumpAndSettle();
      expect(find.text('导出位置不可用，换一个位置。'), findsOneWidget);
      expect(find.text('备份存好了，收好这个文件。'), findsNothing);

      final unknownService = _RecordingBackupService()
        ..exportError = StateError('internal secret detail');
      final unknownGateway = _MemoryFileGateway();
      await tester.pumpWidget(
        _wrapSettings(
          SettingsPage(
            backupService: unknownService,
            fileGateway: unknownGateway,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_exportButton));
      await tester.pumpAndSettle();
      expect(find.text('备份没打成，原记录没动。再试一次。'), findsOneWidget);
      expect(find.textContaining('internal secret detail'), findsNothing);
      expect(unknownGateway.saveCalls, 0);
    });

    testWidgets('D1-P01/P04 导入先预览准确数量；点遮罩不关闭；确认后才 commit 并通知刷新', (
      tester,
    ) async {
      final service = _RecordingBackupService()
        ..preview = const BackupPreview(
          shopCount: 2,
          dishCount: 5,
          photoCount: 3,
        )
        ..stageGate = Completer<void>();
      final gateway = _MemoryFileGateway()
        ..pickQueue.add('/tmp/fake-confirm-backup.zip');
      var restored = 0;
      await _pumpSettings(
        tester,
        service: service,
        gateway: gateway,
        onRestored: () => restored++,
      );

      await tester.tap(find.byKey(_importButton));
      await tester.pump();
      expect(find.text('正在读备份包…'), findsOneWidget);
      expect(service.stageCalls, 1);
      expect(service.stagedPaths, <String>['/tmp/fake-confirm-backup.zip']);
      expect(
        tester.widget<FilledButton>(find.byKey(_exportButton)).onPressed,
        isNull,
      );
      await tester.tap(find.byKey(_exportButton));
      await tester.pump();
      expect(service.createCalls, 0);
      expect(service.commitCalls, 0);

      service.stageGate!.complete();
      // 导入尚未结束，按钮里的转圈还在走；不能 pumpAndSettle，按帧推进弹窗动画。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('用这个备份包覆盖？'), findsOneWidget);
      expect(find.text('将导入 2 家店、5 道菜、3 张照片。'), findsOneWidget);
      expect(
        find.textContaining('替换前会把旧库在本机留一份'),
        findsOneWidget,
      );
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('覆盖并导入'), findsOneWidget);
      expect(service.commitCalls, 0);
      expect(service.discardCalls, 0);
      expect(restored, 0);

      await tester.tapAt(const Offset(8, 8));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('用这个备份包覆盖？'), findsOneWidget);
      expect(service.commitCalls, 0);
      expect(service.discardCalls, 0);
      expect(restored, 0);

      await tester.tap(find.byKey(_confirmButton));
      await tester.pumpAndSettle();
      expect(service.commitCalls, 1);
      expect(service.committed.single, same(service.preview));
      expect(service.discardCalls, 0);
      expect(restored, 1);
      expect(find.text('导入好了，现在是包里的记录。'), findsOneWidget);
      expect(find.text('用这个备份包覆盖？'), findsNothing);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_importButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('D1-P03 预览后点取消：不 commit、不通知刷新，预览请求被丢弃，按钮恢复', (
      tester,
    ) async {
      final service = _RecordingBackupService()
        ..preview = const BackupPreview(
          shopCount: 1,
          dishCount: 2,
          photoCount: 1,
        );
      final gateway = _MemoryFileGateway()
        ..pickQueue.add('/tmp/fake-cancel-backup.zip');
      var restored = 0;
      await _pumpSettings(
        tester,
        service: service,
        gateway: gateway,
        onRestored: () => restored++,
      );

      await tester.tap(find.byKey(_importButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('将导入 1 家店、2 道菜、1 张照片。'), findsOneWidget);
      await tester.tap(find.byKey(_cancelButton));
      await tester.pumpAndSettle();

      expect(find.text('用这个备份包覆盖？'), findsNothing);
      expect(service.commitCalls, 0);
      expect(restored, 0);
      expect(service.discardCalls, 1);
      expect(service.discarded.single, same(service.preview));
      expect(find.text('导入好了，现在是包里的记录。'), findsNothing);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_importButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('D1-P03/P04 用户没选包：不 stage、不弹确认，按钮恢复；stage 拒绝时直出可读错误', (
      tester,
    ) async {
      final service = _RecordingBackupService();
      final gateway = _MemoryFileGateway()..pickQueue.add(null);
      await _pumpSettings(tester, service: service, gateway: gateway);

      await tester.tap(find.byKey(_importButton));
      await tester.pumpAndSettle();
      expect(gateway.pickCalls, 1);
      expect(service.stageCalls, 0);
      expect(find.text('用这个备份包覆盖？'), findsNothing);
      expect(service.discardCalls, 0);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_importButton)).onPressed,
        isNotNull,
      );

      service.stageError = const BackupException('这个备份包校验没通过，现有记录没动。');
      gateway.pickQueue.add('/tmp/fake-bad-backup.zip');
      await tester.tap(find.byKey(_importButton));
      await tester.pumpAndSettle();
      expect(find.text('这个备份包校验没通过，现有记录没动。'), findsOneWidget);
      expect(find.text('用这个备份包覆盖？'), findsNothing);
      expect(service.commitCalls, 0);
      expect(service.discardCalls, 0);
      expect(
        tester.widget<OutlinedButton>(find.byKey(_importButton)).onPressed,
        isNotNull,
      );
    });

    testWidgets('D1 导入提交失败：提示失败且不通知成功，暂存预览被丢弃；面板异常用兜底文案', (
      tester,
    ) async {
      final service = _RecordingBackupService()
        ..commitError = const BackupException('替换没走完，旧记录还在。');
      final gateway = _MemoryFileGateway()
        ..pickQueue.add('/tmp/fake-commit-fail.zip');
      var restored = 0;
      await _pumpSettings(
        tester,
        service: service,
        gateway: gateway,
        onRestored: () => restored++,
      );

      await tester.tap(find.byKey(_importButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(_confirmButton));
      await tester.pumpAndSettle();
      expect(service.commitCalls, 1);
      expect(find.text('替换没走完，旧记录还在。'), findsOneWidget);
      expect(find.text('导入好了，现在是包里的记录。'), findsNothing);
      expect(restored, 0);
      expect(service.discardCalls, 1);
      expect(service.discarded.single, same(service.preview));

      final unknownService = _RecordingBackupService();
      final unknownGateway = _MemoryFileGateway()
        ..pickQueue.add('/tmp/fake-unknown-error.zip')
        ..pickError = StateError('native picker secret');
      await tester.pumpWidget(
        _wrapSettings(
          SettingsPage(
            backupService: unknownService,
            fileGateway: unknownGateway,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_importButton));
      await tester.pumpAndSettle();
      expect(find.text(_msgImportFailed), findsOneWidget);
      expect(find.textContaining('native picker secret'), findsNothing);
      expect(unknownService.stageCalls, 0);
      expect(unknownService.commitCalls, 0);
    });

    testWidgets('设置页卸载时丢弃未完成的导入暂存；未配置备份服务时卸载不崩', (
      tester,
    ) async {
      final service = _RecordingBackupService();
      final gateway = _MemoryFileGateway();
      await _pumpSettings(tester, service: service, gateway: gateway);
      expect(service.discardPendingCalls, 0);

      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(service.discardPendingCalls, 1);

      await tester.pumpWidget(_wrapSettings(const SettingsPage()));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
