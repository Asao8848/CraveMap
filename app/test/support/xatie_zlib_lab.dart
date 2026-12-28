// 独立验收用：手写 deflate / zlib 码流夹具（只给验收测试与探针用，不是生产代码）。
// 用来造真实 zlib 编码器不会产出的合法块型（stored / fixed / 混合块）和位级坏流，
// 逐条核对成品校验器的 zlib 消费边界。
import 'dart:typed_data';

/// RFC 1950 Adler-32（初始 a=1、b=0，模 65521，b 在高 16 位）。
int xatieAdler32(List<int> bytes) {
  var a = 1;
  var b = 0;
  for (final byte in bytes) {
    a = (a + byte) % 65521;
    b = (b + a) % 65521;
  }
  return ((b << 16) | a) & 0xFFFFFFFF;
}

class _XBitWriter {
  final BytesBuilder _out = BytesBuilder(copy: false);
  int _cur = 0;
  int _n = 0;

  /// 按 LSB-first 写入 [count] 位（deflate 的块头、长度、距离附加位）。
  void writeBits(int value, int count) {
    for (var i = 0; i < count; i++) {
      _cur |= ((value >> i) & 1) << _n;
      _n++;
      if (_n == 8) {
        _out.addByte(_cur);
        _cur = 0;
        _n = 0;
      }
    }
  }

  /// Huffman 码按 MSB-first 装进 LSB-first 的位流。
  void writeCode(int code, int len) {
    for (var i = len - 1; i >= 0; i--) {
      writeBits((code >> i) & 1, 1);
    }
  }

  /// 补齐到字节边界；[padBit] 为 0 或 1，填充位可任意（RFC 1951 3.2.3）。
  void align(int padBit) {
    if (_n == 0) return;
    if (padBit != 0) _cur |= ((1 << (8 - _n)) - 1) << _n;
    _out.addByte(_cur);
    _cur = 0;
    _n = 0;
  }

  /// 只在已对齐时直接吐原始字节（stored 块数据）。
  void addAligned(List<int> data) {
    if (_n != 0) throw StateError('未对齐');
    if (data.isNotEmpty) _out.add(data);
  }

  Uint8List take(int padBit) {
    align(padBit);
    return _out.takeBytes();
  }
}

void _writeFixedLiteral(_XBitWriter w, int sym) {
  if (sym <= 143) {
    w.writeCode(0x30 + sym, 8);
  } else if (sym <= 255) {
    w.writeCode(0x190 + sym - 144, 9);
  } else if (sym <= 279) {
    w.writeCode(sym - 256, 7);
  } else if (sym <= 287) {
    w.writeCode(0xC0 + sym - 280, 8);
  } else {
    throw ArgumentError.value(sym, 'sym');
  }
}

void _writeFixedBlockBody(_XBitWriter w, List<int> data, {bool eob = true}) {
  for (final byte in data) {
    _writeFixedLiteral(w, byte & 0xFF);
  }
  if (eob) _writeFixedLiteral(w, 256);
}

/// 固定 Huffman 块：只发字面量（不引用历史），每个字节走真实固定码表。
Uint8List xatieRawDeflateFixed(
  List<int> data, {
  bool finalBlock = true,
  bool eob = true,
  int padBit = 0,
}) {
  final w = _XBitWriter();
  w.writeBits(finalBlock ? 1 : 0, 1);
  w.writeBits(1, 2);
  _writeFixedBlockBody(w, data, eob: eob);
  return w.take(padBit);
}

/// 非末尾 stored 块（BFINAL=0、BTYPE=00、LEN=0）。
void _writeEmptyStoredHeader(_XBitWriter w, {required bool finalBlock, int padBit = 0}) {
  w.writeBits(finalBlock ? 1 : 0, 1);
  w.writeBits(0, 2);
  w.align(padBit);
  w.writeBits(0, 16); // LEN = 0
  w.writeBits(0xFFFF, 16); // NLEN = ~LEN
}

/// 合法 stored 块流（BTYPE=00 实义，不是 zlib 编码器的固定/动态块）。
Uint8List xatieRawDeflateStored(List<int> data) {
  final w = _XBitWriter();
  if (data.isEmpty) {
    _writeEmptyStoredHeader(w, finalBlock: true);
    return w.take(0);
  }
  var at = 0;
  while (at < data.length) {
    final end = at + 65535 < data.length ? at + 65535 : data.length;
    final chunk = data.sublist(at, end);
    final isLast = end == data.length;
    w.writeBits(isLast ? 1 : 0, 1);
    w.writeBits(0, 2);
    w.align(0);
    w.writeBits(chunk.length & 0xFFFF, 16);
    w.writeBits((~chunk.length) & 0xFFFF, 16);
    w.addAligned(chunk);
    at = end;
  }
  return w.take(0);
}

/// 合法混合块：先一个空的非末尾 stored 块，再一个末尾固定块。
Uint8List xatieRawDeflateEmptyStoredThenFixed(List<int> data) {
  final w = _XBitWriter();
  _writeEmptyStoredHeader(w, finalBlock: false);
  w.writeBits(1, 1);
  w.writeBits(1, 2);
  _writeFixedBlockBody(w, data);
  return w.take(0);
}

/// 合法混合块：先一个非末尾固定块，再一个末尾的空 stored 块（测位对齐）。
Uint8List xatieRawDeflateFixedThenEmptyStored(List<int> data) {
  final w = _XBitWriter();
  w.writeBits(0, 1);
  w.writeBits(1, 2);
  _writeFixedBlockBody(w, data);
  _writeEmptyStoredHeader(w, finalBlock: true, padBit: 1);
  return w.take(0);
}

/// 坏流：stored 块 LEN 与 NLEN 不再互补。
Uint8List xatieRawDeflateStoredBadNlen(List<int> data) {
  if (data.length > 65535) throw ArgumentError('夹具只接受单块');
  final w = _XBitWriter();
  w.writeBits(1, 1);
  w.writeBits(0, 2);
  w.align(0);
  w.writeBits(data.length, 16);
  w.writeBits(((~data.length) & 0xFFFF) ^ 1, 16);
  w.addAligned(data);
  return w.take(0);
}

/// 坏流：多块 stored 的完整长度数据，只有最后一个块的 NLEN 被改坏（单点故障）。
Uint8List xatieRawDeflateStoredBadNlenLast(List<int> data) {
  if (data.isEmpty) throw ArgumentError('夹具要求非空');
  final w = _XBitWriter();
  var at = 0;
  while (at < data.length) {
    final end = at + 65535 < data.length ? at + 65535 : data.length;
    final chunk = data.sublist(at, end);
    final isLast = end == data.length;
    w.writeBits(isLast ? 1 : 0, 1);
    w.writeBits(0, 2);
    w.align(0);
    w.writeBits(chunk.length & 0xFFFF, 16);
    var nlen = (~chunk.length) & 0xFFFF;
    if (isLast) nlen ^= 1;
    w.writeBits(nlen, 16);
    w.addAligned(chunk);
    at = end;
  }
  return w.take(0);
}

/// 坏流：BTYPE=11（保留值）。
Uint8List xatieRawDeflateReservedBtype() {
  final w = _XBitWriter();
  w.writeBits(1, 1);
  w.writeBits(3, 2);
  w.writeBits(0, 5);
  return w.take(0);
}

/// 坏流：固定块一上来就发长度 3 / 距离 1 的匹配，但历史输出为空（距离越界）。
Uint8List xatieRawDeflateFixedDistanceTooFar() {
  final w = _XBitWriter();
  w.writeBits(1, 1);
  w.writeBits(1, 2);
  _writeFixedLiteral(w, 257); // 长度码 257 → 长度 3，无附加位
  w.writeCode(0, 5); // 距离码 0 → 距离 1
  _writeFixedLiteral(w, 256);
  return w.take(0);
}

/// 组两字节 zlib 头：CMF/FLG，FCHECK 自动补齐；fdict 时置 FDICT 位。
int xatieZlibHeader(int cmf, {int flevel = 2, bool fdict = false}) {
  final base = ((flevel & 3) << 6) | (fdict ? 0x20 : 0);
  final mod = ((cmf << 8) | base) % 31;
  final fcheck = mod == 0 ? 0 : 31 - mod;
  return (cmf << 8) | base | fcheck;
}

/// 把裸 deflate 流封成 zlib：2 字节头 +（可选 DICTID）+ 裸流 + [adler] 大端尾。
Uint8List xatieZlibWrapRaw(
  Uint8List rawDeflate,
  int adler, {
  int cmf = 0x78,
  int flevel = 2,
  bool fdict = false,
  int dictId = 0x12345678,
}) {
  final header = xatieZlibHeader(cmf, flevel: flevel, fdict: fdict);
  final out = BytesBuilder(copy: false);
  out.addByte((header >> 8) & 0xFF);
  out.addByte(header & 0xFF);
  if (fdict) {
    out.add(<int>[
      (dictId >> 24) & 0xFF,
      (dictId >> 16) & 0xFF,
      (dictId >> 8) & 0xFF,
      dictId & 0xFF,
    ]);
  }
  out.add(rawDeflate);
  out.add(<int>[
    (adler >> 24) & 0xFF,
    (adler >> 16) & 0xFF,
    (adler >> 8) & 0xFF,
    adler & 0xFF,
  ]);
  return out.takeBytes();
}

/// 合法固定块 zlib 流。
Uint8List xatieZlibFixed(List<int> data, {int padBit = 0}) => xatieZlibWrapRaw(
  xatieRawDeflateFixed(data, padBit: padBit),
  xatieAdler32(data),
);

/// 合法 stored 块 zlib 流（可指定 CMF 以测 CINFO < 7 的合法窗口声明）。
Uint8List xatieZlibStored(List<int> data, {int cmf = 0x78}) => xatieZlibWrapRaw(
  xatieRawDeflateStored(data),
  xatieAdler32(data),
  cmf: cmf,
);
