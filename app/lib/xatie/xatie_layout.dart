import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'xatie_card.dart';
import 'xatie_text_layout.dart';
import 'xatie_tokens.dart';

/// 一条实际要绘制的文本：role 只用于自检归类，坐标是画布绝对坐标。
@immutable
class XatieTextRun {
  const XatieTextRun({
    required this.role,
    required this.text,
    required this.style,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final XatieTextRole role;
  final String text;
  final TextStyle style;
  final double left;
  final double top;
  final double width;
  final double height;

  Rect get bounds => Rect.fromLTWH(left, top, width, height);
}

enum XatieTextRole { date, shopTitle, dishes, quote, kicker, footerMini, footerBrand, footerSlogan }

/// B 竖排店名的一格：cellLeft/top 是格位，glyphLeft 是实测居中后的字形起点。
@immutable
class XatieVerticalCell {
  const XatieVerticalCell({
    required this.glyph,
    required this.style,
    required this.cellLeft,
    required this.top,
    required this.step,
    required this.glyphLeft,
    required this.glyphWidth,
    required this.fontSize,
    required this.column,
    required this.row,
  });

  final String glyph;
  final TextStyle style;
  final double cellLeft;
  final double top;
  final double step;
  final double glyphLeft;
  final double glyphWidth;
  final double fontSize;
  final int column;
  final int row;

  Rect get bounds => Rect.fromLTWH(cellLeft, top, step, step);
  Rect get inkBounds => Rect.fromLTWH(glyphLeft, top, glyphWidth, step);
}

/// 印章内文一行/一字；坐标相对印章未旋转时的左上角。
@immutable
class XatieSealGlyph {
  const XatieSealGlyph({
    required this.text,
    required this.style,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final String text;
  final TextStyle style;
  final double left;
  final double top;
  final double width;
  final double height;

  Rect get bounds => Rect.fromLTWH(left, top, width, height);
}

/// 印章版式：118×128、顺时针 4°；位置是未旋转外框的左上角。
@immutable
class XatieSealLayout {
  const XatieSealLayout({
    required this.verdict,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.rotationDeg,
    required this.glyphs,
  });

  final XatieVerdict verdict;
  final double left;
  final double top;
  final double width;
  final double height;
  final double rotationDeg;
  final List<XatieSealGlyph> glyphs;

  Rect get bounds => Rect.fromLTWH(left, top, width, height);
  Offset get center => Offset(left + width / 2, top + height / 2);
  Color get fillColor => verdict.color;
  Color get innerBorderColor =>
      verdict == XatieVerdict.stillCraving || verdict == XatieVerdict.satisfied
          ? XatieColors.stampInnerRed
          : XatieColors.stampInnerNeutral;
}

/// 页脚：左小印 + 英文品牌，右落款；两侧贴正文左右缘。
@immutable
class XatieFooterLayout {
  const XatieFooterLayout({
    required this.top,
    required this.left,
    required this.right,
    required this.miniLeft,
    required this.miniTop,
    required this.miniSize,
    required this.miniGlyph,
    required this.brand,
    required this.slogan,
  });

  final double top;
  final double left;
  final double right;
  final double miniLeft;
  final double miniTop;
  final double miniSize;
  final XatieTextRun miniGlyph;
  final XatieTextRun brand;
  final XatieTextRun slogan;

  Rect get miniRect => Rect.fromLTWH(miniLeft, miniTop, miniSize, miniSize);
}

/// 席帖整张的版式模型：纯函数产出，绘制层只照单落笔。
@immutable
class XatieLayout {
  const XatieLayout({
    required this.variant,
    required this.textRuns,
    required this.date,
    required this.titleRuns,
    required this.dishes,
    required this.quoteRuns,
    required this.kicker,
    required this.titleRule,
    required this.kickerRule,
    required this.verticalCells,
    required this.seal,
    required this.footer,
    required this.heroRect,
    required this.focusX,
    required this.focusY,
    required this.contentBottom,
    required this.contentLimit,
  });

  final XatieVariant variant;
  final List<XatieTextRun> textRuns;
  final XatieTextRun? date;
  final List<XatieTextRun> titleRuns;
  final XatieTextRun? dishes;
  final List<XatieTextRun> quoteRuns;
  final XatieTextRun? kicker;
  final Rect? titleRule;
  final Rect? kickerRule;
  final List<XatieVerticalCell> verticalCells;
  final XatieSealLayout? seal;
  final XatieFooterLayout footer;
  final Rect? heroRect;
  final double focusX;
  final double focusY;
  final double contentBottom;
  final double contentLimit;
}

const String _kickerText = '那天记下的';
const String _brandText = 'CraveMap';
const String _sloganText = '席有余人';
const String _miniGlyphText = '馋';

TextStyle _dateStyle() => xatieSerifStyle(
      size: XatieTypeQuotas.dateSize,
      weight: XatieTokens.serifWghtRegular,
      color: XatieColors.date,
      lineHeight: XatieTypeQuotas.dateHeight,
      trackingEm: XatieTypeQuotas.dateTracking,
    );

XatieTextRun _run(XatieTextRole role, String text, TextStyle style, double left, double top, {double? width, required double height}) {
  final measured = width ?? xatieMeasureText(text, style);
  return XatieTextRun(role: role, text: text, style: style, left: left, top: top, width: measured, height: height);
}

XatieTextRun _dateRun(String dateText, double left, double top) {
  final style = _dateStyle();
  return _run(
    XatieTextRole.date,
    dateText,
    style,
    left,
    top,
    height: XatieTypeQuotas.dateSize * XatieTypeQuotas.dateHeight,
  );
}

/// 计算整张席帖的几何与收敛字号。无副作用、不读时间、不读随机数。
XatieLayout computeXatieLayout(XatieCardData data) {
  switch (data.variant) {
    case XatieVariant.dishPhoto:
      return _layoutPhoto(data, tablePhoto: false);
    case XatieVariant.tablePhoto:
      return _layoutPhoto(data, tablePhoto: true);
    case XatieVariant.noPhoto:
      return _layoutNoPhoto(data);
  }
}

XatieLayout _layoutPhoto(XatieCardData data, {required bool tablePhoto}) {
  final variant = tablePhoto ? XatieVariant.tablePhoto : XatieVariant.dishPhoto;
  const left = XatieGeometry.photoTextLeft;
  final runs = <XatieTextRun>[];
  final titleRuns = <XatieTextRun>[];
  final quoteRuns = <XatieTextRun>[];
  XatieTextRun? dateRun;
  XatieTextRun? dishesRun;
  Rect? titleRule;
  XatieSealLayout? seal;

  final bodyTop = tablePhoto ? XatieGeometry.bodyCTop : XatieGeometry.bodyATop;
  final heroHeight = tablePhoto ? XatieGeometry.heroCHeight : XatieGeometry.heroAHeight;
  final dateGap = tablePhoto ? XatieGeometry.dateGapC : XatieGeometry.dateGapA;
  final bodyBottom = tablePhoto ? XatieGeometry.bodyBottomC : XatieGeometry.bodyBottomA;
  final footerTop = tablePhoto ? XatieGeometry.footerCTop : XatieGeometry.footerATop;
  final sealTop = tablePhoto ? XatieGeometry.sealTopC : XatieGeometry.sealTopA;
  final focusX = tablePhoto ? XatieGeometry.photoFocusCX : XatieGeometry.photoFocusAX;
  final focusY = tablePhoto ? XatieGeometry.photoFocusCY : XatieGeometry.photoFocusAY;

  var cursor = bodyTop;

  final dateText = data.dateText.trim();
  if (dateText.isNotEmpty) {
    dateRun = _dateRun(dateText, left, cursor);
    runs.add(dateRun);
    cursor = dateRun.top + dateRun.height;
  }

  // 店名：A 110→64 lh1.18；C 92→60 lh1.16；先单行收敛，下限仍不行才折行。
  final titleTop = dateRun != null ? cursor + dateGap : cursor;
  final titleFit = xatieFitTitle(
    text: data.shopName,
    styleAt: (size) => xatieSerifStyle(
      size: size,
      weight: XatieTokens.serifWghtHeavy,
      color: XatieColors.ink,
      lineHeight: tablePhoto ? XatieTypeQuotas.shopCLineHeight : XatieTypeQuotas.shopALineHeight,
      trackingEm: tablePhoto ? XatieTypeQuotas.shopCTracking : XatieTypeQuotas.shopATracking,
    ),
    maxSize: tablePhoto ? XatieTypeQuotas.shopCMax : XatieTypeQuotas.shopAMax,
    minSize: tablePhoto ? XatieTypeQuotas.shopCMin : XatieTypeQuotas.shopAMin,
    lineHeightFactor: tablePhoto ? XatieTypeQuotas.shopCLineHeight : XatieTypeQuotas.shopALineHeight,
    maxWidth: XatieGeometry.bodyWidth,
    maxLines: tablePhoto ? XatieTypeQuotas.shopCMaxLines : XatieTypeQuotas.shopAMaxLines,
    maxHeight: tablePhoto ? XatieTypeQuotas.shopCHeightBudget : XatieTypeQuotas.shopAHeightBudget,
  );
  final titleStyle = (tablePhoto
      ? xatieSerifStyle(
          size: titleFit.fontSize,
          weight: XatieTokens.serifWghtHeavy,
          color: XatieColors.ink,
          lineHeight: XatieTypeQuotas.shopCLineHeight,
          trackingEm: XatieTypeQuotas.shopCTracking,
        )
      : xatieSerifStyle(
          size: titleFit.fontSize,
          weight: XatieTokens.serifWghtHeavy,
          color: XatieColors.ink,
          lineHeight: XatieTypeQuotas.shopALineHeight,
          trackingEm: XatieTypeQuotas.shopATracking,
        ));
  for (var i = 0; i < titleFit.lines.length; i++) {
    final line = titleFit.lines[i];
    final run = _run(
      XatieTextRole.shopTitle,
      line,
      titleStyle,
      left,
      titleTop + i * titleFit.lineBoxHeight,
      height: titleFit.lineBoxHeight,
    );
    titleRuns.add(run);
    runs.add(run);
  }
  cursor = titleTop + titleFit.height;

  // A 独有红线。
  if (!tablePhoto) {
    final ruleTop = cursor + XatieGeometry.ruleGap;
    titleRule = Rect.fromLTWH(
      left,
      ruleTop,
      XatieGeometry.ruleWidth,
      XatieGeometry.ruleHeight,
    );
    cursor = ruleTop + XatieGeometry.ruleHeight;
  }

  // 菜名行：单行，A 35→24 行盒≤42；C 32→24 行盒≤40。
  final dishesText = data.dishesLine;
  if (dishesText.isNotEmpty) {
    final dishesGap = tablePhoto ? XatieGeometry.dishesGapC : XatieGeometry.dishesGapA;
    final dishesLineHeight = tablePhoto ? XatieTypeQuotas.dishesCLineHeight : XatieTypeQuotas.dishesALineHeight;
    TextStyle dishesStyleAt(double size) => xatieSerifStyle(
          size: size,
          weight: XatieTokens.serifWghtRegular,
          color: XatieColors.dishes,
          lineHeight: dishesLineHeight,
          trackingEm: tablePhoto ? XatieTypeQuotas.dishesCTracking : XatieTypeQuotas.dishesATracking,
        );
    final dishesFit = xatieFitSingleLine(
      text: dishesText,
      styleAt: dishesStyleAt,
      maxSize: tablePhoto ? XatieTypeQuotas.dishesCMax : XatieTypeQuotas.dishesAMax,
      minSize: tablePhoto ? XatieTypeQuotas.dishesCMin : XatieTypeQuotas.dishesAMin,
      lineHeightFactor: dishesLineHeight,
      maxWidth: XatieGeometry.bodyWidth,
      maxHeight: tablePhoto ? XatieTypeQuotas.dishesCMaxHeight : XatieTypeQuotas.dishesAMaxHeight,
    );
    final dishesTop = cursor + dishesGap;
    final line = dishesFit.lines.isEmpty ? '' : dishesFit.lines.first;
    dishesRun = _run(
      XatieTextRole.dishes,
      line,
      dishesStyleAt(dishesFit.fontSize),
      left,
      dishesTop,
      height: dishesFit.height,
    );
    runs.add(dishesRun);
    cursor = dishesTop + dishesFit.height;
  }

  // 引文：带外层「」，与正文同字号一起收敛；无笔记则整块连同间距隐去。
  if (data.quote.trim().isNotEmpty) {
    final quoted = '「${data.quote.trim()}」';
    final quoteLineHeight = tablePhoto ? XatieTypeQuotas.quoteCLineHeight : XatieTypeQuotas.quoteALineHeight;
    TextStyle quoteStyleAt(double size) => xatieKaiStyle(
          size: size,
          color: XatieColors.quoteWarm,
          lineHeight: quoteLineHeight,
          trackingEm: 0,
        );
    final quoteFit = xatieFitFlow(
      text: quoted,
      styleAt: quoteStyleAt,
      maxSize: tablePhoto ? XatieTypeQuotas.quoteCMax : XatieTypeQuotas.quoteAMax,
      minSize: tablePhoto ? XatieTypeQuotas.quoteCMin : XatieTypeQuotas.quoteAMin,
      lineHeightFactor: quoteLineHeight,
      maxWidth: XatieGeometry.bodyWidth,
      maxLines: tablePhoto ? XatieTypeQuotas.quoteCMaxLines : XatieTypeQuotas.quoteAMaxLines,
      maxHeight: tablePhoto ? XatieTypeQuotas.quoteCHeightBudget : XatieTypeQuotas.quoteAHeightBudget,
    );
    // 引文自带流式上间距，不依赖菜名行是否存在（L-02：无菜名时引文紧跟店名后按各自间距排）。
    final quoteGap = tablePhoto ? XatieGeometry.quoteGapC : XatieGeometry.quoteGapA;
    final quoteTop = cursor + quoteGap;
    final quoteStyle = quoteStyleAt(quoteFit.fontSize);
    for (var i = 0; i < quoteFit.lines.length; i++) {
      final run = _run(
        XatieTextRole.quote,
        quoteFit.lines[i],
        quoteStyle,
        left,
        quoteTop + i * quoteFit.lineBoxHeight,
        height: quoteFit.lineBoxHeight,
      );
      quoteRuns.add(run);
      runs.add(run);
    }
    cursor = quoteTop + quoteFit.height;
  }

  if (data.verdict != null) {
    seal = _buildSeal(
      data.verdict!,
      left: XatieTokens.canvasWidth - XatieGeometry.sealRightA - XatieGeometry.sealWidth,
      top: sealTop,
    );
  }

  final footer = _buildFooter(top: footerTop, left: left, right: XatieTokens.canvasWidth - XatieGeometry.margin);
  runs.addAll(<XatieTextRun>[footer.miniGlyph, footer.brand, footer.slogan]);

  return XatieLayout(
    variant: variant,
    textRuns: List<XatieTextRun>.unmodifiable(runs),
    date: dateRun,
    titleRuns: List<XatieTextRun>.unmodifiable(titleRuns),
    dishes: dishesRun,
    quoteRuns: List<XatieTextRun>.unmodifiable(quoteRuns),
    kicker: null,
    titleRule: titleRule,
    kickerRule: null,
    verticalCells: const <XatieVerticalCell>[],
    seal: seal,
    footer: footer,
    heroRect: Rect.fromLTWH(0, 0, XatieTokens.canvasWidth, heroHeight),
    focusX: focusX,
    focusY: focusY,
    contentBottom: cursor,
    contentLimit: bodyBottom,
  );
}

XatieLayout _layoutNoPhoto(XatieCardData data) {
  final runs = <XatieTextRun>[];
  final quoteRuns = <XatieTextRun>[];
  XatieVerticalCellList resultCells = const XatieVerticalCellList.empty();
  XatieTextRun? dateRun;
  XatieTextRun? dishesRun;
  XatieTextRun? kickerRun;
  Rect? kickerRule;

  final dateText = data.dateText.trim();
  if (dateText.isNotEmpty) {
    dateRun = _dateRun(dateText, XatieGeometry.bLeft, XatieGeometry.bDateTop);
    runs.add(dateRun);
  }

  // 竖排店名：右缘 968、顶 196，列自右向左、格自上而下。
  final verticalFit = xatieFitVertical(data.shopName);
  if (verticalFit.glyphs.isNotEmpty) {
    final step = verticalFit.step;
    TextStyle verticalStyleAt(double size) => xatieSerifStyle(
          size: size,
          weight: XatieTokens.serifWghtHeavy,
          color: XatieColors.ink,
          lineHeight: XatieTypeQuotas.bVerticalLineHeight,
          trackingEm: XatieTypeQuotas.bVerticalTracking,
        );
    final style = verticalStyleAt(verticalFit.fontSize);
    final cells = <XatieVerticalCell>[];
    void placeColumn(Iterable<String> glyphs, int column) {
      final cellLeft = XatieGeometry.bVerticalRight - (column + 1) * step;
      var row = 0;
      for (final glyph in glyphs) {
        var glyphStyle = style;
        var glyphWidth = xatieMeasureText(glyph, style);
        if (glyphWidth > step + 1e-6) {
          // 宽字素（ZWJ 家庭、旗帜、肤色修饰等）实测宽超步进：只收这一格的字号直到装进单格，
          // 不拆字素、不改格位与步进，避免横向压到邻列或出画布（L-08/L-14）。
          var size = verticalFit.fontSize.floor() - 1;
          while (size >= 1) {
            final candidate = verticalStyleAt(size.toDouble());
            final measured = xatieMeasureText(glyph, candidate);
            if (measured <= step + 1e-6) {
              glyphStyle = candidate;
              glyphWidth = measured;
              break;
            }
            size--;
          }
        }
        cells.add(XatieVerticalCell(
          glyph: glyph,
          style: glyphStyle,
          cellLeft: cellLeft,
          top: XatieGeometry.bVerticalTop + row * step,
          step: step,
          glyphLeft: cellLeft + (step - glyphWidth) / 2,
          glyphWidth: glyphWidth,
          fontSize: glyphStyle.fontSize ?? verticalFit.fontSize,
          column: column,
          row: row,
        ));
        row++;
      }
    }

    final rightColumn = verticalFit.glyphs.take(verticalFit.rightCount);
    final leftColumn = verticalFit.glyphs.skip(verticalFit.rightCount);
    placeColumn(rightColumn, 0);
    if (verticalFit.leftCount > 0) placeColumn(leftColumn, 1);
    resultCells = XatieVerticalCellList(List<XatieVerticalCell>.unmodifiable(cells));
  }

  // 左栏：小标题 + 细线仅当有菜名；菜名区可折行；引文可折行。
  const columnWidth = XatieGeometry.bContentWidth;
  var cursor = XatieGeometry.bKickerTop;
  final dishesText = data.dishesLine;
  if (dishesText.isNotEmpty) {
    final kickerStyle = xatieKaiStyle(
      size: XatieTypeQuotas.bKickerSize,
      color: XatieColors.kicker,
      lineHeight: XatieTypeQuotas.bKickerHeight,
      trackingEm: XatieTypeQuotas.bKickerTracking,
    );
    final kickerHeight = XatieTypeQuotas.bKickerSize * XatieTypeQuotas.bKickerHeight;
    kickerRun = _run(
      XatieTextRole.kicker,
      _kickerText,
      kickerStyle,
      XatieGeometry.bLeft,
      XatieGeometry.bKickerTop,
      height: kickerHeight,
    );
    runs.add(kickerRun);
    kickerRule = Rect.fromLTWH(
      XatieGeometry.bLeft + kickerRun.width + XatieGeometry.bRuleGap,
      XatieGeometry.bKickerTop + kickerHeight / 2 - 0.5,
      XatieGeometry.bRuleWidth,
      1,
    );
    cursor = XatieGeometry.bKickerTop + kickerHeight + XatieGeometry.bDishesGap;

    TextStyle dishesStyleAt(double size) => xatieSerifStyle(
          size: size,
          weight: XatieTokens.serifWghtRegular,
          color: XatieColors.dishes,
          lineHeight: XatieTypeQuotas.bDishesLineHeight,
          trackingEm: XatieTypeQuotas.bDishesTracking,
        );
    final dishesFit = xatieFitFlow(
      text: dishesText,
      styleAt: dishesStyleAt,
      maxSize: XatieTypeQuotas.bDishesMax,
      minSize: XatieTypeQuotas.bDishesMin,
      lineHeightFactor: XatieTypeQuotas.bDishesLineHeight,
      maxWidth: columnWidth,
      maxLines: XatieTypeQuotas.bDishesMaxLines,
      maxHeight: XatieGeometry.bMaxDishesHeight,
    );
    final dishesTop = cursor;
    final dishesStyle = dishesStyleAt(dishesFit.fontSize);
    for (var i = 0; i < dishesFit.lines.length; i++) {
      final run = _run(
        XatieTextRole.dishes,
        dishesFit.lines[i],
        dishesStyle,
        XatieGeometry.bLeft,
        dishesTop + i * dishesFit.lineBoxHeight,
        height: dishesFit.lineBoxHeight,
      );
      dishesRun ??= run;
      runs.add(run);
    }
    cursor = dishesTop + dishesFit.height;
  }

  if (data.quote.trim().isNotEmpty) {
    final quoted = '「${data.quote.trim()}」';
    TextStyle quoteStyleAt(double size) => xatieKaiStyle(
          size: size,
          color: XatieColors.quoteDeep,
          lineHeight: XatieTypeQuotas.bQuoteLineHeight,
          trackingEm: XatieTypeQuotas.bQuoteTracking,
        );
    final quoteFit = xatieFitFlow(
      text: quoted,
      styleAt: quoteStyleAt,
      maxSize: XatieTypeQuotas.bQuoteMax,
      minSize: XatieTypeQuotas.bQuoteMin,
      lineHeightFactor: XatieTypeQuotas.bQuoteLineHeight,
      maxWidth: columnWidth,
      maxLines: XatieTypeQuotas.bQuoteMaxLines,
      maxHeight: XatieGeometry.bMaxQuoteHeight,
    );
    final quoteTop = dishesText.isNotEmpty
        ? cursor + XatieGeometry.bQuoteGap
        : XatieGeometry.bQuoteTopWithoutDishes;
    final quoteStyle = quoteStyleAt(quoteFit.fontSize);
    for (var i = 0; i < quoteFit.lines.length; i++) {
      final run = _run(
        XatieTextRole.quote,
        quoteFit.lines[i],
        quoteStyle,
        XatieGeometry.bLeft,
        quoteTop + i * quoteFit.lineBoxHeight,
        height: quoteFit.lineBoxHeight,
      );
      quoteRuns.add(run);
      runs.add(run);
    }
    cursor = quoteTop + quoteFit.height;
  }

  XatieSealLayout? seal;
  if (data.verdict != null) {
    seal = _buildSeal(
      data.verdict!,
      left: XatieGeometry.bSealLeft,
      top: XatieTokens.canvasHeight - XatieGeometry.bSealBottom - XatieGeometry.sealHeight,
    );
  }

  final footer = _buildFooter(
    top: XatieGeometry.bFooterTop,
    left: XatieGeometry.bLeft,
    right: XatieGeometry.bRight,
  );
  runs.addAll(<XatieTextRun>[footer.miniGlyph, footer.brand, footer.slogan]);

  return XatieLayout(
    variant: XatieVariant.noPhoto,
    textRuns: List<XatieTextRun>.unmodifiable(runs),
    date: dateRun,
    titleRuns: const <XatieTextRun>[],
    dishes: dishesRun,
    quoteRuns: List<XatieTextRun>.unmodifiable(quoteRuns),
    kicker: kickerRun,
    titleRule: null,
    kickerRule: kickerRule,
    verticalCells: resultCells.cells,
    seal: seal,
    footer: footer,
    heroRect: null,
    focusX: .5,
    focusY: .5,
    contentBottom: cursor,
    contentLimit: XatieGeometry.bContentBottom,
  );
}

XatieSealLayout _buildSeal(XatieVerdict verdict, {required double left, required double top}) {
  final glyphs = <XatieSealGlyph>[];
  const width = XatieGeometry.sealWidth;
  const height = XatieGeometry.sealHeight;
  if (verdict.isFourGlyph) {
    final style = xatieSerifStyle(
      size: XatieTypeQuotas.sealFourSize,
      weight: XatieTokens.serifWghtHeavy,
      color: XatieColors.stampInk,
      lineHeight: XatieTypeQuotas.sealFourLineHeight,
      trackingEm: XatieTypeQuotas.sealFourTracking,
    );
    final chars = verdict.label.characters.toList();
    final rows = <String>[
      chars.sublist(0, math.min(2, chars.length)).join(),
      chars.length > 2 ? chars.sublist(2, math.min(4, chars.length)).join() : '',
    ].where((row) => row.isNotEmpty).toList(growable: false);
    final lineBox = XatieTypeQuotas.sealFourSize * XatieTypeQuotas.sealFourLineHeight;
    final blockTop = (height - rows.length * lineBox) / 2;
    for (var i = 0; i < rows.length; i++) {
      final measured = xatieMeasureText(rows[i], style);
      glyphs.add(XatieSealGlyph(
        text: rows[i],
        style: style,
        left: (width - measured) / 2,
        top: blockTop + i * lineBox,
        width: measured,
        height: lineBox,
      ));
    }
  } else {
    final style = xatieSerifStyle(
      size: XatieTypeQuotas.sealTwoSize,
      weight: XatieTokens.serifWghtHeavy,
      color: XatieColors.stampInk,
      lineHeight: XatieTypeQuotas.sealTwoLineHeight,
      trackingEm: XatieTypeQuotas.sealTwoTracking,
    );
    final lineBox = XatieTypeQuotas.sealTwoSize * XatieTypeQuotas.sealTwoLineHeight;
    final chars = verdict.label.characters.toList(growable: false);
    final blockTop = (height - chars.length * lineBox) / 2;
    for (var i = 0; i < chars.length; i++) {
      final measured = xatieMeasureText(chars[i], style);
      glyphs.add(XatieSealGlyph(
        text: chars[i],
        style: style,
        left: (width - measured) / 2,
        top: blockTop + i * lineBox,
        width: measured,
        height: lineBox,
      ));
    }
  }
  return XatieSealLayout(
    verdict: verdict,
    left: left,
    top: top,
    width: width,
    height: height,
    rotationDeg: XatieGeometry.sealRotationDeg,
    glyphs: List<XatieSealGlyph>.unmodifiable(glyphs),
  );
}

XatieFooterLayout _buildFooter({required double top, required double left, required double right}) {
  const miniSize = XatieGeometry.miniSize;
  final miniStyle = xatieSerifStyle(
    size: XatieTypeQuotas.miniGlyphSize,
    weight: XatieTokens.serifWghtHeavy,
    color: XatieColors.footerInk,
    lineHeight: 1.0,
    trackingEm: 0,
  );
  final miniWidth = xatieMeasureText(_miniGlyphText, miniStyle);
  final miniHeight = XatieTypeQuotas.miniGlyphSize;
  final miniGlyph = XatieTextRun(
    role: XatieTextRole.footerMini,
    text: _miniGlyphText,
    style: miniStyle,
    left: left + (miniSize - miniWidth) / 2,
    top: top + (miniSize - miniHeight) / 2,
    width: miniWidth,
    height: miniHeight,
  );

  final brandStyle = xatieSerifStyle(
    size: XatieTypeQuotas.footerBrandSize,
    weight: XatieTokens.serifWghtRegular,
    color: XatieColors.footerBrand,
    lineHeight: 1.0,
    trackingEm: XatieTypeQuotas.footerBrandTracking,
  );
  final brandWidth = xatieMeasureText(_brandText, brandStyle);
  final brandHeight = XatieTypeQuotas.footerBrandSize;
  final brand = XatieTextRun(
    role: XatieTextRole.footerBrand,
    text: _brandText,
    style: brandStyle,
    left: left + miniSize + XatieGeometry.brandGap,
    top: top + (miniSize - brandHeight) / 2,
    width: brandWidth,
    height: brandHeight,
  );

  final sloganStyle = xatieSerifStyle(
    size: XatieTypeQuotas.footerSloganSize,
    weight: XatieTokens.serifWghtRegular,
    color: XatieColors.footerSlogan,
    lineHeight: 1.0,
    trackingEm: XatieTypeQuotas.footerSloganTracking,
  );
  final sloganWidth = xatieMeasureText(_sloganText, sloganStyle);
  final sloganHeight = XatieTypeQuotas.footerSloganSize;
  final slogan = XatieTextRun(
    role: XatieTextRole.footerSlogan,
    text: _sloganText,
    style: sloganStyle,
    left: right - sloganWidth,
    top: top + (miniSize - sloganHeight) / 2,
    width: sloganWidth,
    height: sloganHeight,
  );

  return XatieFooterLayout(
    top: top,
    left: left,
    right: right,
    miniLeft: left,
    miniTop: top,
    miniSize: miniSize,
    miniGlyph: miniGlyph,
    brand: brand,
    slogan: slogan,
  );
}

/// 包一层只是为了让 _layoutNoPhoto 里能先声明不可变空表再整体替换。
class XatieVerticalCellList {
  const XatieVerticalCellList(this.cells);
  const XatieVerticalCellList.empty() : cells = const <XatieVerticalCell>[];

  final List<XatieVerticalCell> cells;
}
