// N3 席帖校验器复验：独立合成 PNG 字节，逐条核对成品校验器的承诺。
// 只测成品校验器；真实的存/享路径与并发回归在 n3_xatie_io_test.dart。
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/xatie/xatie_png.dart';

import 'support/xatie_png_lab.dart';
import 'support/xatie_zlib_lab.dart';

Uint8List _grow(List<int> bytes, List<int> extra) {
  final out = Uint8List(bytes.length + extra.length);
  out.setRange(0, bytes.length, bytes);
  out.setRange(bytes.length, out.length, extra);
  return out;
}

Uint8List _flip(List<int> bytes, int index, int mask) {
  final out = Uint8List.fromList(bytes);
  out[index] ^= mask;
  return out;
}

Uint8List _pngFromCompressed(
  Uint8List compressed, {
  int colorType = 2,
  List<Uint8List> preIdat = const <Uint8List>[],
  List<Uint8List> postIdat = const <Uint8List>[],
  bool iend = true,
}) =>
    xatieAssemble(
      ihdr: xatieIhdrChunk(colorType: colorType),
      preIdat: preIdat,
      idats: <Uint8List>[xatieChunk('IDAT', compressed)],
      postIdat: postIdat,
      iend: iend,
    );

void _expectRejected(Map<String, Uint8List> cases) {
  for (final MapEntry<String, Uint8List> entry in cases.entries) {
    expect(
      isValidXatiePng(entry.value),
      isFalse,
      reason: '应拒绝：${entry.key}（${entry.value.length} 字节）',
    );
  }
}

final Uint8List _rawRgb = xatieRawRgb();
final Uint8List _zRgb = xatieZlib(_rawRgb);
final Uint8List _ihdrRgb = xatieIhdrChunk(colorType: 2);
final Uint8List _idatRgb = xatieChunk('IDAT', _zRgb);
final Uint8List _validRgb = xatieValidRgb();
final Uint8List _rawRgba = xatieFilterRgba(
  xatieRgbaPixels(),
  List<int>.generate(xatieLabHeight, (int y) => y % 5),
);
final Uint8List _zRgba = xatieZlib(_rawRgba);
final Uint8List _validRgba = _pngFromCompressed(_zRgba, colorType: 6);
final int _adlerRgb = xatieAdler32(_rawRgb);
final int _adlerRgba = xatieAdler32(_rawRgba);

// 手写 deflate/zlib 夹具（见 support/xatie_zlib_lab.dart）：真实编码器不会产出的合法块型与位级坏流。
final Uint8List _rawStoredRgb = xatieRawDeflateStored(_rawRgb);
final Uint8List _zStoredRgb = xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb);
final Uint8List _rawFixedRgb = xatieRawDeflateFixed(_rawRgb);
final Uint8List _zFixedRgb = xatieZlibWrapRaw(_rawFixedRgb, _adlerRgb);
final Uint8List _zFixedRgba = xatieZlibWrapRaw(
  xatieRawDeflateFixed(_rawRgba),
  _adlerRgba,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('有效成品：应接受', () {
    test('真实成品夹具与合成 RGB（五种滤镜轮转）', () {
      final real = File('test/fixtures/xatie/valid_1080x1440.png').readAsBytesSync();
      expect(isValidXatiePng(real), isTrue, reason: '真实成品夹具');
      expect(isValidXatiePng(_validRgb), isTrue, reason: '合成 RGB：滤镜 0..4 轮转');
    });

    test('RGBA 渐变、alpha 全 255、五种滤镜轮转', () {
      expect(isValidXatiePng(_validRgba), isTrue);
    });

    test('IDAT 前允许合法 PLTE（RGB 1 色 / 256 色，RGBA 1 色）', () {
      final one = xatieChunk('PLTE', <int>[1, 2, 3]);
      final full = xatieChunk('PLTE', List<int>.filled(768, 7));
      expect(isValidXatiePng(_pngFromCompressed(_zRgb, preIdat: <Uint8List>[one])), isTrue);
      expect(isValidXatiePng(_pngFromCompressed(_zRgb, preIdat: <Uint8List>[full])), isTrue);
      expect(
        isValidXatiePng(_pngFromCompressed(_zRgba, colorType: 6, preIdat: <Uint8List>[one])),
        isTrue,
      );
    });

    test('已验 CRC 的合法辅助块可在 IDAT 前后；允许未知非关键字母块', () {
      final text = xatieChunk('tEXt', 'k\u0000v'.codeUnits);
      final unknownAncillary = xatieChunk('aBCD', <int>[9, 8, 7]);
      expect(isValidXatiePng(_pngFromCompressed(_zRgb, preIdat: <Uint8List>[text])), isTrue);
      expect(isValidXatiePng(_pngFromCompressed(_zRgb, postIdat: <Uint8List>[text])), isTrue);
      expect(
        isValidXatiePng(_pngFromCompressed(_zRgb, preIdat: <Uint8List>[unknownAncillary])),
        isTrue,
      );
      expect(
        isValidXatiePng(_pngFromCompressed(_zRgb, postIdat: <Uint8List>[unknownAncillary])),
        isTrue,
      );
    });

    test('连续多块 IDAT 拼接后完整校验', () {
      final a = _zRgb.length ~/ 3;
      final b = _zRgb.length * 2 ~/ 3;
      final split = xatieAssemble(
        ihdr: _ihdrRgb,
        idats: <Uint8List>[
          xatieChunk('IDAT', Uint8List.sublistView(_zRgb, 0, a)),
          xatieChunk('IDAT', Uint8List.sublistView(_zRgb, a, b)),
          xatieChunk('IDAT', Uint8List.sublistView(_zRgb, b)),
        ],
      );
      expect(isValidXatiePng(split), isTrue);
    });
  });

  group('PNG 封装、CRC 与块规则：应拒绝', () {
    test('坏签名、截断、缺 IEND、IEND 后尾随、关键块 CRC 错', () {
      _expectRejected(<String, Uint8List>{
        '空字节': Uint8List(0),
        '只有签名': Uint8List.fromList(xatiePngSignature),
        '签名首字节错': _grow(<int>[0], Uint8List.sublistView(_validRgb, 1)),
        '33 字节伪造头': xatieAssemble(ihdr: _ihdrRgb, iend: false),
        '截断到中段': Uint8List.sublistView(_validRgb, 0, _validRgb.length ~/ 2),
        '截掉尾部 5 字节': Uint8List.sublistView(_validRgb, 0, _validRgb.length - 5),
        '去掉 IEND': Uint8List.sublistView(_validRgb, 0, _validRgb.length - 12),
        'IEND 后尾随 1 字节': xatieValidRgb(tail: <int>[0]),
        'IEND 后追加一整块': _grow(_validRgb, xatieChunk('tEXt', <int>[65])),
        'IHDR CRC 错': xatieAssemble(
          ihdr: xatieChunk('IHDR', xatieIhdrBytes(), crcXor: 1),
          idats: <Uint8List>[_idatRgb],
        ),
        'IDAT CRC 错': xatieAssemble(
          ihdr: _ihdrRgb,
          idats: <Uint8List>[xatieChunk('IDAT', _zRgb, crcXor: 1)],
        ),
        'IEND CRC 错': _pngFromCompressed(
          _zRgb,
          postIdat: <Uint8List>[xatieChunk('IEND', const <int>[], crcXor: 1)],
          iend: false,
        ),
      });
    });

    test('IHDR 位置、长度、尺寸、位深、色型、压缩/滤镜/隔行标志', () {
      Uint8List withHeader(Uint8List header) => xatieAssemble(ihdr: header, idats: <Uint8List>[_idatRgb]);
      _expectRejected(<String, Uint8List>{
        '首块不是 IHDR': xatieAssemble(
          preIdat: <Uint8List>[xatieChunk('tEXt', 'k\u0000v'.codeUnits), _idatRgb],
        ),
        'IHDR 重复': xatieAssemble(ihdr: _ihdrRgb, preIdat: <Uint8List>[_ihdrRgb, _idatRgb]),
        'IHDR 长度 12': xatieAssemble(
          ihdr: xatieChunk('IHDR', xatieIhdrBytes().sublist(0, 12)),
          idats: <Uint8List>[_idatRgb],
        ),
        '宽 1079': withHeader(xatieIhdrChunk(width: 1079)),
        '宽 1081': withHeader(xatieIhdrChunk(width: 1081)),
        '高 1439': withHeader(xatieIhdrChunk(height: 1439)),
        '高 1441': withHeader(xatieIhdrChunk(height: 1441)),
        '位深 16': withHeader(xatieIhdrChunk(bitDepth: 16)),
        '色型 0（灰度）': withHeader(xatieIhdrChunk(colorType: 0)),
        '色型 3（索引色）': withHeader(xatieIhdrChunk(colorType: 3)),
        '色型 4（灰度+alpha）': withHeader(xatieIhdrChunk(colorType: 4)),
        'compression=1': withHeader(xatieIhdrChunk(compression: 1)),
        'filter=1': withHeader(xatieIhdrChunk(filter: 1)),
        'interlace=1': withHeader(xatieIhdrChunk(interlace: 1)),
      });
    });

    test('PLTE 长度/位置/重复、tRNS、未知关键块、坏 CRC、非字母块类型', () {
      final plte = xatieChunk('PLTE', <int>[1, 2, 3]);
      _expectRejected(<String, Uint8List>{
        'PLTE 长度 0': _pngFromCompressed(_zRgb, preIdat: <Uint8List>[xatieChunk('PLTE', const <int>[])]),
        'PLTE 长度 2': _pngFromCompressed(_zRgb, preIdat: <Uint8List>[xatieChunk('PLTE', <int>[1, 2])]),
        'PLTE 长度 4': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('PLTE', <int>[1, 2, 3, 4])],
        ),
        'PLTE 长度 771': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('PLTE', List<int>.filled(771, 0))],
        ),
        'PLTE 在 IDAT 后': _pngFromCompressed(_zRgb, postIdat: <Uint8List>[plte]),
        'PLTE 重复': _pngFromCompressed(_zRgb, preIdat: <Uint8List>[plte, plte]),
        'tRNS 在 IDAT 前': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('tRNS', List<int>.filled(6, 0))],
        ),
        'tRNS 在 IDAT 后': _pngFromCompressed(
          _zRgb,
          postIdat: <Uint8List>[xatieChunk('tRNS', List<int>.filled(6, 0))],
        ),
        '未知关键块在 IDAT 前': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('ABCD', <int>[1])],
        ),
        '未知关键块在 IDAT 后': _pngFromCompressed(
          _zRgb,
          postIdat: <Uint8List>[xatieChunk('ABCD', <int>[1])],
        ),
        '未知辅助块 CRC 错': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('aBCD', <int>[9, 8, 7], crcXor: 1)],
        ),
        '块类型含数字': _pngFromCompressed(
          _zRgb,
          preIdat: <Uint8List>[xatieChunk('ID1T', <int>[0])],
        ),
      });
    });

    test('无 IDAT、空 IDAT、IDAT 不连续、IEND 非零', () {
      final half = _zRgb.length ~/ 2;
      final first = xatieChunk('IDAT', Uint8List.sublistView(_zRgb, 0, half));
      final second = xatieChunk('IDAT', Uint8List.sublistView(_zRgb, half));
      _expectRejected(<String, Uint8List>{
        '只有 IHDR 和 IEND': xatieAssemble(ihdr: _ihdrRgb),
        '唯一 IDAT 长度为 0': _pngFromCompressed(Uint8List(0)),
        'IDAT 之间夹辅助块': xatieAssemble(
          ihdr: _ihdrRgb,
          preIdat: <Uint8List>[first, xatieChunk('tEXt', <int>[65])],
          idats: <Uint8List>[second],
        ),
        'IDAT 之间夹未知关键块': xatieAssemble(
          ihdr: _ihdrRgb,
          preIdat: <Uint8List>[first, xatieChunk('ABCD', const <int>[])],
          idats: <Uint8List>[second],
        ),
        'IEND 长度非零': _pngFromCompressed(
          _zRgb,
          postIdat: <Uint8List>[xatieChunk('IEND', <int>[0])],
          iend: false,
        ),
      });
    });

    test('RGB 解压长度短/长、滤镜值超出 0..4', () {
      const rowBytes = 1 + xatieLabWidth * 3;
      final badLast = Uint8List.fromList(_rawRgb);
      badLast[(xatieLabHeight - 1) * rowBytes] = 5;
      final badMid = Uint8List.fromList(_rawRgb);
      badMid[720 * rowBytes] = 255;
      _expectRejected(<String, Uint8List>{
        'RGB 短 1 字节': _pngFromCompressed(
          xatieZlib(Uint8List.sublistView(_rawRgb, 0, _rawRgb.length - 1)),
        ),
        'RGB 短一整行': _pngFromCompressed(
          xatieZlib(Uint8List.sublistView(_rawRgb, 0, _rawRgb.length - rowBytes)),
        ),
        'RGB 长 1 字节': _pngFromCompressed(xatieZlib(_grow(_rawRgb, <int>[0]))),
        'RGB 长一整行': _pngFromCompressed(
          xatieZlib(_grow(_rawRgb, List<int>.filled(rowBytes, 0))),
        ),
        'RGB 末行滤镜 5': _pngFromCompressed(xatieZlib(badLast)),
        'RGB 中行滤镜 255': _pngFromCompressed(xatieZlib(badMid)),
      });
    });

    test('RGBA 解压长度短/长、滤镜值超出 0..4', () {
      const rowBytes = 1 + xatieLabWidth * 4;
      final badLast = Uint8List.fromList(_rawRgba);
      badLast[(xatieLabHeight - 1) * rowBytes] = 5;
      _expectRejected(<String, Uint8List>{
        'RGBA 短 1 字节': _pngFromCompressed(
          xatieZlib(Uint8List.sublistView(_rawRgba, 0, _rawRgba.length - 1)),
          colorType: 6,
        ),
        'RGBA 长 1 字节': _pngFromCompressed(
          xatieZlib(_grow(_rawRgba, <int>[0])),
          colorType: 6,
        ),
        'RGBA 末行滤镜 5': _pngFromCompressed(xatieZlib(badLast), colorType: 6),
      });
    });

    test('RGBA alpha 只要有一像素不是 255 即拒绝（覆盖滤镜 0..4 与首末像素）', () {
      const badAlpha = <int>[
        0, // 第 0 行第 0 列，滤镜 0，左上边界
        1081, // 第 1 行第 1 列，滤镜 1
        2 * xatieLabWidth + 777, // 第 2 行中间，滤镜 2
        3 * xatieLabWidth + xatieLabWidth - 1, // 第 3 行最右，滤镜 3
        1555199, // 最后一行最后一像素，滤镜 4
      ];
      for (var filter = 0; filter < 5; filter++) {
        final pixels = xatieRgbaPixels(badAlphaAt: badAlpha[filter], badAlphaValue: 254);
        final raw = xatieFilterRgba(
          pixels,
          List<int>.generate(xatieLabHeight, (int y) => y % 5),
        );
        final png = _pngFromCompressed(xatieZlib(raw), colorType: 6);
        expect(
          isValidXatiePng(png),
          isFalse,
          reason: '像素 ${badAlpha[filter]}（所在行滤镜 $filter）alpha=254 应被拒',
        );
      }
    });

    test('zlib 头坏、Adler 校验坏、从中间截断、缺尾 6 字节以上', () {
      final badHeader = Uint8List.fromList(_zRgb);
      badHeader[0] ^= 1;
      final badAdler = Uint8List.fromList(_zRgb);
      badAdler[badAdler.length - 1] ^= 1;
      final badRgbaAdler = Uint8List.fromList(_zRgba);
      badRgbaAdler[badRgbaAdler.length - 1] ^= 1;
      _expectRejected(<String, Uint8List>{
        'zlib 头损坏': _pngFromCompressed(badHeader),
        'zlib Adler 末字节损坏': _pngFromCompressed(badAdler),
        'RGBA zlib Adler 末字节损坏': _pngFromCompressed(badRgbaAdler, colorType: 6),
        'zlib 从中间截断': _pngFromCompressed(
          Uint8List.sublistView(_zRgb, 0, _zRgb.length ~/ 2),
        ),
        'RGBA zlib 从中间截断': _pngFromCompressed(
          Uint8List.sublistView(_zRgba, 0, _zRgba.length ~/ 2),
          colorType: 6,
        ),
        'zlib 缺尾 6 字节': _pngFromCompressed(
          Uint8List.sublistView(_zRgb, 0, _zRgb.length - 6),
        ),
        'zlib 缺尾 8 字节': _pngFromCompressed(
          Uint8List.sublistView(_zRgb, 0, _zRgb.length - 8),
        ),
      });
    });
  });

  group('AY-007 复验：zlib 流必须恰好消费完、Adler 完整、输出恰好（应拒绝）', () {
    test('尾随字节：DE AD BE EF、全零、1/2/3/5 字节，RGB / RGBA / stored / fixed 均拒', () {
      _expectRejected(<String, Uint8List>{
        'RGB + DE AD BE EF': _pngFromCompressed(_grow(_zRgb, <int>[0xDE, 0xAD, 0xBE, 0xEF])),
        'RGB + 00 00 00 00': _pngFromCompressed(_grow(_zRgb, <int>[0, 0, 0, 0])),
        'RGB + 1 字节 00': _pngFromCompressed(_grow(_zRgb, <int>[0])),
        'RGB + 1 字节 01': _pngFromCompressed(_grow(_zRgb, <int>[1])),
        'RGB + 1 字节 FF': _pngFromCompressed(_grow(_zRgb, <int>[0xFF])),
        'RGB + 2 字节 00 00': _pngFromCompressed(_grow(_zRgb, <int>[0, 0])),
        'RGB + 3 字节 00 00 00': _pngFromCompressed(_grow(_zRgb, <int>[0, 0, 0])),
        'RGB + 5 字节 01..05': _pngFromCompressed(_grow(_zRgb, <int>[1, 2, 3, 4, 5])),
        'RGB + 100 字节全零': _pngFromCompressed(_grow(_zRgb, List<int>.filled(100, 0))),
        'RGBA + 01 02 03 04': _pngFromCompressed(_grow(_zRgba, <int>[1, 2, 3, 4]), colorType: 6),
        'RGBA + DE AD BE EF': _pngFromCompressed(
          _grow(_zRgba, <int>[0xDE, 0xAD, 0xBE, 0xEF]),
          colorType: 6,
        ),
        'RGBA + 00 00 00 00': _pngFromCompressed(_grow(_zRgba, <int>[0, 0, 0, 0]), colorType: 6),
        'RGBA + 1 字节 00': _pngFromCompressed(_grow(_zRgba, <int>[0]), colorType: 6),
        'RGBA + 1 字节 FF': _pngFromCompressed(_grow(_zRgba, <int>[0xFF]), colorType: 6),
        'stored RGB + 1 字节 00': _pngFromCompressed(_grow(_zStoredRgb, <int>[0])),
        'stored RGB + 1 字节 FF': _pngFromCompressed(_grow(_zStoredRgb, <int>[0xFF])),
        'fixed RGB + 1 字节 00': _pngFromCompressed(_grow(_zFixedRgb, <int>[0])),
        'fixed RGB + 1 字节 FF': _pngFromCompressed(_grow(_zFixedRgb, <int>[0xFF])),
      });
    });

    test('第二段完整 zlib 流、第二段后再加 0、截断的第二段均拒', () {
      _expectRejected(<String, Uint8List>{
        'RGB 两段完整 zlib 串联': _pngFromCompressed(_grow(_zRgb, _zRgb)),
        'RGB 第二段完整流后再加 0': _pngFromCompressed(_grow(_grow(_zRgb, _zRgb), <int>[0])),
        'RGB + 第二段 RGBA zlib': _pngFromCompressed(_grow(_zRgb, _zRgba)),
        'RGBA 两段完整 zlib 串联': _pngFromCompressed(_grow(_zRgba, _zRgba), colorType: 6),
        'RGBA 第二段完整流后再加 0': _pngFromCompressed(
          _grow(_grow(_zRgba, _zRgba), <int>[0]),
          colorType: 6,
        ),
        'RGBA + 第二段 RGB zlib': _pngFromCompressed(_grow(_zRgba, _zRgb), colorType: 6),
        'stored RGB + 第二段真实 zlib': _pngFromCompressed(_grow(_zStoredRgb, _zRgb)),
        'fixed RGB + 第二段真实 zlib': _pngFromCompressed(_grow(_zFixedRgb, _zRgb)),
        'RGB + 第二段完整 zlib 的前 10 字节': _pngFromCompressed(
          _grow(_zRgb, Uint8List.sublistView(_zRgb, 0, 10)),
        ),
      });
    });

    test('缺尾 1–8 字节全拒：真实 RGB / RGBA zlib 流与手写 fixed 流', () {
      for (var cut = 1; cut <= 8; cut++) {
        expect(
          isValidXatiePng(_pngFromCompressed(Uint8List.sublistView(_zRgb, 0, _zRgb.length - cut))),
          isFalse,
          reason: 'RGB 真实 zlib 缺尾 $cut 字节',
        );
        expect(
          isValidXatiePng(
            _pngFromCompressed(
              Uint8List.sublistView(_zRgba, 0, _zRgba.length - cut),
              colorType: 6,
            ),
          ),
          isFalse,
          reason: 'RGBA 真实 zlib 缺尾 $cut 字节',
        );
        expect(
          isValidXatiePng(
            _pngFromCompressed(Uint8List.sublistView(_zFixedRgb, 0, _zFixedRgb.length - cut)),
          ),
          isFalse,
          reason: 'RGB 手写 fixed zlib 缺尾 $cut 字节',
        );
      }
    });

    test('Adler-32 四字节逐字节篡改一位、置零、空流值、真值 ±1 都拒', () {
      final Map<String, Uint8List> bad = <String, Uint8List>{};
      for (var i = 0; i < 4; i++) {
        bad['RGB Adler 尾第 ${i + 1} 字节翻转最低位'] = _pngFromCompressed(
          _flip(_zRgb, _zRgb.length - 4 + i, 1),
        );
        bad['RGBA Adler 尾第 ${i + 1} 字节翻转最低位'] = _pngFromCompressed(
          _flip(_zRgba, _zRgba.length - 4 + i, 1),
          colorType: 6,
        );
      }
      bad['RGB Adler 置零'] = _pngFromCompressed(
        Uint8List.fromList(_zRgb)..fillRange(_zRgb.length - 4, _zRgb.length, 0),
      );
      bad['RGB Adler 写成空流校验值 00000001'] = _pngFromCompressed(
        Uint8List.fromList(_zRgb)..setRange(_zRgb.length - 4, _zRgb.length, <int>[0, 0, 0, 1]),
      );
      bad['RGB Adler 真值 +1'] = _pngFromCompressed(
        xatieZlibWrapRaw(
          Uint8List.sublistView(_zRgb, 2, _zRgb.length - 4),
          (_adlerRgb + 1) & 0xFFFFFFFF,
        ),
      );
      bad['RGB Adler 真值 -1'] = _pngFromCompressed(
        xatieZlibWrapRaw(
          Uint8List.sublistView(_zRgb, 2, _zRgb.length - 4),
          (_adlerRgb - 1) & 0xFFFFFFFF,
        ),
      );
      bad['stored RGB Adler 末字节翻转最低位'] = _pngFromCompressed(
        _flip(_zStoredRgb, _zStoredRgb.length - 1, 1),
      );
      bad['fixed RGB Adler 末字节翻转最低位'] = _pngFromCompressed(
        _flip(_zFixedRgb, _zFixedRgb.length - 1, 1),
      );
      _expectRejected(bad);
    });

    test('zlib 头：CINFO>7、CM 非 8、FCHECK 错、FDICT、裸 deflate 全拒', () {
      _expectRejected(<String, Uint8List>{
        'CINFO=8 的 stored RGB 流': _pngFromCompressed(
          xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb, cmf: 0x88),
        ),
        'CINFO=15 的 stored RGB 流': _pngFromCompressed(
          xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb, cmf: 0xF8),
        ),
        'CM=9 的 stored RGB 流': _pngFromCompressed(
          xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb, cmf: 0x79),
        ),
        'FCHECK 错（真实 zlib 流）': _pngFromCompressed(_flip(_zRgb, 1, 0x01)),
        'FCHECK 错（stored 流）': _pngFromCompressed(_flip(_zStoredRgb, 1, 0x01)),
        'FDICT 置位并带 DICTID（stored 流）': _pngFromCompressed(
          xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb, fdict: true),
        ),
        'FDICT 置位（真实流 deflate 体）': _pngFromCompressed(
          xatieZlibWrapRaw(
            Uint8List.sublistView(_zRgb, 2, _zRgb.length - 4),
            _adlerRgb,
            fdict: true,
          ),
        ),
        '裸 deflate（stored）': _pngFromCompressed(_rawStoredRgb),
        '裸 deflate（fixed）': _pngFromCompressed(_rawFixedRgb),
        '裸 deflate（真实 zlib 编码器的 raw 输出）': _pngFromCompressed(
          Uint8List.fromList(ZLibEncoder(raw: true).convert(_rawRgb)),
        ),
      });
    });

    test('deflate 坏块：BTYPE=3、stored NLEN 错、固定块距离越界、缺 EOB、非末尾块后无后续', () {
      _expectRejected(<String, Uint8List>{
        'BTYPE=3 保留值': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateReservedBtype(), _adlerRgb),
        ),
        'stored 多块仅末块 NLEN 错': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateStoredBadNlenLast(_rawRgb), _adlerRgb),
        ),
        'fixed 距离 1 但历史为空': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateFixedDistanceTooFar(), xatieAdler32(const <int>[])),
        ),
        'fixed 缺 EOB': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateFixed(_rawRgb, eob: false), _adlerRgb),
        ),
        'fixed BFINAL=0 后没有后续块': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateFixed(_rawRgb, finalBlock: false), _adlerRgb),
        ),
      });
    });

    test('解压输出超长/不足与解压炸弹：真实 zlib、stored、fixed 一律拒绝', () {
      final Uint8List shortRgb = Uint8List.sublistView(_rawRgb, 0, _rawRgb.length - 1);
      final Uint8List longRgb = _grow(_rawRgb, <int>[0]);
      final Uint8List shortRgba = Uint8List.sublistView(_rawRgba, 0, _rawRgba.length - 1);
      final Uint8List longRgba = _grow(_rawRgba, <int>[0]);
      final Uint8List longFixedRgb = _grow(_rawRgb, <int>[0]);
      _expectRejected(<String, Uint8List>{
        'RGB 真实 zlib 短 1 字节': _pngFromCompressed(xatieZlib(shortRgb)),
        'RGB 真实 zlib 长 1 字节': _pngFromCompressed(xatieZlib(longRgb)),
        'RGBA 真实 zlib 短 1 字节': _pngFromCompressed(xatieZlib(shortRgba), colorType: 6),
        'RGBA 真实 zlib 长 1 字节': _pngFromCompressed(xatieZlib(longRgba), colorType: 6),
        'RGB stored 短 1 字节': _pngFromCompressed(xatieZlibStored(shortRgb)),
        'RGB stored 长 1 字节': _pngFromCompressed(xatieZlibStored(longRgb)),
        'RGB fixed 长 1 字节': _pngFromCompressed(
          xatieZlibWrapRaw(xatieRawDeflateFixed(longFixedRgb), xatieAdler32(longFixedRgb)),
        ),
        'RGB 真实 zlib 多解出 32 MiB（解压炸弹）': _pngFromCompressed(
          xatieZlib(_grow(_rawRgb, Uint8List(32 * 1024 * 1024))),
        ),
        'RGB 压缩流配 RGBA 色型声明（输出不足）': _pngFromCompressed(_zRgb, colorType: 6),
      });
    });
  });

  group('AY-007 复验：合法 exotic zlib 流不得误杀（应接受）', () {
    test('stored 块：多块 RGB、RGBA，以及 CINFO=0/1 小窗口声明的合法 stored 流', () {
      expect(isValidXatiePng(_pngFromCompressed(_zStoredRgb)), isTrue, reason: 'stored RGB 多块');
      final Uint8List zStoredRgba = xatieZlibWrapRaw(xatieRawDeflateStored(_rawRgba), _adlerRgba);
      expect(isValidXatiePng(_pngFromCompressed(zStoredRgba, colorType: 6)), isTrue, reason: 'stored RGBA 多块');
      for (final int cmf in <int>[0x08, 0x18]) {
        expect(
          isValidXatiePng(_pngFromCompressed(xatieZlibWrapRaw(_rawStoredRgb, _adlerRgb, cmf: cmf))),
          isTrue,
          reason: 'CINFO=${cmf >> 4} 的合法 stored 流不含距离引用，应接受',
        );
      }
    });

    test('固定 Huffman 码表：字面量流 RGB / RGBA，末字节填充位全 1 合法', () {
      expect(isValidXatiePng(_pngFromCompressed(_zFixedRgb)), isTrue, reason: 'fixed RGB');
      final Uint8List pad1 = xatieRawDeflateFixed(_rawRgb, padBit: 1);
      expect(
        isValidXatiePng(_pngFromCompressed(xatieZlibWrapRaw(pad1, _adlerRgb))),
        isTrue,
        reason: 'fixed RGB 末尾填充位为 1 的合法流',
      );
      expect(isValidXatiePng(_pngFromCompressed(_zFixedRgba, colorType: 6)), isTrue, reason: 'fixed RGBA');
    });

    test('混合块与位对齐：空 stored→fixed、fixed→空 stored、fixed 流拆成两块连续 IDAT', () {
      expect(
        isValidXatiePng(
          _pngFromCompressed(xatieZlibWrapRaw(xatieRawDeflateEmptyStoredThenFixed(_rawRgb), _adlerRgb)),
        ),
        isTrue,
        reason: '空非末尾 stored 块后接 fixed 块',
      );
      expect(
        isValidXatiePng(
          _pngFromCompressed(xatieZlibWrapRaw(xatieRawDeflateFixedThenEmptyStored(_rawRgb), _adlerRgb)),
        ),
        isTrue,
        reason: 'fixed 块后接空末尾 stored 块，stored 头对齐填充位为 1',
      );
      final int half = _zFixedRgb.length ~/ 2;
      final Uint8List split = xatieAssemble(
        ihdr: _ihdrRgb,
        idats: <Uint8List>[
          xatieChunk('IDAT', Uint8List.sublistView(_zFixedRgb, 0, half)),
          xatieChunk('IDAT', Uint8List.sublistView(_zFixedRgb, half)),
        ],
      );
      expect(isValidXatiePng(split), isTrue, reason: 'fixed zlib 流拆成两块连续 IDAT');
    });
  });

  group('AY-007 修复回归证据：校验器与真实 Flutter 引擎口径一致', () {
    test('缺尾 1–8 字节校验器全拒；缺尾 1 字节真实 Flutter 引擎解码失败', () async {
      for (var cut = 1; cut <= 8; cut++) {
        expect(
          isValidXatiePng(_pngFromCompressed(Uint8List.sublistView(_zRgb, 0, _zRgb.length - cut))),
          isFalse,
          reason: '缺尾 $cut 字节应被拒绝',
        );
      }
      final Uint8List truncated = _pngFromCompressed(
        Uint8List.sublistView(_zRgb, 0, _zRgb.length - 1),
      );
      expect(isValidXatiePng(truncated), isFalse, reason: 'AY-007 已修：缺尾 1 字节不得放行');
      Object? decodeError;
      var decoded = false;
      try {
        final codec = await ui.instantiateImageCodec(truncated);
        final frame = await codec.getNextFrame();
        frame.image.dispose();
        codec.dispose();
        decoded = true;
      } catch (error) {
        decodeError = error;
      }
      expect(decoded, isFalse, reason: '这张缺尾图本身不是可解码成品');
      expect(decodeError, isNotNull);
    });
  });
}
