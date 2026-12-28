import 'dart:typed_data';

/// 严格解压一段 zlib 流（RFC 1950 封装 + RFC 1951 deflate），并要求恰好用完整个输入。
///
/// 返回长度恰为 [expectedLength] 的解压字节；下列任一情况返回 null，不抛出：
/// - zlib 头不合规（压缩方法、窗口、FCHECK、带预置字典）；
/// - deflate 码流不合法（Huffman 表过满／不完整、非法码、长度或距离越界、距离超过窗口或已输出长度、
///   stored 块 LEN/NLEN 不符或越界、动态块码长越界、缺少 EOB）；
/// - deflate 流结束后还有任何字节：尾随字节、第二段完整 zlib 流、多出的整字节；
/// - Adler-32 校验尾缺失、被截断或不符（缺尾 1 字节即拒）；
/// - 解压结果多于或少于 [expectedLength]。
///
/// 之所以自己走 deflate 位流：`ZLibDecoder().convert` 只返回解压结果，不报告输入被消费了多少，
/// 无法区分「正好结束」与「缺了校验尾」「后面还跟着一段」。这里按位解码并记录结束位置，
/// 末尾必须紧接唯一 4 字节 Adler-32 且就是输入末尾。
Uint8List? inflateZlibExact(Uint8List data, int expectedLength) {
  if (expectedLength <= 0) return null;
  try {
    return _ZlibExact(data, expectedLength).run();
  } on _ZlibFormatError {
    return null;
  }
}

class _ZlibFormatError implements Exception {
  const _ZlibFormatError();
}

const int _maxBits = 15;
const List<int> _codeLengthOrder = <int>[
  16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15, //
];
const List<int> _lenBase = <int>[
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, //
  67, 83, 99, 115, 131, 163, 195, 227, 258,
];
const List<int> _lenExtra = <int>[
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, //
  4, 4, 4, 4, 5, 5, 5, 5, 0,
];
const List<int> _distBase = <int>[
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, //
  513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577,
];
const List<int> _distExtra = <int>[
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, //
  9, 9, 10, 10, 11, 11, 12, 12, 13, 13,
];

class _Huffman {
  const _Huffman(this.count, this.symbol);
  final List<int> count;
  final List<int> symbol;
}

_Huffman _buildHuffman(
  List<int> lengths,
  int maxBits, {
  required bool requireComplete,
  bool allowEmpty = false,
}) {
  final count = List<int>.filled(maxBits + 1, 0);
  for (final len in lengths) {
    if (len < 0 || len > maxBits) throw const _ZlibFormatError();
    // 码长 0 表示该符号不出现，不进计数（offsets 也就从 0 起）。
    if (len != 0) count[len]++;
  }
  var left = 1;
  var maxLen = 0;
  var total = 0;
  for (var len = 1; len <= maxBits; len++) {
    left <<= 1;
    left -= count[len];
    if (left < 0) throw const _ZlibFormatError();
    if (count[len] != 0) {
      maxLen = len;
      total += count[len];
    }
  }
  if (total == 0) {
    if (!allowEmpty) throw const _ZlibFormatError();
    return _Huffman(count, const <int>[]);
  }
  if (left != 0) {
    // 不完整码表：只有单符号树（唯一码长 1）是 deflate 允许的特例，其余一律拒。
    if (requireComplete || maxLen != 1) throw const _ZlibFormatError();
  }
  final offsets = List<int>.filled(maxBits + 1, 0);
  for (var len = 1; len <= maxBits; len++) {
    offsets[len] = offsets[len - 1] + count[len - 1];
  }
  final symbol = List<int>.filled(total, 0);
  for (var sym = 0; sym < lengths.length; sym++) {
    final len = lengths[sym];
    if (len != 0) symbol[offsets[len]++] = sym;
  }
  return _Huffman(count, symbol);
}

List<int> _fixedLitLengths() {
  final lengths = List<int>.filled(288, 0);
  for (var i = 0; i <= 143; i++) {
    lengths[i] = 8;
  }
  for (var i = 144; i <= 255; i++) {
    lengths[i] = 9;
  }
  for (var i = 256; i <= 279; i++) {
    lengths[i] = 7;
  }
  for (var i = 280; i <= 287; i++) {
    lengths[i] = 8;
  }
  return lengths;
}

final _Huffman _fixedLit = _buildHuffman(
  _fixedLitLengths(),
  _maxBits,
  requireComplete: true,
);
final _Huffman _fixedDist = _buildHuffman(
  List<int>.filled(32, 5),
  _maxBits,
  requireComplete: true,
);

class _ZlibExact {
  _ZlibExact(this._d, this._expected)
      : _len = _d.length,
        _out = Uint8List(_expected);

  final Uint8List _d;
  final int _len;
  final int _expected;
  final Uint8List _out;

  int _pos = 0;
  int _op = 0;
  int _bitBuf = 0;
  int _bitCnt = 0;
  int _window = 32768;

  Uint8List run() {
    if (_len < 8) throw const _ZlibFormatError();
    final cmf = _d[0];
    final flg = _d[1];
    if ((cmf & 0x0F) != 8) throw const _ZlibFormatError();
    final cinfo = cmf >> 4;
    if (cinfo > 7) throw const _ZlibFormatError();
    if ((((cmf << 8) | flg) % 31) != 0) throw const _ZlibFormatError();
    // FDICT：需要预置字典的流不是成品编码器会产出的东西。
    if ((flg & 0x20) != 0) throw const _ZlibFormatError();
    _window = 1 << (cinfo + 8);
    _pos = 2;

    var bfinal = 0;
    while (true) {
      bfinal = _bits(1);
      final btype = _bits(2);
      if (btype == 0) {
        _stored();
      } else if (btype == 1) {
        _codes(_fixedLit, _fixedDist);
      } else if (btype == 2) {
        final (lit, dist) = _dynamic();
        _codes(lit, dist);
      } else {
        throw const _ZlibFormatError();
      }
      if (bfinal == 1) break;
    }
    if (_op != _expected) throw const _ZlibFormatError();
    // deflate 结束后当前字节剩下的位是填充；_pos 已指向下一个整字节。
    // 这里起必须正好是 4 字节 Adler-32，多一个、少一个都拒。
    if (_len - _pos != 4) throw const _ZlibFormatError();
    final want = (_d[_pos] << 24) |
        (_d[_pos + 1] << 16) |
        (_d[_pos + 2] << 8) |
        _d[_pos + 3];
    if (_adler32(_out, _op) != want) throw const _ZlibFormatError();
    return _out;
  }

  int _bit() {
    if (_bitCnt == 0) {
      if (_pos >= _len) throw const _ZlibFormatError();
      _bitBuf = _d[_pos++];
      _bitCnt = 8;
    }
    final v = _bitBuf & 1;
    _bitBuf >>= 1;
    _bitCnt--;
    return v;
  }

  int _bits(int n) {
    if (n == 0) return 0;
    while (_bitCnt < n) {
      if (_pos >= _len) throw const _ZlibFormatError();
      _bitBuf |= _d[_pos++] << _bitCnt;
      _bitCnt += 8;
    }
    final v = _bitBuf & ((1 << n) - 1);
    _bitBuf >>= n;
    _bitCnt -= n;
    return v;
  }

  void _alignToByte() {
    // 每次 _bits 返回后 _bitCnt 必小于 8，丢掉的就是当前字节的余下填充位。
    _bitBuf = 0;
    _bitCnt = 0;
  }

  int _decode(_Huffman h) {
    final counts = h.count;
    final symbols = h.symbol;
    var code = 0;
    var first = 0;
    var index = 0;
    for (var len = 1; len < counts.length; len++) {
      code |= _bit();
      final cnt = counts[len];
      if (code - first < cnt) return symbols[index + (code - first)];
      index += cnt;
      first = (first + cnt) << 1;
      code <<= 1;
    }
    throw const _ZlibFormatError();
  }

  void _stored() {
    _alignToByte();
    if (_pos + 4 > _len) throw const _ZlibFormatError();
    final len = _d[_pos] | (_d[_pos + 1] << 8);
    final nlen = _d[_pos + 2] | (_d[_pos + 3] << 8);
    _pos += 4;
    if ((len ^ 0xFFFF) != nlen) throw const _ZlibFormatError();
    if (_op + len > _expected) throw const _ZlibFormatError();
    if (_pos + len > _len) throw const _ZlibFormatError();
    _out.setRange(_op, _op + len, _d, _pos);
    _op += len;
    _pos += len;
  }

  (_Huffman, _Huffman) _dynamic() {
    final hlit = _bits(5) + 257;
    final hdist = _bits(5) + 1;
    final hclen = _bits(4) + 4;
    if (hlit > 286 || hdist > 30) throw const _ZlibFormatError();
    final clLengths = List<int>.filled(19, 0);
    for (var i = 0; i < hclen; i++) {
      clLengths[_codeLengthOrder[i]] = _bits(3);
    }
    final clCode = _buildHuffman(clLengths, 7, requireComplete: true);
    final total = hlit + hdist;
    final lengths = List<int>.filled(total, 0);
    var i = 0;
    while (i < total) {
      final sym = _decode(clCode);
      if (sym < 16) {
        lengths[i++] = sym;
      } else if (sym == 16) {
        if (i == 0) throw const _ZlibFormatError();
        final repeat = 3 + _bits(2);
        if (i + repeat > total) throw const _ZlibFormatError();
        final prev = lengths[i - 1];
        for (var k = 0; k < repeat; k++) {
          lengths[i++] = prev;
        }
      } else if (sym == 17) {
        final repeat = 3 + _bits(3);
        if (i + repeat > total) throw const _ZlibFormatError();
        i += repeat;
      } else if (sym == 18) {
        final repeat = 11 + _bits(7);
        if (i + repeat > total) throw const _ZlibFormatError();
        i += repeat;
      } else {
        throw const _ZlibFormatError();
      }
    }
    if (lengths[256] == 0) throw const _ZlibFormatError();
    final lit = _buildHuffman(
      Uint8List.sublistView(Uint8List.fromList(lengths), 0, hlit),
      15,
      requireComplete: false,
    );
    final dist = _buildHuffman(lengths.sublist(hlit, total), 15,
        requireComplete: false, allowEmpty: true);
    return (lit, dist);
  }

  void _codes(_Huffman lit, _Huffman dist) {
    while (true) {
      final sym = _decode(lit);
      if (sym < 256) {
        if (_op >= _expected) throw const _ZlibFormatError();
        _out[_op++] = sym;
      } else if (sym == 256) {
        return;
      } else if (sym <= 285) {
        final li = sym - 257;
        final length = _lenBase[li] + _bits(_lenExtra[li]);
        final dsym = _decode(dist);
        if (dsym > 29) throw const _ZlibFormatError();
        final distance = _distBase[dsym] + _bits(_distExtra[dsym]);
        if (distance > _op || distance > _window) {
          throw const _ZlibFormatError();
        }
        if (_op + length > _expected) throw const _ZlibFormatError();
        var from = _op - distance;
        for (var k = 0; k < length; k++) {
          _out[_op++] = _out[from++];
        }
      } else {
        throw const _ZlibFormatError();
      }
    }
  }
}

int _adler32(Uint8List bytes, int length) {
  var a = 1;
  var b = 0;
  for (var i = 0; i < length; i++) {
    a += bytes[i];
    if (a >= 65521) a -= 65521;
    b += a;
    if (b >= 65521) b -= 65521;
  }
  return ((b << 16) | a) & 0xFFFFFFFF;
}
