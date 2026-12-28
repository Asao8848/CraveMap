import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 席帖成品的唯一视觉真值来源：颜色、尺寸、字族和排版配额都集中在这里。
abstract final class XatieTokens {
  static const double canvasWidth = 1080;
  static const double canvasHeight = 1440;

  static const String serifFamily = 'NotoSerifSC';
  static const String kaiFamily = 'LXGWWenKai';
  static const double serifWghtRegular = 500;
  static const double serifWghtHeavy = 900;
}

abstract final class XatieColors {
  static const Color paperStart = Color(0xFFF5ECDA);
  static const Color paperMid = Color(0xFFF1E6D0);
  static const Color paperEnd = Color(0xFFEDE0C8);
  static const Color grainDark = Color(0xFF4A3420);
  static const Color grainLight = Color(0xFFFFF7E8);

  static const Color ink = Color(0xFF2A1F18);
  static const Color date = Color(0xFF8A6A48);
  static const Color accent = Color(0xFFB5412F);
  static const Color dishes = Color(0xFF5D4A38);
  static const Color quoteWarm = Color(0xFF382A20);
  static const Color quoteDeep = Color(0xFF34261D);
  static const Color kicker = Color(0xFFA0815F);

  static const Color stampRed = Color(0xFFB23C2C);
  static const Color stampOlive = Color(0xFF6C6836);
  static const Color stampMuted = Color(0xFF6F6258);
  static const Color stampInk = Color(0xFFFCEFE2);
  static const Color stampInnerRed = Color(0x8CFFECD6);
  static const Color stampInnerNeutral = Color(0x80FFF0D6);
  static const Color stampRim = Color(0x52FFF0E0);
  static const Color stampShadow = Color(0x47281A0A);

  static const Color footerRed = Color(0xFFB5412F);
  static const Color footerInk = Color(0xFFFBEFE2);
  static const Color footerRing = Color(0x59FFF0DC);
  static const Color footerBrand = Color(0xFF6D5641);
  static const Color footerSlogan = Color(0xFF8A6A48);

  static const Color frameOuter = Color(0x617A5834);
  static const Color frameInner = Color(0x387A5834);
  static const Color fineRule = Color(0x737A5834);
  static const Color warmGlow = Color(0xFFBE8446);
  static const Color ringOlive = Color(0x386C6836);
  static const Color heroShade = Color(0xFF1E1208);
  static const Color heroShadeClear = Color(0x001E1208);
}

abstract final class XatieGeometry {
  static const double margin = 84;
  static const double bodyWidth = 912;
  static const double photoTextLeft = margin;

  static const double heroAHeight = 760;
  static const double heroCHeight = 880;
  static const double photoFocusAX = .50;
  static const double photoFocusAY = .52;
  static const double photoFocusCX = .50;
  static const double photoFocusCY = .46;

  static const double bodyATop = 816;
  static const double bodyCTop = 920;
  static const double dateGapA = 20;
  static const double dateGapC = 8;
  static const double ruleGap = 26;
  static const double ruleWidth = 64;
  static const double ruleHeight = 4;
  static const double ruleRadius = 2;
  static const double dishesGapA = 26;
  static const double dishesGapC = 12;
  static const double quoteGapA = 28;
  static const double quoteGapC = 16;
  static const double bodyBottomA = 1328;
  static const double bodyBottomC = 1338;

  static const double dateBottomLimit = 42;
  static const double footerHeight = 46;
  static const double footerATop = 1336;
  static const double footerCTop = 1346;
  static const double miniSize = 46;
  static const double miniRadius = 6;
  static const double brandGap = 16;

  static const double sealWidth = 118;
  static const double sealHeight = 128;
  static const double sealRadius = 10;
  static const double sealRotationDeg = 4;
  static const double sealRightA = 84;
  static const double sealTopA = 688;
  static const double sealTopC = 806;

  static const double bLeft = 118;
  static const double bRight = 962;
  static const double bContentWidth = 640;
  static const double bFrameOuterInset = 44;
  static const double bFrameOuterWidth = 2;
  static const double bFrameInnerInset = 57;
  static const double bFrameInnerWidth = 1;
  static const double bDateTop = 112;
  static const double bVerticalTop = 196;
  static const double bVerticalRight = 968;
  static const double bVerticalWidth = 190;
  static const double bVerticalHeight = 1024;
  static const int bVerticalMaxUnits = 30;
  static const int bVerticalKeepBeforeEllipsis = 29;
  static const double bVerticalStepRatio = 1.12;
  static const double bKickerTop = 300;
  static const double bDishesGap = 34;
  static const double bQuoteGap = 92;
  static const double bQuoteTopWithoutDishes = 300;
  static const double bRuleWidth = 90;
  static const double bRuleGap = 20;
  static const double bSealLeft = 118;
  static const double bSealBottom = 178;
  static const double bFooterTop = 1288;
  static const double bContentBottom = 1110;
  static const double bMaxDishesHeight = 137;
  static const double bMaxQuoteHeight = 488;

  static const double bGlowDiameter = 610;
  static const double bGlowTop = 210;
  static const double bGlowOverhangRight = 150;
  static const double bGlowCenterX = .36;
  static const double bGlowCenterY = .32;
  static const double bGlowRadiusFactor = .68;
  static const double bRingDiameter = 190;
  static const double bRingRight = 120;
  static const double bRingTop = 476;
  static const double bRingStroke = 2;
}

/// 各变体的字号区间与配额。字号按整数逐级收敛，不连续缩放。
abstract final class XatieTypeQuotas {
  static const double dateSize = 30;
  static const double dateHeight = 1.3;
  static const double dateTracking = .16;

  static const double shopAMax = 110;
  static const double shopAMin = 64;
  static const double shopALineHeight = 1.18;
  static const double shopATracking = .04;
  static const int shopAMaxLines = 2;
  static const double shopAHeightBudget = 152;

  static const double shopCMax = 92;
  static const double shopCMin = 60;
  static const double shopCLineHeight = 1.16;
  static const double shopCTracking = .04;
  static const int shopCMaxLines = 2;
  static const double shopCHeightBudget = 140;

  static const double dishesAMax = 35;
  static const double dishesAMin = 24;
  static const double dishesALineHeight = 1.2;
  static const double dishesATracking = .05;
  static const double dishesAMaxHeight = 42;

  static const double quoteAMax = 56;
  static const double quoteAMin = 28;
  static const double quoteALineHeight = 1.5;
  static const int quoteAMaxLines = 4;
  static const double quoteAHeightBudget = 168;

  static const double dishesCMax = 32;
  static const double dishesCMin = 24;
  static const double dishesCLineHeight = 1.25;
  static const double dishesCTracking = .05;
  static const double dishesCMaxHeight = 40;

  static const double quoteCMax = 52;
  static const double quoteCMin = 30;
  static const double quoteCLineHeight = 1.46;
  static const int quoteCMaxLines = 3;
  static const double quoteCHeightBudget = 152;

  static const double bVerticalMax = 142;
  static const double bVerticalMin = 60;
  static const double bVerticalLineHeight = 1.12;
  static const double bVerticalTracking = .07;

  static const double bKickerSize = 28;
  static const double bKickerHeight = 1.5;
  static const double bKickerTracking = .34;

  static const double bDishesMax = 36;
  static const double bDishesMin = 24;
  static const double bDishesLineHeight = 1.9;
  static const double bDishesTracking = .05;
  static const int bDishesMaxLines = 3;

  static const double bQuoteMax = 60;
  static const double bQuoteMin = 36;
  static const double bQuoteLineHeight = 1.72;
  static const double bQuoteTracking = .02;
  static const int bQuoteMaxLines = 7;

  static const double footerBrandSize = 28;
  static const double footerBrandTracking = .14;
  static const double footerSloganSize = 30;
  static const double footerSloganTracking = .28;
  static const double miniGlyphSize = 30;

  static const double sealTwoSize = 46;
  static const double sealTwoLineHeight = 1.02;
  static const double sealTwoTracking = .02;
  static const double sealFourSize = 42;
  static const double sealFourLineHeight = 1.0;
  static const double sealFourTracking = .02;
  static const double sealRadius = 10;
  static const double sealInnerInset = 7;
  static const double sealInnerRadius = 5;
  static const double sealInnerStroke = 2;
  static const double sealRimInset = 2;
  static const double sealRimStroke = 4;
  static const double sealShadowBlur = 24;
  static const double sealShadowOffsetY = 10;
}

FontWeight xatieWeightFor(double wght) {
  final index = (wght / 100).round().clamp(1, 9) - 1;
  return FontWeight.values[index];
}

TextStyle xatieSerifStyle({
  required double size,
  required double weight,
  required Color color,
  required double lineHeight,
  required double trackingEm,
}) {
  return TextStyle(
    fontFamily: XatieTokens.serifFamily,
    fontSize: size,
    fontWeight: xatieWeightFor(weight),
    fontVariations: <ui.FontVariation>[ui.FontVariation('wght', weight)],
    color: color,
    height: lineHeight,
    letterSpacing: size * trackingEm,
    leadingDistribution: TextLeadingDistribution.even,
  );
}

TextStyle xatieKaiStyle({
  required double size,
  required Color color,
  required double lineHeight,
  required double trackingEm,
}) {
  return TextStyle(
    fontFamily: XatieTokens.kaiFamily,
    fontSize: size,
    color: color,
    height: lineHeight,
    letterSpacing: size * trackingEm,
    leadingDistribution: TextLeadingDistribution.even,
  );
}
