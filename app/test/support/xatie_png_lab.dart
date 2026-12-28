// 独立验收用：合成 1080×1440 PNG 的字节级夹具（只给验收测试用，不是生产代码）。
// 可按需生成合法 RGB / RGBA 成品，或逐项注入块、CRC、zlib、滤镜、alpha 异常。
import 'dart:io';
import 'dart:typed_data';

const int xatieLabWidth = 1080;
const int xatieLabHeight = 1440;

const List<int> xatiePngSignature = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
];

final Uint32List _crcTable = () {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}();

int xatieCrc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final byte in bytes) {
    c = _crcTable[(c ^ byte) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List xatieConcat(List<List<int>> parts) {
  final out = BytesBuilder(copy: false);
  for (final part in parts) {
    out.add(part);
  }
  return out.takeBytes();
}

/// 标准 PNG 块：4 字节大端长度 + 4 字节类型 + 数据 + 4 字节 CRC（覆盖类型+数据）。
/// [crcXor] 非 0 时故意写错 CRC。
Uint8List xatieChunk(String type, List<int> data, {int crcXor = 0}) {
  final bytes = Uint8List(12 + data.length);
  final view = ByteData.sublistView(bytes);
  view.setUint32(0, data.length, Endian.big);
  bytes.setRange(4, 8, type.codeUnits);
  bytes.setRange(8, 8 + data.length, data);
  final crc = xatieCrc32(Uint8List.sublistView(bytes, 4, 8 + data.length));
  view.setUint32(8 + data.length, crc ^ crcXor, Endian.big);
  return bytes;
}

Uint8List xatieIhdrBytes({
  int width = xatieLabWidth,
  int height = xatieLabHeight,
  int bitDepth = 8,
  int colorType = 2,
  int compression = 0,
  int filter = 0,
  int interlace = 0,
}) {
  final data = Uint8List(13);
  final view = ByteData.sublistView(data);
  view.setUint32(0, width, Endian.big);
  view.setUint32(4, height, Endian.big);
  data[8] = bitDepth;
  data[9] = colorType;
  data[10] = compression;
  data[11] = filter;
  data[12] = interlace;
  return data;
}

Uint8List xatieIhdrChunk({
  int width = xatieLabWidth,
  int height = xatieLabHeight,
  int bitDepth = 8,
  int colorType = 2,
  int compression = 0,
  int filter = 0,
  int interlace = 0,
}) =>
    xatieChunk(
      'IHDR',
      xatieIhdrBytes(
        width: width,
        height: height,
        bitDepth: bitDepth,
        colorType: colorType,
        compression: compression,
        filter: filter,
        interlace: interlace,
      ),
    );

Uint8List xatieZlib(List<int> raw) =>
    Uint8List.fromList(ZLibEncoder(level: 6).convert(raw));

/// 把若干块拼成完整 PNG 字节流。顺序完全由参数决定，测试可注入任意偏差。
Uint8List xatieAssemble({
  Uint8List? ihdr,
  List<Uint8List> preIdat = const <Uint8List>[],
  List<Uint8List> idats = const <Uint8List>[],
  List<Uint8List> postIdat = const <Uint8List>[],
  bool iend = true,
  List<int> tail = const <int>[],
}) {
  final parts = <List<int>>[
    xatiePngSignature,
    ?ihdr,
    ...preIdat,
    ...idats,
    ...postIdat,
    if (iend) xatieChunk('IEND', const <int>[]),
    tail,
  ];
  return xatieConcat(parts);
}

/// 合法 RGB 扫描线：每行滤镜 0..4 轮转，像素全 0。RGB 无 alpha 通道，整张不透明。
Uint8List xatieRawRgb({int badFilterRow = -1, int badFilterValue = 5}) {
  const stride = xatieLabWidth * 3;
  const rowBytes = 1 + stride;
  final raw = Uint8List(xatieLabHeight * rowBytes);
  for (var y = 0; y < xatieLabHeight; y++) {
    raw[y * rowBytes] = y == badFilterRow ? badFilterValue : y % 5;
  }
  return raw;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

/// RGBA 未过滤像素：RGB 为合成渐变值，alpha 全 255；[badAlphaAt] 像素改成指定 alpha。
Uint8List xatieRgbaPixels({int badAlphaAt = -1, int badAlphaValue = 254}) {
  final pixels = Uint8List(xatieLabWidth * xatieLabHeight * 4);
  for (var i = 0, p = 0; i < xatieLabWidth * xatieLabHeight; i++, p += 4) {
    pixels[p] = (i * 13 + 7) & 0xFF;
    pixels[p + 1] = (i >> 3) & 0xFF;
    pixels[p + 2] = (i * 7) & 0xFF;
    pixels[p + 3] = i == badAlphaAt ? badAlphaValue : 255;
  }
  return pixels;
}

/// 按 PNG 规则把未过滤 RGBA 像素编码为扫描线；[filtersByRow] 长度须为 1440。
Uint8List xatieFilterRgba(Uint8List pixels, List<int> filtersByRow) {
  const bpp = 4;
  const stride = xatieLabWidth * bpp;
  const rowBytes = 1 + stride;
  final out = Uint8List(xatieLabHeight * rowBytes);
  for (var y = 0; y < xatieLabHeight; y++) {
    final f = filtersByRow[y];
    final outBase = y * rowBytes;
    final rowBase = y * stride;
    final prevBase = (y - 1) * stride;
    out[outBase] = f;
    for (var x = 0; x < stride; x++) {
      final raw = pixels[rowBase + x];
      final a = x >= bpp ? pixels[rowBase + x - bpp] : 0;
      final b = y > 0 ? pixels[prevBase + x] : 0;
      final c = (x >= bpp && y > 0) ? pixels[prevBase + x - bpp] : 0;
      final int predicted;
      switch (f) {
        case 0:
          predicted = 0;
        case 1:
          predicted = a;
        case 2:
          predicted = b;
        case 3:
          predicted = (a + b) >> 1;
        case 4:
          predicted = _paeth(a, b, c);
        default:
          throw ArgumentError.value(f, 'filtersByRow[$y]');
      }
      out[outBase + 1 + x] = (raw - predicted) & 0xFF;
    }
  }
  return out;
}

List<int> xatieRepeatFilter(int f) => List<int>.filled(xatieLabHeight, f);

/// RGB / RGBA 成品的标准 IDAT 块。
Uint8List xatieIdat(List<int> raw, {int crcXor = 0}) =>
    xatieChunk('IDAT', xatieZlib(raw), crcXor: crcXor);

/// 最简合法 RGB 成品：IEND 可选、可追加尾字节，便于做截断/尾随基线。
Uint8List xatieValidRgb({bool iend = true, List<int> tail = const <int>[]}) =>
    xatieAssemble(
      ihdr: xatieIhdrChunk(colorType: 2),
      idats: <Uint8List>[xatieIdat(xatieRawRgb())],
      iend: iend,
      tail: tail,
    );
