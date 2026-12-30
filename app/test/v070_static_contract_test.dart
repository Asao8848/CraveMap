// v0.7.0 表现层细化验收：不动项静态契约（A03/A04/A06/A07/A09，V01/V05）。
// 只读文件与合成夹具；不改生产代码、不碰真机、不读真实数据。
import 'dart:convert';
import 'dart:io';

// ignore: depend_on_referenced_packages
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const String _pubspecOldSha =
    '819eca3cf6f92cd4dd15330318edbe166030a02b1b3b106a2043aeb89a1d6ba9';
const String _pubspecLockSha =
    '1f3ea5d0ebb0107ac06f68942754f46627c89a1ff85ed97d77f00e96f842411d';
const String _unlockStoreSha =
    '2cb62b7ff5e8765b2765d98511b1581b53c2e8cb3d983909589bbcfaca0ceca7';
const String _manifestSha =
    'bf52596b5b6ef2d740188e2f42dc8f29b1fa8dd1cd411335124b9cf8878a31f6';
const String _baselineTestTreeSha =
    '9a1999d2b4fd7e0856cb67f8fc01c4ba26e98919f31d101c99e1bcf368ffeaa9';
const String _xatieTreeSha =
    '05aabb9a909dfb0f6d800ddeaf0b5fede94392e13ac573f3da286249f66f4858';

/// 基线原有的 33 个测试/夹具相对路径；新增文件（v070* 或开发自测）不参与旧树摘要。
const List<String> _baselineTestFiles = <String>[
  'backup_android_metadata_test.dart',
  'backup_service_test.dart',
  'dish_photo_store_test.dart',
  'dish_photo_ui_test.dart',
  'fixtures/dish_a.png',
  'fixtures/dish_b.png',
  'fixtures/xatie/synth_dish_photo.png',
  'fixtures/xatie/synth_table_photo.png',
  'fixtures/xatie/valid_1080x1440.png',
  'geo_test.dart',
  'map_test.dart',
  'n1_recall_io_test.dart',
  'n1_recall_page_test.dart',
  'n1_recall_state_test.dart',
  'n1_recall_xatie_photo_test.dart',
  'n3_xatie_core_test.dart',
  'n3_xatie_io_test.dart',
  'n3_xatie_render_test.dart',
  'n3_xatie_reverify_test.dart',
  'n3_xatie_widget_test.dart',
  'nearby_repository_test.dart',
  'onboarding_test.dart',
  'picker_test.dart',
  'release_signing_config_test.dart',
  'repository_test.dart',
  'settings_page_test.dart',
  'shop_filter_test.dart',
  'shop_filter_widget_test.dart',
  'support/backup_fixtures.dart',
  'support/fakes.dart',
  'support/xatie_png_lab.dart',
  'support/xatie_zlib_lab.dart',
  'widget_test.dart',
];

String _sha256Hex(Object bytes) => sha256.convert(bytes as List<int>).toString();

String _fileSha(String path) =>
    _sha256Hex(File(path).readAsBytesSync());

/// 树摘要：相对路径 `/` 排序，每行 `relpath\tsha256\tbytes`，LF 连接并末尾加 LF，UTF-8 SHA-256。
String _treeSha(Directory root, Iterable<String> relativePaths) {
  final sorted = relativePaths.toList()..sort();
  final buffer = StringBuffer();
  for (final rel in sorted) {
    final file = File(p.join(root.path, rel));
    expect(file.existsSync(), isTrue, reason: '缺少基线文件 $rel');
    final bytes = file.readAsBytesSync();
    buffer
      ..write(rel)
      ..write('\t')
      ..write(_sha256Hex(bytes))
      ..write('\t')
      ..write(bytes.length)
      ..write('\n');
  }
  return _sha256Hex(utf8.encode(buffer.toString()));
}

void main() {
  final root = Directory.current;

  group('v0.7.0 不动项静态契约', () {
    test('V01 旧 35 个测试与夹具逐字节未改', () {
      final testDir = Directory(p.join(root.path, 'test'));
      expect(_baselineTestFiles, hasLength(33));
      expect(
        _treeSha(testDir, _baselineTestFiles),
        _baselineTestTreeSha,
        reason: '基线 35 文件树摘要不符：旧测试/夹具被改动或缺失',
      );
    });

    test('A09 pubspec 只允许版本行升到 0.7.0+9', () {
      final path = p.join(root.path, 'pubspec.yaml');
      final raw = File(path).readAsStringSync();
      final match = RegExp(r'^version: (.+)$', multiLine: true).firstMatch(raw);
      expect(match, isNotNull, reason: '找不到 version 行');
      expect(match!.group(1)!.trim(), '0.7.0+9');
      final reverted = raw.replaceFirst(match.group(0)!, 'version: 0.6.0+8');
      expect(
        _sha256Hex(utf8.encode(reverted)),
        _pubspecOldSha,
        reason: '除版本行外 pubspec.yaml 不得有其它改动',
      );
    });

    test('A07 依赖锁未改，且无动画/音效第三方包', () {
      final lockPath = p.join(root.path, 'pubspec.lock');
      expect(_fileSha(lockPath), _pubspecLockSha);
      final lock = File(lockPath).readAsStringSync();
      for (final banned in <String>[
        'flutter_animate',
        'lottie',
        'rive',
        'confetti',
        'audioplayers',
        'just_audio',
      ]) {
        expect(lock.contains(RegExp('^  $banned:', multiLine: true)), isFalse,
            reason: 'pubspec.lock 出现禁用的 $banned');
      }
    });

    test('A04 解锁状态机文件未改', () {
      expect(
        _fileSha(p.join(root.path, 'lib', 'core', 'recall_unlock_store.dart')),
        _unlockStoreSha,
      );
    });

    test('A06 lib/xatie 13 文件未改（席帖链路不动）', () {
      final dir = Directory(p.join(root.path, 'lib', 'xatie'));
      final files = dir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .map((f) => p.relative(f.path, from: dir.path).replaceAll('\\', '/'))
          .toList()
        ..sort();
      expect(files, hasLength(13));
      expect(_treeSha(dir, files), _xatieTreeSha);
    });

    test('A03 AndroidManifest 未改（无新权限）', () {
      expect(
        _fileSha(p.join(
          root.path,
          'android',
          'app',
          'src',
          'main',
          'AndroidManifest.xml',
        )),
        _manifestSha,
      );
    });

    test('A07/A08 生产 Dart 无第三方动画/音频包、无系统音效调用', () {
      final libDir = Directory(p.join(root.path, 'lib'));
      final dartFiles = libDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(dartFiles, isNotEmpty);
      final importBanned = RegExp(
        r'''package:(flutter_animate|lottie|rive|confetti|audioplayers|just_audio)\b''',
      );
      final apiBanned = RegExp(
        r'\b(SystemSound\.play|AudioPlayer|AudioCache|JustAudio|LottieComposition|RiveAnimation)\b',
      );
      final hits = <String>[];
      for (final file in dartFiles) {
        final text = file.readAsStringSync();
        if (importBanned.hasMatch(text) || apiBanned.hasMatch(text)) {
          hits.add(p.relative(file.path, from: root.path));
        }
      }
      expect(hits, isEmpty, reason: '命中禁用依赖/音效 API：$hits');
    });
  });
}
