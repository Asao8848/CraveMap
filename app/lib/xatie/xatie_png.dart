import 'dart:typed_data';

import 'xatie_zlib.dart';

/// 席帖成品 PNG 的完整校验：不只看头，要把整条图片流走完。
///
/// 只收应用自己出的那一种成品：1080×1440、8 位、RGB（无 alpha 即不透明）
/// 或 RGBA（逐像素 alpha 全为 255）、非隔行、不含透明色键。
/// 逐块核对长度与 CRC，IDAT 拼接后严格解压（输入必须恰好被完整消费：缺尾、尾随字节、
/// 第二段流都拒，Adler-32 必须验到），核对解压长度、每行滤镜与不透明度。
/// 任何异常、截断、多余字节、伪造块一律返回 false，不抛出。
bool isValidXatiePng(Uint8List bytes) {
  try {
    return _validate(bytes);
  } catch (_) {
    return false;
  }
}

const int _width = 1080;
const int _height = 1440;

const List<int> _signature = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
];

bool _validate(Uint8List b) {
  if (b.length < 8) return false;
  for (var i = 0; i < 8; i++) {
    if (b[i] != _signature[i]) return false;
  }

  var offset = 8;
  var seenIhdr = false;
  var seenIdat = false;
  var idatClosed = false;
  var seenIend = false;
  var seenPlte = false;
  var colorType = -1;
  final idatParts = <Uint8List>[];
  var idatLength = 0;

  while (offset < b.length) {
    if (offset + 12 > b.length) return false;
    final len = _u32(b, offset);
    if (len > 0x7FFFFFFF) return false;
    final typeStart = offset + 4;
    final dataStart = offset + 8;
    final dataEnd = dataStart + len;
    final next = dataEnd + 4;
    if (dataEnd < dataStart || next > b.length) return false;

    for (var i = 0; i < 4; i++) {
      final c = b[typeStart + i];
      final upper = c >= 0x41 && c <= 0x5A;
      final lower = c >= 0x61 && c <= 0x7A;
      if (!upper && !lower) return false;
    }
    final type = String.fromCharCodes(b, typeStart, typeStart + 4);
    final storedCrc = _u32(b, dataEnd);
    if (_crc32(b, typeStart, dataEnd) != storedCrc) return false;

    if (!seenIhdr) {
      if (type != 'IHDR' || len != 13) return false;
      final width = _u32(b, dataStart);
      final height = _u32(b, dataStart + 4);
      final bitDepth = b[dataStart + 8];
      final ct = b[dataStart + 9];
      final compression = b[dataStart + 10];
      final filter = b[dataStart + 11];
      final interlace = b[dataStart + 12];
      if (width != _width || height != _height) return false;
      if (bitDepth != 8) return false;
      if (ct != 2 && ct != 6) return false;
      if (compression != 0 || filter != 0 || interlace != 0) return false;
      colorType = ct;
      seenIhdr = true;
      offset = next;
      continue;
    }

    if (type != 'IDAT' && seenIdat) idatClosed = true;

    switch (type) {
      case 'IHDR':
        return false;
      case 'IDAT':
        if (idatClosed) return false;
        idatParts.add(Uint8List.sublistView(b, dataStart, dataEnd));
        idatLength += len;
        seenIdat = true;
      case 'PLTE':
        if (seenIdat || seenPlte) return false;
        if (len < 3 || len > 768 || len % 3 != 0) return false;
        seenPlte = true;
      case 'tRNS':
        // 色键或调色板透明都会破坏「整张不透明」的成品约定。
        return false;
      case 'IEND':
        if (len != 0) return false;
        if (!seenIdat || next != b.length) return false;
        seenIend = true;
      default:
        final first = b[typeStart];
        final isCritical = first >= 0x41 && first <= 0x5A;
        // 未知关键块没法跳过理解，直接拒；辅助块已过 CRC，允许。
        if (isCritical) return false;
    }

    offset = next;
    if (seenIend) break;
  }

  if (!seenIhdr || !seenIdat || !seenIend || offset != b.length) return false;
  if (idatLength <= 0) return false;

  final channels = colorType == 6 ? 4 : 3;
  final stride = _width * channels;
  final expected = _height * (1 + stride);
  final compressed = Uint8List(idatLength);
  var cursor = 0;
  for (final part in idatParts) {
    compressed.setRange(cursor, cursor + part.length, part);
    cursor += part.length;
  }
  final raw = inflateZlibExact(compressed, expected);
  if (raw == null) return false;

  if (colorType == 2) {
    // 无 alpha 通道即整张不透明；只需每行滤镜在合法取值内。
    for (var y = 0; y < _height; y++) {
      if (raw[y * (1 + stride)] > 4) return false;
    }
    return true;
  }

  final prev = Uint8List(_width);
  final curr = Uint8List(_width);
  for (var y = 0; y < _height; y++) {
    final rowStart = y * (1 + stride);
    final filter = raw[rowStart];
    if (filter > 4) return false;
    final base = rowStart + 1;
    for (var x = 0; x < _width; x++) {
      final filt = raw[base + x * 4 + 3];
      final left = x > 0 ? curr[x - 1] : 0;
      final up = prev[x];
      final upLeft = x > 0 ? prev[x - 1] : 0;
      final int value;
      switch (filter) {
        case 0:
          value = filt;
        case 1:
          value = filt + left;
        case 2:
          value = filt + up;
        case 3:
          value = filt + ((left + up) >> 1);
        case 4:
          value = filt + _paeth(left, up, upLeft);
        default:
          return false;
      }
      final alpha = value & 0xFF;
      if (alpha != 255) return false;
      curr[x] = alpha;
    }
    prev.setAll(0, curr);
  }
  return true;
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

int _u32(Uint8List b, int at) =>
    (b[at] << 24) | (b[at + 1] << 16) | (b[at + 2] << 8) | b[at + 3];

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}

int _crc32(Uint8List b, int start, int end) {
  var c = 0xFFFFFFFF;
  for (var i = start; i < end; i++) {
    c = _crcTable[(c ^ b[i]) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
