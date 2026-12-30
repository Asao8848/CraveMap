import 'package:material_ui/material_ui.dart';

/// v0.7.0 回味页与十印成册弹窗的暖墨色板。
abstract final class RecallPalette {
  static const clay = Color(0xFFB5523B);
  static const clayDeep = Color(0xFF9E4530);
  static const olive = Color(0xFF6F8659);

  static const sealRedTop = Color(0xFFCB6745);
  static const sealRedMid = Color(0xFFB24E34);
  static const sealRedBottom = Color(0xFFA4442C);
  static const sealGreenTop = Color(0xFF83986D);
  static const sealGreenMid = Color(0xFF6C8357);
  static const sealGreenBottom = Color(0xFF5F764C);
  static const sealNeutralTop = Color(0xFFC97B5A);
  static const sealNeutralMid = Color(0xFFB96B4E);
  static const sealNeutralBottom = Color(0xFFA65C44);
  static const sealPlainTop = Color(0xFF9A8468);
  static const sealPlainMid = Color(0xFF8B765D);
  static const sealPlainBottom = Color(0xFF7D6A53);

  static const slipTop = Color(0xFFFFF4E7);
  static const slipMid = Color(0xFFFFEBD8);
  static const slipBottom = Color(0xFFFBE1CD);
  static const slipBorder = Color(0xFFE7CBB6);
  static const slipDate = Color(0xFF8C5439);
  static const kicker = Color(0xFFC2704A);

  static const backPageDeep = Color(0xFFF3E3D1);
  static const backPage = Color(0xFFF9EDDF);
  static const backPageBorder = Color(0xFFEFE0D0);
  static const paperBorder = Color(0xFFEFE2D5);
  static const paperShadow = Color(0x543E2C23);

  static const noteTop = Color(0xFFFFF9F1);
  static const noteBottom = Color(0xFFFFF4E9);
  static const noteBar = Color(0xFFE39A72);
  static const noteInk = Color(0xFF3B2A21);

  static const companionDot = Color(0xFF8CA983);
  static const companionInk = Color(0xFF3F563C);

  static const dishNumBg = Color(0xFFFFF0E4);
  static const dishNumInk = Color(0xFFC2704A);
  static const dishNoteInk = Color(0xFF4A382D);
  static const faintInk = Color(0xFFA38C7B);

  static const dishSealRed = Color(0xFFB5523B);
  static const dishSealGreen = Color(0xFF647B50);
  static const dishSealPlain = Color(0xFF8A7468);
  static const sealText = Color(0xFFFFF3E3);

  static const dialogTop = Color(0xFFFFFDF9);
  static const dialogMid = Color(0xFFFFF9EF);
  static const dialogBottom = Color(0xFFFFF2E1);
  static const dialogScrim = Color(0xFF3A2418);
  static const dialogTitle = Color(0xFF3E2C23);
  static const dialogBody = Color(0xFF6A5344);
  static const dialogKicker = Color(0xFFC0663E);
  static const guideTop = Color(0xFFFFF8EE);
  static const guideBottom = Color(0xFFFFF3E3);
  static const guideBorder = Color(0xFFF2DFC9);
  static const guideInk = Color(0xFF7A6251);
  static const oracleTop = Color(0xFFE08A5A);
  static const oracleMid = Color(0xFFC7603D);
  static const oracleBottom = Color(0xFFA9472E);
  static const miniSealIdleBg = Color(0xFFFFF8EF);
  static const miniSealIdleBorder = Color(0xFFE8D3C1);
  static const miniSealIdleInk = Color(0xFFC9AE99);
  static const miniSealLitTop = Color(0xFFE3905E);
  static const miniSealLitMid = Color(0xFFD27449);
  static const miniSealLitBottom = Color(0xFFC4653C);
  static const miniSealLitBorder = Color(0xFFC06A42);
  static const miniSealLitInk = Color(0xFFFFF4E6);
  static const miniTagTop = Color(0xFFE38C5D);
  static const miniTagBottom = Color(0xFFD37445);
  static const knowInk = Color(0xFF8A7468);
  static const goInk = Color(0xFFFFF9F1);
}

BoxDecoration recallSealDecoration(int? verdict, {required bool dish}) {
  final bool red = verdict == 3;
  final bool green = verdict == 2;
  final List<Color> colors;
  if (red) {
    colors = const <Color>[
      RecallPalette.sealRedTop,
      RecallPalette.sealRedMid,
      RecallPalette.sealRedBottom,
    ];
  } else if (green) {
    colors = const <Color>[
      RecallPalette.sealGreenTop,
      RecallPalette.sealGreenMid,
      RecallPalette.sealGreenBottom,
    ];
  } else if (verdict == 1 || verdict == 0) {
    colors = const <Color>[
      RecallPalette.sealNeutralTop,
      RecallPalette.sealNeutralMid,
      RecallPalette.sealNeutralBottom,
    ];
  } else {
    colors = const <Color>[
      RecallPalette.sealPlainTop,
      RecallPalette.sealPlainMid,
      RecallPalette.sealPlainBottom,
    ];
  }
  if (dish) {
    final Color c = red
        ? RecallPalette.dishSealRed
        : green
        ? RecallPalette.dishSealGreen
        : RecallPalette.dishSealPlain;
    return BoxDecoration(
      color: c,
      borderRadius: BorderRadius.circular(7),
    );
  }
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: colors,
    ),
    borderRadius: BorderRadius.circular(15),
  );
}
