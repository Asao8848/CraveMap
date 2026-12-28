// N3 席帖 · 独立验收：IO / 平台通道 / 存图分享 / 服务编排。
// 只读合成夹具，全部写入 Directory.systemTemp 下的隔离目录，tearDown 清理。
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/xatie/xatie_card.dart';
import 'package:food_map/xatie/xatie_fonts.dart';
import 'package:food_map/xatie/xatie_gallery.dart';
import 'package:food_map/xatie/xatie_layout.dart';
import 'package:food_map/xatie/xatie_painter.dart';
import 'package:food_map/xatie/xatie_photo.dart';
import 'package:food_map/xatie/xatie_platform.dart';
import 'package:food_map/xatie/xatie_result.dart';
import 'package:food_map/xatie/xatie_service.dart';

import 'support/xatie_png_lab.dart';

Uint8List _fixture([String name = 'valid_1080x1440.png']) =>
    File('test/fixtures/xatie/$name').readAsBytesSync();

Uint8List _fixtureDish() => File('test/fixtures/dish_a.png').readAsBytesSync();

/// 仅 33 字节：合法 PNG 签名 + 一个声称 1080×1440、8bit 的 IHDR 头，后面没有 IDAT/IEND。
Uint8List _headerOnlyPng() {
  final bytes = Uint8List(33);
  const sig = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  bytes.setRange(0, 8, sig);
  final data = ByteData.sublistView(bytes);
  data.setUint32(8, 13, Endian.big); // IHDR length
  bytes.setRange(12, 16, 'IHDR'.codeUnits);
  data.setUint32(16, 1080, Endian.big);
  data.setUint32(20, 1440, Endian.big);
  bytes[24] = 8; // bit depth
  bytes[25] = 6; // color type RGBA，但 CRC/IDAT/IEND 全是 0
  return bytes;
}

class _FakePlatform implements XatiePlatform {
  _FakePlatform({this.onSave, this.onShare});

  Future<XatiePlatformSaveResult> Function(String path, String displayName)?
      onSave;
  Future<XatiePlatformShareResult> Function(String path)? onShare;
  final List<({String path, String displayName})> saveCalls = [];
  final List<String> shareCalls = [];

  @override
  Future<XatiePlatformSaveResult> saveImage({
    required String path,
    required String displayName,
  }) async {
    saveCalls.add((path: path, displayName: displayName));
    final handler = onSave;
    if (handler != null) return handler(path, displayName);
    return XatiePlatformSaveSuccess(displayName);
  }

  @override
  Future<XatiePlatformShareResult> shareImage({required String path}) async {
    shareCalls.add(path);
    final handler = onShare;
    if (handler != null) return handler(path);
    return const XatiePlatformShared();
  }
}

class _FakeRenderer implements XatieRenderer {
  _FakeRenderer(this.handler);
  final Future<XatieRenderOutcome> Function(XatieCardData data, ui.Image? photo)
      handler;
  final List<XatieCardData> seen = [];
  int calls = 0;

  @override
  Future<XatieRenderOutcome> render({
    required XatieCardData data,
    required XatieLayout layout,
    ui.Image? photo,
  }) async {
    calls++;
    seen.add(data);
    return handler(data, photo);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;
  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('xatie_ay_io_');
  });
  tearDown(() {
    try {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    } catch (_) {}
  });

  Directory photosDir() =>
      Directory('${tempRoot.path}${Platform.pathSeparator}photos')..createSync();
  String p(String name) => '${tempRoot.path}${Platform.pathSeparator}$name';

  group('照片源：可读三条件与路径边界', () {
    test('有效照片 → ready，宽高来自真实解码', () async {
      photosDir();
      File(p('photos${Platform.pathSeparator}a.png')).writeAsBytesSync(_fixture());
      final result = await XatieFilePhotoSource(photosDirectory: photosDir().path).load('photos/a.png');
      expect(result, isA<XatiePhotoReady>());
      final image = (result as XatiePhotoReady).image;
      expect(image.width, 1080);
      expect(image.height, 1440);
      image.dispose();
    });

    test('前后空白被 trim 后仍按相对安全路径读取', () async {
      photosDir();
      File(p('photos${Platform.pathSeparator}a.png')).writeAsBytesSync(_fixture());
      final result = await XatieFilePhotoSource(photosDirectory: photosDir().path).load('  photos/a.png  ');
      expect(result, isA<XatiePhotoReady>());
      (result as XatiePhotoReady).image.dispose();
    });

    test('非法相对路径一律 photoInvalidPath，不触盘', () async {
      final source = XatieFilePhotoSource(photosDirectory: photosDir().path);
      final bad = <String?>[
        null,
        '',
        '   ',
        'a.png',
        '/photos/a.png',
        r'photos\a.png',
        'photos/',
        'photos/.',
        'photos/..',
        'photos/../a.png',
        'photos/sub/a.png',
        'photos/a:b.png',
        'photos/a*.png',
        'photos/a?.png',
        'photos/a"b.png',
        'photos/a<b.png',
        'photos/a>b.png',
        'photos/a|b.png',
        'photos/a\u0001.png',
        'photos/a\u007f.png',
        'photos/a\u0000.png',
        'photos/..a.png',
      ];
      for (final ref in bad) {
        final result = await source.load(ref);
        expect(result, isA<XatiePhotoAbsent>(), reason: 'ref=$ref');
        expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoInvalidPath, reason: 'ref=$ref');
      }
    });

    test('目录不存在 / 文件不存在 / 不是普通文件 → photoMissing', () async {
      // 目录不存在
      final none = Directory(p('nope'));
      var result = await XatieFilePhotoSource(photosDirectory: none.path).load('photos/a.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoMissing);
      // 文件不存在
      photosDir();
      result = await XatieFilePhotoSource(photosDirectory: photosDir().path).load('photos/missing.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoMissing);
      // 同名目录而非文件
      Directory(p('photos${Platform.pathSeparator}dir.png')).createSync();
      result = await XatieFilePhotoSource(photosDirectory: photosDir().path).load('photos/dir.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoMissing);
    });

    test('空文件 → photoEmpty；坏字节 → photoDecode，均不崩', () async {
      photosDir();
      final empty = File(p('photos${Platform.pathSeparator}empty.png'))..writeAsBytesSync(<int>[]);
      final source = XatieFilePhotoSource(photosDirectory: photosDir().path);
      var result = await source.load('photos/empty.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoEmpty);
      expect(await empty.length(), 0, reason: '读取方不得改动原文件');
      final bad = File(p('photos${Platform.pathSeparator}bad.png'))
        ..writeAsBytesSync(List<int>.filled(128, 7));
      result = await source.load('photos/bad.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoDecode);
      expect(bad.readAsBytesSync(), List<int>.filled(128, 7), reason: '坏图原样保留，不删不改');
    });

    test('符号链接逃出 photos 根 → photoOutsidePhotos（若宿主允许建链接）', () async {
      photosDir();
      final outside = File(p('outside.png'))..writeAsBytesSync(_fixture());
      final link = Link(p('photos${Platform.pathSeparator}escape.png'));
      var created = false;
      try {
        link.createSync(outside.path);
        created = true;
      } on FileSystemException {
        created = false;
      }
      if (!created) {
        // 宿主策略不允许建符号链接：如实打印，不冒称已验。
        // ignore: avoid_print
        print('AY-NOTE symlink-not-created; outside-link branch not exercised at runtime');
        return;
      }
      try {
        final result = await XatieFilePhotoSource(photosDirectory: photosDir().path).load('photos/escape.png');
        expect(result, isA<XatiePhotoAbsent>());
        expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoOutsidePhotos);
        // ignore: avoid_print
        print('AY-NOTE symlink-outside-exercised');
      } finally {
        try {
          link.deleteSync();
        } catch (_) {}
      }
    });

    test('空照片源永远 photoMissing', () async {
      final result = await const XatieEmptyPhotoSource().load('photos/a.png');
      expect((result as XatiePhotoAbsent).failure.code, XatieFailureCode.photoMissing);
    });
  });

  group('方法通道：Dart 侧映射', () {
    const channel = MethodChannel('food_map/xatie');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('saveImage：方法与参数、字符串/Map 回执、无插件', () async {
      final platform = MethodChannelXatiePlatform();
      // 无 handler → MissingPluginException → platformUnavailable
      var r = await platform.saveImage(path: '/tmp/a.png', displayName: 'n.png');
      expect((r as XatiePlatformSaveFailure).failure.code, XatieFailureCode.platformUnavailable);

      MethodCall? seen;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seen = call;
        return '席帖-20261228-000001.png';
      });
      r = await platform.saveImage(path: '/tmp/a.png', displayName: 'n.png');
      expect((r as XatiePlatformSaveSuccess).displayName, '席帖-20261228-000001.png');
      expect(seen!.method, 'saveImage');
      expect(seen!.arguments, <String, Object?>{'path': '/tmp/a.png', 'displayName': 'n.png'});

      messenger.setMockMethodCallHandler(channel, (call) async => <String, Object?>{'displayName': 'server.png'});
      r = await platform.saveImage(path: '/tmp/a.png', displayName: 'n.png');
      expect((r as XatiePlatformSaveSuccess).displayName, 'server.png');

      for (final bad in <Object?>[null, '', 42, <String, Object?>{'displayName': ''}]) {
        messenger.setMockMethodCallHandler(channel, (call) async => bad);
        r = await platform.saveImage(path: '/tmp/a.png', displayName: 'n.png');
        expect((r as XatiePlatformSaveFailure).failure.code, XatieFailureCode.saveFailed, reason: '$bad');
      }
    });

    test('saveImage：原生错误码映射', () async {
      final platform = MethodChannelXatiePlatform();
      final expected = <String, XatieFailureCode>{
        'busy': XatieFailureCode.saveBusy,
        'unsupported': XatieFailureCode.saveUnsupported,
        'bad_args': XatieFailureCode.saveBadArgs,
        'write_failed': XatieFailureCode.saveWriteFailed,
        'unavailable': XatieFailureCode.saveUnavailable,
        'unknown_method': XatieFailureCode.unknownMethod,
        'anything_else': XatieFailureCode.saveFailed,
      };
      for (final e in expected.entries) {
        messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: e.key, message: '内部细节不该外泄'));
        final r = await platform.saveImage(path: '/tmp/a.png', displayName: 'n.png');
        expect((r as XatiePlatformSaveFailure).failure.code, e.value, reason: e.key);
        expect(r.failure.message.contains('内部'), isFalse);
      }
    });

    test('shareImage：方法与参数、三态回执、错误码', () async {
      final platform = MethodChannelXatiePlatform();
      var r = await platform.shareImage(path: '/tmp/a.png');
      expect((r as XatiePlatformShareFailure).failure.code, XatieFailureCode.platformUnavailable);

      MethodCall? seen;
      messenger.setMockMethodCallHandler(channel, (call) async {
        seen = call;
        return 'shared';
      });
      r = await platform.shareImage(path: '/tmp/a.png');
      expect(r, isA<XatiePlatformShared>());
      expect(seen!.method, 'shareImage');
      expect(seen!.arguments, <String, Object?>{'path': '/tmp/a.png'});

      messenger.setMockMethodCallHandler(channel, (call) async => 'cancelled');
      expect(await platform.shareImage(path: '/tmp/a.png'), isA<XatiePlatformShareCancelled>());

      for (final bad in <Object?>[null, '', 'other', 7]) {
        messenger.setMockMethodCallHandler(channel, (call) async => bad);
        r = await platform.shareImage(path: '/tmp/a.png');
        expect((r as XatiePlatformShareFailure).failure.code, XatieFailureCode.shareFailed, reason: '$bad');
      }
      final expected = <String, XatieFailureCode>{
        'busy': XatieFailureCode.shareBusy,
        'bad_args': XatieFailureCode.shareBadArgs,
        'unavailable': XatieFailureCode.shareUnavailable,
        'unknown_method': XatieFailureCode.unknownMethod,
        'anything_else': XatieFailureCode.shareFailed,
      };
      for (final e in expected.entries) {
        messenger.setMockMethodCallHandler(channel, (call) async => throw PlatformException(code: e.key));
        r = await platform.shareImage(path: '/tmp/a.png');
        expect((r as XatiePlatformShareFailure).failure.code, e.value, reason: e.key);
      }
    });
  });

  group('XatieGallerySaver', () {
    final goodName = '席帖-20261228-130507.png';

    test('成功：先落临时 PNG、字节一致，交付后清理临时文件', () async {
      final png = _fixture();
      final fake = _FakePlatform();
      String? pathAtCall;
      Uint8List? bytesAtCall;
      fake.onSave = (path, name) async {
        pathAtCall = path;
        bytesAtCall = File(path).readAsBytesSync();
        return XatiePlatformSaveSuccess(name);
      };
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final out = await saver.save(png, displayName: goodName);
      expect(out, isA<XatieSaveSuccess>());
      expect((out as XatieSaveSuccess).displayName, goodName);
      expect(bytesAtCall, png);
      expect(pathAtCall, startsWith(p('xatie_tmp')));
      expect(pathAtCall, endsWith('.png'));
      expect(pathAtCall, isNot(contains(goodName)), reason: '临时文件名不带店名等信息');
      expect(File(pathAtCall!).existsSync(), isFalse, reason: '交付后临时文件必须清理');
      final box = Directory(p('xatie_tmp'));
      expect(box.existsSync(), isTrue);
      expect(box.listSync(), isEmpty, reason: '不留半成品');
    });

    test('原生给出改名后的回执则采用；原生失败/抛异常如实失败且清理', () async {
      final png = _fixture();
      final fake = _FakePlatform(onSave: (path, name) async => const XatiePlatformSaveSuccess('native.png'));
      var saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      var out = await saver.save(png, displayName: goodName);
      expect((out as XatieSaveSuccess).displayName, 'native.png');
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);

      fake.onSave = (path, name) async => const XatiePlatformSaveFailure(
            XatieFailure(XatieFailureCode.saveWriteFailed),
          );
      out = await saver.save(png, displayName: goodName);
      expect((out as XatieSaveFailed).failure.code, XatieFailureCode.saveWriteFailed);
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);

      fake.onSave = (path, name) async => throw StateError('boom');
      out = await saver.save(png, displayName: goodName);
      expect((out as XatieSaveFailed).failure.code, XatieFailureCode.saveFailed);
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
    });

    test('不合法文件名/尺寸/位深的输入 → invalidImage，不触平台、不留文件', () async {
      final good = _fixture();
      final fake = _FakePlatform();
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final wrongNames = <String>[
        '席帖-20261228-13050.png',
        '席帖-2026-12-28.png',
        '席帖-x.png',
        '店名.png',
        '../席帖-20261228-130507.png',
        '席帖-20261228-130507.PNG',
      ];
      for (final name in wrongNames) {
        final out = await saver.save(good, displayName: name);
        expect((out as XatieSaveFailed).failure.code, XatieFailureCode.invalidImage, reason: name);
      }
      final badPngs = <Uint8List>[];
      badPngs.add(Uint8List(0));
      badPngs.add(Uint8List(32));
      final badSig = Uint8List.fromList(good);
      badSig[1] = 0;
      badPngs.add(badSig);
      final badWidth = Uint8List.fromList(good);
      ByteData.sublistView(badWidth).setUint32(16, 1000, Endian.big);
      badPngs.add(badWidth);
      final badHeight = Uint8List.fromList(good);
      ByteData.sublistView(badHeight).setUint32(20, 1001, Endian.big);
      badPngs.add(badHeight);
      final badDepth = Uint8List.fromList(good);
      badDepth[24] = 16;
      badPngs.add(badDepth);
      for (var i = 0; i < badPngs.length; i++) {
        final out = await saver.save(badPngs[i], displayName: goodName);
        expect((out as XatieSaveFailed).failure.code, XatieFailureCode.invalidImage, reason: 'case $i');
      }
      expect(fake.saveCalls, isEmpty);
      expect(tempRoot.listSync().where((e) => e.path.contains('xatie_tmp')), isEmpty);
    });

    test('临时根不可用 → tempWriteFailed，不触平台', () async {
      final fake = _FakePlatform();
      var saver = XatieGallerySaver(
        platform: fake,
        tempRootProvider: () async => throw FileSystemException('no temp'),
      );
      var out = await saver.save(_fixture(), displayName: goodName);
      expect((out as XatieSaveFailed).failure.code, XatieFailureCode.tempWriteFailed);
      expect(fake.saveCalls, isEmpty);

      final blocker = File(p('not_a_dir'))..writeAsStringSync('x');
      saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => Directory(blocker.path));
      out = await saver.save(_fixture(), displayName: goodName);
      expect((out as XatieSaveFailed).failure.code, XatieFailureCode.tempWriteFailed);
      expect(fake.saveCalls, isEmpty);
    });

    test('旧残留目录在下次写入时被重置', () async {
      final stale = Directory(p('xatie_tmp'))..createSync(recursive: true);
      final junk = File('${stale.path}${Platform.pathSeparator}stale.png')..writeAsBytesSync(<int>[1, 2, 3]);
      final saver = XatieGallerySaver(platform: _FakePlatform(), tempRootProvider: () async => tempRoot);
      final out = await saver.save(_fixture(), displayName: goodName);
      expect(out, isA<XatieSaveSuccess>());
      expect(junk.existsSync(), isFalse);
      expect(stale.listSync(), isEmpty);
    });
  });

  group('XatieSharer', () {
    final goodName = '席帖-20261228-130507.png';

    test('成功 / 取消 / 失败 / 抛异常：临时副本都清理，状态分清', () async {
      final png = _fixture();
      final fake = _FakePlatform();
      String? pathAtCall;
      fake.onShare = (path) async {
        pathAtCall = path;
        expect(File(path).readAsBytesSync(), png);
        return const XatiePlatformShared();
      };
      final sharer = XatieSharer(platform: fake, tempRootProvider: () async => tempRoot);
      var out = await sharer.share(png, displayName: goodName);
      expect(out, isA<XatieShareSucceeded>());
      expect(pathAtCall, p('xatie_share${Platform.pathSeparator}$goodName'));
      expect(File(pathAtCall!).existsSync(), isFalse);
      expect(Directory(p('xatie_share')).listSync(), isEmpty);

      fake.onShare = (path) async {
        expect(File(path).existsSync(), isTrue);
        return const XatiePlatformShareCancelled();
      };
      out = await sharer.share(png, displayName: goodName);
      expect(out, isA<XatieShareCancelled>());
      expect(Directory(p('xatie_share')).listSync(), isEmpty);

      fake.onShare = (path) async => const XatiePlatformShareFailure(
            XatieFailure(XatieFailureCode.shareUnavailable),
          );
      out = await sharer.share(png, displayName: goodName);
      expect((out as XatieShareFailed).failure.code, XatieFailureCode.shareUnavailable);
      expect(Directory(p('xatie_share')).listSync(), isEmpty);

      fake.onShare = (path) async => throw StateError('boom');
      out = await sharer.share(png, displayName: goodName);
      expect((out as XatieShareFailed).failure.code, XatieFailureCode.shareFailed);
      expect(Directory(p('xatie_share')).listSync(), isEmpty);
    });

    test('非法图片/文件名 → invalidImage；临时根不可用 → tempWriteFailed；都不触平台', () async {
      final fake = _FakePlatform();
      var sharer = XatieSharer(platform: fake, tempRootProvider: () async => tempRoot);
      var out = await sharer.share(Uint8List.fromList(<int>[1, 2, 3]), displayName: goodName);
      expect((out as XatieShareFailed).failure.code, XatieFailureCode.invalidImage);
      out = await sharer.share(_fixture(), displayName: '店名.png');
      expect((out as XatieShareFailed).failure.code, XatieFailureCode.invalidImage);
      sharer = XatieSharer(
        platform: fake,
        tempRootProvider: () async => throw FileSystemException('no temp'),
      );
      out = await sharer.share(_fixture(), displayName: goodName);
      expect((out as XatieShareFailed).failure.code, XatieFailureCode.tempWriteFailed);
      expect(fake.shareCalls, isEmpty);
    });
  });

  group('AY-004 / AY-005 回归（断言修复后的正确行为）', () {
    final goodName = '席帖-20261228-130507.png';

    Future<Directory> noTempRoot() async =>
        throw StateError('坏图应在取临时目录之前被拒');

    test('AY-004 回归：伪造 33 字节坏 PNG 在落盘前被拒为 invalidImage，不调平台', () async {
      final fake = _FakePlatform();
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: noTempRoot);
      final sharer = XatieSharer(platform: fake, tempRootProvider: noTempRoot);
      final fakePng = _headerOnlyPng();
      expect(fakePng.length, 33);
      // 先证明它确实不是可解码图片。
      var decodable = true;
      try {
        final codec = await ui.instantiateImageCodec(fakePng);
        codec.dispose();
      } catch (_) {
        decodable = false;
      }
      expect(decodable, isFalse, reason: '夹具本身必须不可解码，否则复现不成立');

      final saved = await saver.save(fakePng, displayName: goodName);
      final shared = await sharer.share(fakePng, displayName: goodName);
      expect(saved, isA<XatieSaveFailed>());
      expect((saved as XatieSaveFailed).failure.code, XatieFailureCode.invalidImage);
      expect(shared, isA<XatieShareFailed>());
      expect((shared as XatieShareFailed).failure.code, XatieFailureCode.invalidImage);
      expect(fake.saveCalls, isEmpty, reason: '校验不过不得调到原生存图');
      expect(fake.shareCalls, isEmpty, reason: '校验不过不得调到系统分享');
      expect(Directory(p('xatie_tmp')).existsSync(), isFalse);
      expect(Directory(p('xatie_share')).existsSync(), isFalse);
    });

    test('AY-004 回归：真 PNG 只剩头部附近，Saver 与 Sharer 均拒收，零临时文件', () async {
      final real = _fixture();
      final truncated = Uint8List.fromList(real.sublist(0, 40));
      final fake = _FakePlatform();
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final sharer = XatieSharer(platform: fake, tempRootProvider: () async => tempRoot);
      final saved = await saver.save(truncated, displayName: goodName);
      final shared = await sharer.share(truncated, displayName: goodName);
      expect(saved, isA<XatieSaveFailed>());
      expect((saved as XatieSaveFailed).failure.code, XatieFailureCode.invalidImage);
      expect(shared, isA<XatieShareFailed>());
      expect((shared as XatieShareFailed).failure.code, XatieFailureCode.invalidImage);
      expect(fake.saveCalls, isEmpty);
      expect(fake.shareCalls, isEmpty);
      expect(Directory(p('xatie_tmp')).existsSync(), isFalse);
      expect(Directory(p('xatie_share')).existsSync(), isFalse);
    });

    test('AY-005 回归：同一 Saver 并发两次串行，在途文件不被删且字节各归各', () async {
      final pngA = _fixture();
      final pngB = xatieValidRgb();
      expect(pngA, isNot(orderedEquals(pngB)), reason: '两单必须是不同字节，才能核对未串写');
      final started = Completer<void>();
      final release = Completer<void>();
      var call = 0;
      Uint8List? seenA;
      Uint8List? seenB;
      var aliveAfterRelease = false;
      final fake = _FakePlatform();
      fake.onSave = (path, name) async {
        call++;
        if (call == 1) {
          seenA = File(path).readAsBytesSync();
          started.complete();
          await release.future;
          aliveAfterRelease = File(path).existsSync();
          if (aliveAfterRelease) seenA = File(path).readAsBytesSync();
          return XatiePlatformSaveSuccess(name);
        }
        seenB = File(path).readAsBytesSync();
        return XatiePlatformSaveSuccess(name);
      };
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final first = saver.save(pngA, displayName: goodName);
      await started.future;
      final firstPath = fake.saveCalls.single.path;
      expect(File(firstPath).existsSync(), isTrue, reason: '第一次已把临时文件交给原生');
      final second = saver.save(pngB, displayName: goodName);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(fake.saveCalls, hasLength(1), reason: '第一单未收口，第二单必须等在锁外');
        expect(File(firstPath).existsSync(), isTrue, reason: '等锁期间不得删第一单在途文件');
        expect(File(firstPath).readAsBytesSync(), orderedEquals(pngA));
      } finally {
        release.complete();
      }
      final firstOut = await first;
      final secondOut = await second;
      expect(firstOut, isA<XatieSaveSuccess>());
      expect(secondOut, isA<XatieSaveSuccess>());
      expect(aliveAfterRelease, isTrue);
      expect(seenA, orderedEquals(pngA));
      expect(seenB, orderedEquals(pngB));
      expect(fake.saveCalls, hasLength(2));
      expect(fake.saveCalls[1].path, isNot(firstPath));
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
    });

    test('AY-005 回归：同一 Sharer 并发两次串行，在途副本不被删且字节各归各', () async {
      final pngA = _fixture();
      final pngB = xatieValidRgb();
      expect(pngA, isNot(orderedEquals(pngB)));
      final started = Completer<void>();
      final release = Completer<void>();
      var call = 0;
      Uint8List? seenA;
      Uint8List? seenB;
      var aliveAfterRelease = false;
      final fake = _FakePlatform();
      fake.onShare = (path) async {
        call++;
        if (call == 1) {
          seenA = File(path).readAsBytesSync();
          started.complete();
          await release.future;
          aliveAfterRelease = File(path).existsSync();
          if (aliveAfterRelease) seenA = File(path).readAsBytesSync();
          return const XatiePlatformShared();
        }
        seenB = File(path).readAsBytesSync();
        return const XatiePlatformShared();
      };
      final sharer = XatieSharer(platform: fake, tempRootProvider: () async => tempRoot);
      final first = sharer.share(pngA, displayName: goodName);
      await started.future;
      final firstPath = fake.shareCalls.single;
      expect(File(firstPath).existsSync(), isTrue, reason: '第一次已把临时副本交给分享');
      final second = sharer.share(pngB, displayName: goodName);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(fake.shareCalls, hasLength(1), reason: '第一单未收口，第二单必须等在锁外');
        expect(File(firstPath).existsSync(), isTrue, reason: '等锁期间不得删第一单在途副本');
        expect(File(firstPath).readAsBytesSync(), orderedEquals(pngA));
      } finally {
        release.complete();
      }
      final firstOut = await first;
      final secondOut = await second;
      expect(firstOut, isA<XatieShareSucceeded>());
      expect(secondOut, isA<XatieShareSucceeded>());
      expect(aliveAfterRelease, isTrue);
      expect(seenA, orderedEquals(pngA));
      expect(seenB, orderedEquals(pngB));
      expect(fake.shareCalls, hasLength(2));
      expect(Directory(p('xatie_share')).listSync(), isEmpty);
    });

    test('AY-005 回归：两个独立 Saver 实例共享同一临时根也按目录串行', () async {
      final pngA = _fixture();
      final pngB = xatieValidRgb();
      final started = Completer<void>();
      final release = Completer<void>();
      var call = 0;
      Uint8List? seenB;
      final fake = _FakePlatform();
      fake.onSave = (path, name) async {
        call++;
        if (call == 1) {
          started.complete();
          await release.future;
          return XatiePlatformSaveSuccess(name);
        }
        seenB = File(path).readAsBytesSync();
        return XatiePlatformSaveSuccess(name);
      };
      final saverA = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final saverB = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final first = saverA.save(pngA, displayName: goodName);
      await started.future;
      final firstPath = fake.saveCalls.single.path;
      final second = saverB.save(pngB, displayName: goodName);
      try {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        expect(fake.saveCalls, hasLength(1), reason: '锁不能只挂在单个实例上');
        expect(File(firstPath).readAsBytesSync(), orderedEquals(pngA));
      } finally {
        release.complete();
      }
      expect(await first, isA<XatieSaveSuccess>());
      expect(await second, isA<XatieSaveSuccess>());
      expect(fake.saveCalls, hasLength(2));
      expect(fake.saveCalls[1].path, isNot(firstPath));
      expect(seenB, orderedEquals(pngB));
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
    });

    test('AY-005 回归：Saver 在途不阻塞不同目录的 Sharer', () async {
      final started = Completer<void>();
      final release = Completer<void>();
      final fake = _FakePlatform();
      fake.onSave = (path, name) async {
        started.complete();
        await release.future;
        return XatiePlatformSaveSuccess(name);
      };
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final sharer = XatieSharer(platform: fake, tempRootProvider: () async => tempRoot);
      final saving = saver.save(_fixture(), displayName: goodName);
      await started.future;
      XatieShareOutcome? shared;
      try {
        shared = await sharer
            .share(xatieValidRgb(), displayName: goodName)
            .timeout(const Duration(seconds: 3));
      } finally {
        release.complete();
      }
      expect(shared, isA<XatieShareSucceeded>());
      expect(await saving, isA<XatieSaveSuccess>());
      expect(fake.saveCalls, hasLength(1));
      expect(fake.shareCalls, hasLength(1));
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
      expect(Directory(p('xatie_share')).listSync(), isEmpty);
    });

    test('AY-005 回归：前一单平台抛异常后，同实例后续两单照常成功', () async {
      final fake = _FakePlatform();
      var call = 0;
      fake.onSave = (path, name) async {
        call++;
        if (call == 1) throw StateError('合成：第一单平台回调异常');
        return XatiePlatformSaveSuccess(name);
      };
      final saver = XatieGallerySaver(platform: fake, tempRootProvider: () async => tempRoot);
      final failed = await saver.save(_fixture(), displayName: goodName);
      expect(failed, isA<XatieSaveFailed>());
      expect((failed as XatieSaveFailed).failure.code, XatieFailureCode.saveFailed);
      expect(await saver.save(xatieValidRgb(), displayName: goodName), isA<XatieSaveSuccess>());
      expect(await saver.save(_fixture(), displayName: goodName), isA<XatieSaveSuccess>());
      expect(fake.saveCalls, hasLength(3));
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
    });
  });

  group('XatieService 编排', () {
    Shop shop({
      String? table,
      List<String?> dishPhotos = const <String?>[],
      String name = '合成面馆',
      String note = '汤头是清的。第二句不印。',
      int? verdict = 3,
    }) {
      return Shop(
        id: 1,
        name: name,
        note: note,
        verdict: verdict,
        tablePhotoPath: table,
        dishes: <Dish>[
          for (var i = 0; i < dishPhotos.length; i++)
            Dish(id: i + 1, name: '菜$i', verdict: verdict ?? 0, note: '', photoPath: dishPhotos[i]),
        ],
        createdAt: DateTime(2026, 12, 28, 12, 0).millisecondsSinceEpoch,
      );
    }

    test('优先级：可读同席照 > 第一张可读菜品照 > 无照片 B；每个候选都尝试', () async {
      photosDir();
      File(p('photos${Platform.pathSeparator}table.png')).writeAsBytesSync(_fixture());
      File(p('photos${Platform.pathSeparator}d1.png')).writeAsBytesSync(_fixtureDish());
      File(p('photos${Platform.pathSeparator}d2.png')).writeAsBytesSync(_fixture());
      File(p('photos${Platform.pathSeparator}bad.png')).writeAsBytesSync('not a png'.codeUnits);
      final source = XatieFilePhotoSource(photosDirectory: photosDir().path);
      final png = Uint8List.fromList(<int>[1, 2, 3]);
      final renderer = _FakeRenderer((data, photo) async {
        expect(photo, isNotNull);
        expect(photo!.width, greaterThan(0));
        return XatieRendered(png);
      });
      final service = XatieService(photoSource: source, renderer: renderer);

      // 同席照可读时，即便菜品照也可读，仍选同席照 C
      var out = await service.prepare(shop(
        table: 'photos/table.png',
        dishPhotos: <String?>['photos/d1.png', 'photos/d2.png'],
      ));
      expect(out, isA<XatiePrepared>());
      var prepared = out as XatiePrepared;
      expect(prepared.data.variant, XatieVariant.tablePhoto);
      expect(prepared.data.photoPath, 'photos/table.png');
      expect(prepared.pngBytes, same(png));
      expect(prepared.layout.variant, XatieVariant.tablePhoto);

      // 同席照缺失 → 跳过菜品 d0 不可读，取录入顺序第一张可读 d1（A）
      out = await service.prepare(shop(
        table: 'photos/missing.png',
        dishPhotos: <String?>['photos/bad.png', 'photos/d1.png', 'photos/d2.png'],
      ));
      prepared = out as XatiePrepared;
      expect(prepared.data.variant, XatieVariant.dishPhoto);
      expect(prepared.data.photoPath, 'photos/d1.png');

      // 全不可读/空路径/越界路径 → B，不给渲染器塞图
      var sawNullPhoto = false;
      final rendererB = _FakeRenderer((data, photo) async {
        sawNullPhoto = photo == null;
        return XatieRendered(png);
      });
      final serviceB = XatieService(photoSource: source, renderer: rendererB);
      out = await serviceB.prepare(shop(
        table: 'photos/../outside.png',
        dishPhotos: <String?>[null, '  ', 'photos/bad.png', 'photos/none.png'],
      ));
      prepared = out as XatiePrepared;
      expect(prepared.data.variant, XatieVariant.noPhoto);
      expect(prepared.data.photoPath, isNull);
      expect(sawNullPhoto, isTrue);
    });

    test('照片源抛异常：单张降级；全部异常仍出 B；不再向上炸', () async {
      final renderer = _FakeRenderer((data, photo) => Future.value(XatieRendered(Uint8List(0))));
      final service = XatieService(photoSource: _ThrowingSource(), renderer: renderer);
      final out = await service.prepare(shop(table: 'photos/t.png', dishPhotos: <String?>['photos/a.png']));
      expect(out, isA<XatiePrepared>());
      final prepared = out as XatiePrepared;
      expect(prepared.data.variant, XatieVariant.noPhoto);
      expect(prepared.data.photoPath, isNull);
    });

    test('结果映射：Rendered → Prepared；RenderFailed 透传；抛异常/坏数据 → renderFailed；图片总被 dispose', () async {
      final image = await _decode(_fixture());
      final source = _FixedSource(image);
      final png = Uint8List.fromList(<int>[9, 8, 7]);
      var disposed = false;
      final renderer = _FakeRenderer((data, photo) async {
        expect(identical(photo, image), isTrue);
        return XatieRendered(png);
      });
      final service = XatieService(photoSource: source, renderer: renderer);
      var out = await service.prepare(shop(table: 'photos/t.png'));
      expect(out, isA<XatiePrepared>());
      // ui.Image.debugDisposed 可直接读，验证 finally 释放
      disposed = image.debugDisposed;
      expect(disposed, isTrue, reason: '渲染后必须释放解码图片');
      expect(renderer.seen.single.shopName, '合成面馆');
      expect(renderer.seen.single.dishNames, isEmpty);
      expect(renderer.seen.single.quote, '汤头是清的。');
      expect(renderer.seen.single.variant, XatieVariant.tablePhoto);

      final image2 = await _decode(_fixture());
      final failed = XatieService(
        photoSource: _FixedSource(image2),
        renderer: _FakeRenderer((data, photo) async => const XatieRenderFailed(XatieFailure(XatieFailureCode.encodeFailed))),
      );
      out = await failed.prepare(shop(table: 'photos/t.png'));
      expect((out as XatiePrepareFailed).failure.code, XatieFailureCode.encodeFailed);
      expect(image2.debugDisposed, isTrue);

      final image3 = await _decode(_fixture());
      final throwing = XatieService(
        photoSource: _FixedSource(image3),
        renderer: _FakeRenderer((data, photo) async => throw StateError('render boom')),
      );
      out = await throwing.prepare(shop(table: 'photos/t.png'));
      expect((out as XatiePrepareFailed).failure.code, XatieFailureCode.renderFailed);
      expect(image3.debugDisposed, isTrue);

      final failingSource = XatieService(
        photoSource: _ThrowingSource(),
        renderer: _FakeRenderer((data, photo) async => throw StateError('must not be called')),
      );
      out = await failingSource.prepare(shop(table: 'photos/t.png'));
      expect((out as XatiePrepareFailed).failure.code, XatieFailureCode.renderFailed,
          reason: '全部候选都抛异常时 _selectPhoto 外层兜底为 renderFailed（不外炸）；文档按实际记录');
    });

    test('save/share：文件名来自注入时钟，同一份成品字节走存图/分享', () async {
      final png = _fixture();
      final fake = _FakePlatform();
      final renderer = _FakeRenderer((data, photo) async => XatieRendered(png));
      final service = XatieService(
        platform: fake,
        renderer: renderer,
        tempRootProvider: () async => tempRoot,
        clock: () => DateTime(2026, 12, 28, 13, 5, 7),
      );
      final prepared = await service.prepare(shop(note: '真香。')) as XatiePrepared;
      expect(prepared.pngBytes, png);
      final saved = await service.save(prepared);
      expect(saved, isA<XatieSaveSuccess>());
      expect((saved as XatieSaveSuccess).displayName, '席帖-20261228-130507.png');
      expect(fake.saveCalls.single.displayName, '席帖-20261228-130507.png');
      expect(File(fake.saveCalls.single.path).existsSync(), isFalse);

      final shared = await service.share(prepared);
      expect(shared, isA<XatieShareSucceeded>());
      expect(fake.shareCalls.single, endsWith('席帖-20261228-130507.png'));
      expect(File(fake.shareCalls.single).existsSync(), isFalse);
    });

    test('save/share 内部异常被兜成 saveFailed / shareFailed', () async {
      final prepared = XatiePrepared(
        data: XatieCardData.fromShop(shop(note: ''), variant: XatieVariant.noPhoto),
        pngBytes: _fixture(),
        layout: computeXatieLayout(XatieCardData.fromShop(shop(note: ''), variant: XatieVariant.noPhoto)),
      );
      final fake = _FakePlatform(
        onSave: (path, name) async => throw StateError('save boom'),
        onShare: (path) async => throw StateError('share boom'),
      );
      final service = XatieService(platform: fake, tempRootProvider: () async => tempRoot);
      final saved = await service.save(prepared);
      expect((saved as XatieSaveFailed).failure.code, XatieFailureCode.saveFailed);
      final shared = await service.share(prepared);
      expect((shared as XatieShareFailed).failure.code, XatieFailureCode.shareFailed);
      expect(Directory(p('xatie_tmp')).listSync(), isEmpty);
      expect(Directory(p('xatie_share')).listSync(), isEmpty);
    });
  });

  group('XatieFonts', () {
    test('两套 OFL 字体可从 asset bundle 加载，重复 ensureLoaded 幂等', () async {
      await XatieFonts.ensureLoaded();
      await XatieFonts.ensureLoaded();
      expect(XatieFonts.serifAsset, 'assets/fonts/NotoSerifSC-VF.ttf');
      expect(XatieFonts.kaiAsset, 'assets/fonts/LXGWWenKai-Regular.ttf');
    });
  });
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  return frame.image;
}

class _ThrowingSource implements XatiePhotoSource {
  @override
  Future<XatiePhotoResult> load(String? reference) async {
    throw StateError('source boom');
  }
}

class _FixedSource implements XatiePhotoSource {
  _FixedSource(this.image);
  final ui.Image image;
  @override
  Future<XatiePhotoResult> load(String? reference) async => XatiePhotoReady(image);
}
