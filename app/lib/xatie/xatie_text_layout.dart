import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'xatie_tokens.dart';

/// 用同一字号/字重/字距实测一段单行文本的宽度；含尾随字距，布局与绘制共用这一口径。
double xatieMeasureText(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    textScaler: TextScaler.noScaling,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

typedef XatieStyleAt = TextStyle Function(double fontSize);

/// 一个文本块收敛后的结果：字号、逐行文本、行盒倍率。
@immutable
class XatieTextFit {
  const XatieTextFit({
    required this.fontSize,
    required this.lines,
    required this.lineHeightFactor,
    required this.truncated,
  });

  final double fontSize;
  final List<String> lines;
  final double lineHeightFactor;
  final bool truncated;

  double get lineBoxHeight => fontSize * lineHeightFactor;
  double get height => lines.isEmpty ? 0 : lines.length * lineBoxHeight;
}

/// 竖排店名收敛后的结果。
@immutable
class XatieVerticalFit {
  const XatieVerticalFit({
    required this.fontSize,
    required this.glyphs,
    required this.columns,
    required this.rightCount,
    required this.leftCount,
    required this.step,
    required this.truncated,
  });

  final double fontSize;
  final List<String> glyphs;
  final int columns;
  final int rightCount;
  final int leftCount;
  final double step;
  final bool truncated;
}

const double _fitSlack = 1e-9;
const String _ellipsis = '…';
// 行首不落这些收束标点，行尾不落这些开启标点；只调整换行点，不改字、不缩字。
const String _noLineStart = '。，、；：？！）］｝」』】》〉〕〗〙〛”’…‥·';
const String _noLineEnd = '（［｛「『【《〈〔〖〘〚“‘';

/// 贪心折行：按字素取最大可容前缀，行尾去空白，行首空白不占新行；单字素超宽独占一行。
/// 返回的 [_WrappedLine] 记着起止字素下标，供末行截断时从同一位置重取。
List<_WrappedLine> _wrapGreedy(String text, TextStyle style, double maxWidth) {
  final glyphs = text.trim().characters.toList();
  final lines = <_WrappedLine>[];
  var index = 0;
  while (index < glyphs.length) {
    while (index < glyphs.length && glyphs[index].trim().isEmpty) {
      index++;
    }
    if (index >= glyphs.length) break;
    final available = glyphs.length - index;
    var low = 0;
    var high = available;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      final candidate = glyphs.sublist(index, index + mid).join();
      if (xatieMeasureText(candidate, style) <= maxWidth + _fitSlack) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    var take = low == 0 ? 1 : low;
    while (take > 1 && index + take < glyphs.length) {
      final next = glyphs[index + take];
      final last = glyphs[index + take - 1];
      if (_noLineStart.contains(next) || _noLineEnd.contains(last)) {
        take--;
      } else {
        break;
      }
    }
    final line = glyphs.sublist(index, index + take).join().trimRight();
    lines.add(_WrappedLine(line, index, index + take));
    index += take;
  }
  return lines;
}

/// 在 [maxWidth] 内取尽量长的字素前缀，末尾补「…」；省略号本身也用同一 style 实测。
String _fitWithEllipsis(List<String> glyphs, TextStyle style, double maxWidth) {
  if (xatieMeasureText(_ellipsis, style) > maxWidth + _fitSlack) {
    return _ellipsis;
  }
  var low = 0;
  var high = glyphs.length;
  while (low < high) {
    final mid = (low + high + 1) >> 1;
    final prefix = glyphs.sublist(0, mid).join().trimRight();
    if (xatieMeasureText('$prefix$_ellipsis', style) <= maxWidth + _fitSlack) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  final prefix = glyphs.sublist(0, low).join().trimRight();
  return '$prefix$_ellipsis';
}

int _allowedLines(double fontSize, double lineHeightFactor, double maxHeight, int maxLines) {
  final lineBox = fontSize * lineHeightFactor;
  if (lineBox <= 0) return maxLines;
  final byHeight = (maxHeight / lineBox + 1e-6).floor();
  return math.min(maxLines, byHeight);
}

/// 单行收敛：从 [maxSize] 逐整数减到 [minSize]，取能单行放下的最大字号；
/// 到下限仍放不下则在同一字号末尾加「…」，永不换行。
XatieTextFit xatieFitSingleLine({
  required String text,
  required XatieStyleAt styleAt,
  required double maxSize,
  required double minSize,
  required double lineHeightFactor,
  required double maxWidth,
  double? maxHeight,
}) {
  final trimmed = text.trim();
  var effectiveMax = maxSize.floor();
  if (maxHeight != null) {
    final capped = ((maxHeight + 1e-6) / lineHeightFactor).floor();
    if (capped < effectiveMax) effectiveMax = capped;
  }
  final minFloor = minSize.ceil();
  if (trimmed.isEmpty) {
    return XatieTextFit(
      fontSize: math.max(effectiveMax, minFloor).toDouble(),
      lines: const <String>[],
      lineHeightFactor: lineHeightFactor,
      truncated: false,
    );
  }
  if (effectiveMax >= minFloor) {
    for (var size = effectiveMax; size >= minFloor; size--) {
      final style = styleAt(size.toDouble());
      if (xatieMeasureText(trimmed, style) <= maxWidth + _fitSlack) {
        return XatieTextFit(
          fontSize: size.toDouble(),
          lines: <String>[trimmed],
          lineHeightFactor: lineHeightFactor,
          truncated: false,
        );
      }
    }
  }
  final minStyle = styleAt(minFloor.toDouble());
  final glyphs = trimmed.characters.toList();
  return XatieTextFit(
    fontSize: minFloor.toDouble(),
    lines: <String>[_fitWithEllipsis(glyphs, minStyle, maxWidth)],
    lineHeightFactor: lineHeightFactor,
    truncated: true,
  );
}

/// A/C 店名：先从基准逐整数缩到单行放下；到下限仍放不下才在下限字号折行，
/// 最多 [maxLines] 行，仍超出则在最后可容行末以「…」截断。
XatieTextFit xatieFitTitle({
  required String text,
  required XatieStyleAt styleAt,
  required double maxSize,
  required double minSize,
  required double lineHeightFactor,
  required double maxWidth,
  required int maxLines,
  required double maxHeight,
}) {
  final trimmed = text.trim();
  final minFloor = minSize.ceil();
  final maxFloor = maxSize.floor();
  if (trimmed.isEmpty) {
    return XatieTextFit(
      fontSize: maxSize,
      lines: const <String>[],
      lineHeightFactor: lineHeightFactor,
      truncated: false,
    );
  }
  for (var size = maxFloor; size >= minFloor; size--) {
    final style = styleAt(size.toDouble());
    if (xatieMeasureText(trimmed, style) <= maxWidth + _fitSlack) {
      return XatieTextFit(
        fontSize: size.toDouble(),
        lines: <String>[trimmed],
        lineHeightFactor: lineHeightFactor,
        truncated: false,
      );
    }
  }
  final style = styleAt(minFloor.toDouble());
  final glyphs = trimmed.characters.toList();
  final wrapped = _wrapGreedy(trimmed, style, maxWidth);
  final allowed = math.max(1, _allowedLines(minFloor.toDouble(), lineHeightFactor, maxHeight, maxLines));
  if (wrapped.length <= allowed) {
    return XatieTextFit(
      fontSize: minFloor.toDouble(),
      lines: wrapped.map((line) => line.text).toList(growable: false),
      lineHeightFactor: lineHeightFactor,
      truncated: false,
    );
  }
  final lines = wrapped.take(allowed - 1).map((line) => line.text).toList();
  final tailStart = wrapped[allowed - 1].start;
  lines.add(_fitWithEllipsis(glyphs.sublist(tailStart), style, maxWidth));
  return XatieTextFit(
    fontSize: minFloor.toDouble(),
    lines: List<String>.unmodifiable(lines),
    lineHeightFactor: lineHeightFactor,
    truncated: true,
  );
}

/// 可折行段落（B 菜名区、B 引文、A/C 引文也复用）：从基准逐整数缩到下限，
/// 取总行数不超过 min(maxLines, floor(预算/行盒)) 的最大字号；
/// 到下限仍超出则保留前 allowed 行并截断末行，块高不超过 [maxHeight]。
XatieTextFit xatieFitFlow({
  required String text,
  required XatieStyleAt styleAt,
  required double maxSize,
  required double minSize,
  required double lineHeightFactor,
  required double maxWidth,
  required int maxLines,
  required double maxHeight,
}) {
  final trimmed = text.trim();
  final minFloor = minSize.ceil();
  var maxFloor = maxSize.floor();
  if (trimmed.isEmpty) {
    return XatieTextFit(
      fontSize: maxSize,
      lines: const <String>[],
      lineHeightFactor: lineHeightFactor,
      truncated: false,
    );
  }
  // 基准字号本身超出高度预算时，只允许往下收，绝不能反过来把字号放大到基准之上。
  if (maxFloor * lineHeightFactor > maxHeight + 1e-6) {
    maxFloor = math.max(minFloor, (maxHeight / lineHeightFactor + 1e-6).floor());
  }
  for (var size = maxFloor; size >= minFloor; size--) {
    final style = styleAt(size.toDouble());
    final lines = _wrapGreedy(trimmed, style, maxWidth);
    final allowed = _allowedLines(size.toDouble(), lineHeightFactor, maxHeight, maxLines);
    if (lines.length <= allowed) {
      return XatieTextFit(
        fontSize: size.toDouble(),
        lines: List<String>.unmodifiable(lines.map((line) => line.text)),
        lineHeightFactor: lineHeightFactor,
        truncated: false,
      );
    }
  }
  final style = styleAt(minFloor.toDouble());
  final glyphs = trimmed.characters.toList();
  final wrapped = _wrapGreedy(trimmed, style, maxWidth);
  final allowed = math.max(1, _allowedLines(minFloor.toDouble(), lineHeightFactor, maxHeight, maxLines));
  if (wrapped.length <= allowed) {
    return XatieTextFit(
      fontSize: minFloor.toDouble(),
      lines: List<String>.unmodifiable(wrapped.map((line) => line.text)),
      lineHeightFactor: lineHeightFactor,
      truncated: false,
    );
  }
  final lines = wrapped.take(allowed - 1).map((line) => line.text).toList();
  lines.add(_fitWithEllipsis(glyphs.sublist(wrapped[allowed - 1].start), style, maxWidth));
  return XatieTextFit(
    fontSize: minFloor.toDouble(),
    lines: List<String>.unmodifiable(lines),
    lineHeightFactor: lineHeightFactor,
    truncated: true,
  );
}

/// B 竖排店名：按字素自上而下、列自右向左；步进与列距均为 字号×1.12。
/// 超过 30 字素取前 29 + 「…」占第 30 格。字号 142→60 逐整数取满足容量的最大值。
XatieVerticalFit xatieFitVertical(String text) {
  final raw = text.trim().characters.toList();
  if (raw.isEmpty) {
    return const XatieVerticalFit(
      fontSize: XatieTypeQuotas.bVerticalMax,
      glyphs: <String>[],
      columns: 0,
      rightCount: 0,
      leftCount: 0,
      step: 0,
      truncated: false,
    );
  }
  final truncated = raw.length > XatieGeometry.bVerticalMaxUnits;
  final glyphs = truncated
      ? <String>[...raw.take(XatieGeometry.bVerticalKeepBeforeEllipsis), _ellipsis]
      : raw;
  final count = glyphs.length;
  final maxUnits = XatieGeometry.bVerticalMaxUnits;
  final maxSize = XatieTypeQuotas.bVerticalMax.floor();
  final minSize = XatieTypeQuotas.bVerticalMin.ceil();
  for (var size = maxSize; size >= minSize; size--) {
    final step = size * XatieTypeQuotas.bVerticalLineHeight;
    final perColumn = (XatieGeometry.bVerticalHeight / step + 1e-9).floor();
    final columnsAvailable = (XatieGeometry.bVerticalWidth / step + 1e-9).floor().clamp(0, 2);
    if (perColumn <= 0 || columnsAvailable <= 0) continue;
    if (count <= maxUnits && count <= perColumn) {
      return XatieVerticalFit(
        fontSize: size.toDouble(),
        glyphs: List<String>.unmodifiable(glyphs),
        columns: 1,
        rightCount: count,
        leftCount: 0,
        step: step,
        truncated: truncated,
      );
    }
    final rightCount = (count / 2).ceil();
    if (columnsAvailable >= 2 && rightCount <= perColumn) {
      return XatieVerticalFit(
        fontSize: size.toDouble(),
        glyphs: List<String>.unmodifiable(glyphs),
        columns: 2,
        rightCount: rightCount,
        leftCount: count - rightCount,
        step: step,
        truncated: truncated,
      );
    }
  }
  // 兜底：30 格在 60px 双列下必然容纳（ceil(30/2)=15=percol），正常不会走到这里。
  const step = 60 * XatieTypeQuotas.bVerticalLineHeight;
  final rightCount = (count / 2).ceil();
  return XatieVerticalFit(
    fontSize: 60,
    glyphs: List<String>.unmodifiable(glyphs),
    columns: count <= 15 ? 1 : 2,
    rightCount: count <= 15 ? count : rightCount,
    leftCount: count <= 15 ? 0 : count - rightCount,
    step: step,
    truncated: truncated,
  );
}

class _WrappedLine {
  const _WrappedLine(this.text, this.start, this.end);

  final String text;
  final int start;
  final int end;
}
