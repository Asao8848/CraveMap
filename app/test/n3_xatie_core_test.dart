// N3「席帖」独立验收：纯函数 / 投影 / 文本收敛 / 版式几何。
// 本文件只调用 lib/ 的公开接口做观测，不修改任何生产代码；不含真实记录。
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_map/data/models.dart';
import 'package:food_map/xatie/xatie_card.dart';
import 'package:food_map/xatie/xatie_layout.dart';
import 'package:food_map/xatie/xatie_result.dart';
import 'package:food_map/xatie/xatie_service.dart';
import 'package:food_map/xatie/xatie_text_layout.dart';
import 'package:food_map/xatie/xatie_tokens.dart';

const double _eps = 1e-6;

String _repeat(String unit, int times) => List.filled(times, unit).join();

XatieCardData _data(
  XatieVariant variant, {
  String name = '巷口面馆',
  List<String> dishes = const <String>['红烧牛肉面', '凉拌黄瓜'],
  String quote = '汤头是清的，牛肉炖得刚好。',
  XatieVerdict? verdict = XatieVerdict.stillCraving,
  String date = '2026.12.28',
  String? photo = 'photos/a.png',
}) =>
    XatieCardData(
      variant: variant,
      dateText: date,
      shopName: name,
      dishNames: dishes,
      verdict: verdict,
      quote: quote,
      photoPath: variant == XatieVariant.noPhoto ? null : photo,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('日期与引文首句', () {
    test('formatXatieDate：空值、补零、UTC 偏移跨日', () {
      expect(formatXatieDate(null), '');
      final ms = DateTime.utc(2026, 12, 28, 20, 0, 0).millisecondsSinceEpoch;
      expect(formatXatieDate(ms, utcOffset: Duration.zero), '2026.12.28');
      expect(
        formatXatieDate(ms, utcOffset: const Duration(hours: 8)),
        '2026.12.29',
      );
      expect(
        formatXatieDate(
          DateTime.utc(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch,
          utcOffset: Duration.zero,
        ),
        '2026.01.02',
      );
      final jan = DateTime.utc(2026, 1, 1, 2, 0, 0).millisecondsSinceEpoch;
      expect(
        formatXatieDate(jan, utcOffset: const Duration(hours: 8)),
        '2026.01.01',
      );
    });

    test('firstXatieSentence：只取首句，引号/连续终止符/换行按规则收束', () {
      expect(firstXatieSentence(null), '');
      expect(firstXatieSentence('   '), '');
      expect(firstXatieSentence('第一句。第二句'), '第一句。');
      expect(firstXatieSentence('真的吗？当然。'), '真的吗？');
      expect(firstXatieSentence('真的吗？！当然。'), '真的吗？！');
      expect(firstXatieSentence('他说：“好。”然后走了。'), '他说：“好。”');
      expect(firstXatieSentence('“引号里第一句。”后面'), '“引号里第一句。”');
      expect(firstXatieSentence('第一行\r\n第二行'), '第一行');
      expect(firstXatieSentence('没有句末标点\n第二行'), '没有句末标点');
      expect(firstXatieSentence('  没有句末标点  '), '没有句末标点');
      expect(firstXatieSentence('。！？……真正第一句；下一句'), '……真正第一句；');
      expect(firstXatieSentence('英文! Next'), '英文!');
      expect(firstXatieSentence('分号；后面不算'), '分号；');
    });
  });

  group('馋度与卡片投影', () {
    test('XatieVerdict.fromShop 只认 0..3，其余缺失', () {
      expect(XatieVerdict.fromShop(3), XatieVerdict.stillCraving);
      expect(XatieVerdict.fromShop(2), XatieVerdict.onPoint);
      expect(XatieVerdict.fromShop(1), XatieVerdict.satisfied);
      expect(XatieVerdict.fromShop(0), XatieVerdict.notMatching);
      for (final raw in <int?>[null, -1, 4, 99]) {
        expect(XatieVerdict.fromShop(raw), isNull);
      }
      expect(XatieVerdict.stillCraving.label, '还馋');
      expect(XatieVerdict.satisfied.label, '解馋');
      expect(XatieVerdict.onPoint.label, '对味');
      expect(XatieVerdict.notMatching.label, '没对上口');
      expect(XatieVerdict.notMatching.isFourGlyph, isTrue);
      expect(XatieVerdict.stillCraving.isFourGlyph, isFalse);
      expect(XatieVerdict.stillCraving.color, XatieColors.stampRed);
      expect(XatieVerdict.satisfied.color, XatieColors.stampRed);
      expect(XatieVerdict.onPoint.color, XatieColors.stampOlive);
      expect(XatieVerdict.notMatching.color, XatieColors.stampMuted);
    });

    test('fromShop(A 菜品照)：白名单字段、去空菜名、单句引文、不携带隐私字段', () {
      final createdAt = DateTime.utc(2026, 12, 28, 20, 0, 0).millisecondsSinceEpoch;
      final shop = Shop(
        id: 7,
        name: '  巷口面馆  ',
        lat: 31.234567,
        lng: 121.456789,
        address: '合成路 1 号',
        category: '面馆',
        verdict: 3,
        note: '汤头是清的。第二句不印。',
        tablePhotoPath: 'photos/table-secret.png',
        companions: const <String>['同席甲', '同席乙'],
        dishes: const <Dish>[
          Dish(id: 1, name: ' 红烧牛肉面 ', note: '菜笔记不印', verdict: 2, photoPath: 'photos/d1.png'),
          Dish(id: 2, name: '   '),
          Dish(id: 3, name: '凉拌黄瓜 ', photoPath: 'photos/d3.png'),
        ],
        createdAt: createdAt,
      );
      final data = XatieCardData.fromShop(
        shop,
        variant: XatieVariant.dishPhoto,
        photoPath: 'photos/d3.png',
        utcOffset: const Duration(hours: 8),
      );
      expect(data.variant, XatieVariant.dishPhoto);
      expect(data.dateText, '2026.12.29');
      expect(data.shopName, '巷口面馆');
      expect(data.dishNames, <String>['红烧牛肉面', '凉拌黄瓜']);
      expect(data.dishesLine, '红烧牛肉面 · 凉拌黄瓜');
      expect(data.verdict, XatieVerdict.stillCraving);
      expect(data.quote, '汤头是清的。');
      expect(data.photoPath, 'photos/d3.png');

      final map = data.toInspectableMap();
      expect(
        map.keys.toSet(),
        <String>{'variant', 'dateText', 'shopName', 'dishNames', 'verdict', 'quote', 'photoPath'},
      );
      final flat = map.values.map((v) => '$v').join('|');
      for (final secret in <String>['同席甲', '同席乙', '合成路', '31.234567', '121.456789', '菜笔记不印', '第二句不印']) {
        expect(flat.contains(secret), isFalse, reason: '白名单外字段泄漏：$secret');
      }
      expect(map['variant'], 'dishPhoto');
      expect(map['verdict'], 'stillCraving');
    });

    test('fromShop：三种变体的选图规则与空值降级', () {
      final shop = Shop(
        name: ' 小馆 ',
        verdict: 9,
        note: null,
        tablePhotoPath: 'photos/table.png',
        dishes: const <Dish>[Dish(name: '   '), Dish(name: '蒸鱼')],
      );
      final a = XatieCardData.fromShop(shop, variant: XatieVariant.dishPhoto, photoPath: 'photos/dish.png');
      expect(a.photoPath, 'photos/dish.png');
      final aNoExplicit = XatieCardData.fromShop(shop, variant: XatieVariant.dishPhoto);
      expect(aNoExplicit.photoPath, isNull);
      final c = XatieCardData.fromShop(shop, variant: XatieVariant.tablePhoto);
      expect(c.photoPath, 'photos/table.png');
      final cOverride = XatieCardData.fromShop(shop, variant: XatieVariant.tablePhoto, photoPath: 'photos/override.png');
      expect(cOverride.photoPath, 'photos/override.png');
      final b = XatieCardData.fromShop(shop, variant: XatieVariant.noPhoto, photoPath: 'photos/ignored.png');
      expect(b.photoPath, isNull);
      for (final d in <XatieCardData>[a, c, b, cOverride]) {
        expect(d.shopName, '小馆');
        expect(d.verdict, isNull);
        expect(d.quote, '');
        expect(d.dateText, '');
        expect(d.dishNames, <String>['蒸鱼']);
      }
    });

    test('XatieCardData 入参列表不被改写，dishNames 不可变', () {
      final input = <String>[' A ', '  ', 'B'];
      final data = XatieCardData(
        variant: XatieVariant.noPhoto,
        dateText: '',
        shopName: 'x',
        dishNames: input,
        verdict: null,
        quote: '',
        photoPath: null,
      );
      expect(input, <String>[' A ', '  ', 'B']);
      expect(data.dishNames, <String>['A', 'B']);
      expect(() => data.dishNames.add('C'), throwsUnsupportedError);
    });
  });

  group('字体样式 token', () {
    test('字重映射与两套字体族', () {
      expect(xatieWeightFor(100), FontWeight.w100);
      expect(xatieWeightFor(500), FontWeight.w500);
      expect(xatieWeightFor(900), FontWeight.w900);
      expect(xatieWeightFor(10), FontWeight.w100);
      expect(xatieWeightFor(990), FontWeight.w900);
      final serif = xatieSerifStyle(
        size: 42,
        weight: 900,
        color: XatieColors.ink,
        lineHeight: 1.18,
        trackingEm: .04,
      );
      expect(serif.fontFamily, 'NotoSerifSC');
      expect(serif.fontSize, 42);
      expect(serif.fontWeight, FontWeight.w900);
      expect(serif.height, closeTo(1.18, 1e-9));
      expect(serif.letterSpacing, closeTo(42 * .04, 1e-9));
      expect(serif.color, XatieColors.ink);
      final kai = xatieKaiStyle(
        size: 56,
        color: XatieColors.quoteDeep,
        lineHeight: 1.5,
        trackingEm: 0,
      );
      expect(kai.fontFamily, 'LXGWWenKai');
      expect(kai.fontSize, 56);
      expect(kai.height, closeTo(1.5, 1e-9));
      expect(kai.color, XatieColors.quoteDeep);
    });
  });

  group('B 竖排店名收敛', () {
    const table = <int, List<int>>{
      1: <int>[142, 1, 1, 0],
      2: <int>[142, 1, 2, 0],
      6: <int>[142, 1, 6, 0],
      7: <int>[130, 1, 7, 0],
      8: <int>[114, 1, 8, 0],
      9: <int>[101, 1, 9, 0],
      10: <int>[91, 1, 10, 0],
      11: <int>[84, 2, 6, 5],
      15: <int>[84, 2, 8, 7],
      16: <int>[84, 2, 8, 8],
      20: <int>[84, 2, 10, 10],
      21: <int>[83, 2, 11, 10],
      23: <int>[76, 2, 12, 11],
      24: <int>[76, 2, 12, 12],
      25: <int>[70, 2, 13, 12],
      27: <int>[65, 2, 14, 13],
      29: <int>[60, 2, 15, 14],
      30: <int>[60, 2, 15, 15],
    };

    for (final entry in table.entries) {
      final n = entry.key;
      final want = entry.value;
      test('$n 字：字号 ${want[0]}，${want[1]} 列，右 ${want[2]} 左 ${want[3]}', () {
        final text = _repeat('字', n);
        final fit = xatieFitVertical(text);
        expect(fit.fontSize, want[0].toDouble());
        expect(fit.columns, want[1]);
        expect(fit.rightCount, want[2]);
        expect(fit.leftCount, want[3]);
        expect(fit.truncated, isFalse);
        expect(fit.glyphs.length, n);
        expect(fit.glyphs.join(), text);
        expect(fit.rightCount + fit.leftCount, fit.glyphs.length);
        expect(fit.step, closeTo(fit.fontSize * 1.12, 1e-9));
        expect(fit.rightCount * fit.step, lessThanOrEqualTo(1024 + 1e-6));
        expect(fit.step, greaterThanOrEqualTo(60 * 1.12 - 1e-9));
      });
    }

    test('7/10/11/20/21/29/30 跨列边界与空串', () {
      expect(xatieFitVertical('').glyphs, isEmpty);
      expect(xatieFitVertical('   ').glyphs, isEmpty);
      expect(xatieFitVertical('  ').columns, 0);
      expect(xatieFitVertical('   ').fontSize, 142);
      expect(xatieFitVertical('字' * 7).fontSize, 130);
      expect(xatieFitVertical('字' * 10).fontSize, 91);
      expect(xatieFitVertical('字' * 11).fontSize, 84);
      expect(xatieFitVertical('字' * 20).fontSize, 84);
      expect(xatieFitVertical('字' * 21).fontSize, 83);
      expect(xatieFitVertical('字' * 29).fontSize, 60);
      expect(xatieFitVertical('字' * 30).fontSize, 60);
    });

    test('超过 30 字素：保留前 29 + 省略号，占 30 格', () {
      for (final n in <int>[31, 45, 60, 120]) {
        final raw = _repeat('字', n);
        final fit = xatieFitVertical(raw);
        expect(fit.truncated, isTrue);
        expect(fit.glyphs.length, 30);
        expect(fit.glyphs.last, '…');
        expect(fit.glyphs.take(29).join(), raw.substring(0, 29));
        expect(fit.fontSize, 60);
        expect(fit.columns, 2);
        expect(fit.rightCount, 15);
        expect(fit.leftCount, 15);
      }
    });

    test('竖排按字素计数，不拆组合字符', () {
      const family = '👨‍👩‍👧';
      final fit = xatieFitVertical('$family$family$family');
      expect(fit.glyphs.length, 3);
      expect(fit.glyphs, <String>[family, family, family]);
      final long = xatieFitVertical(_repeat(family, 35));
      expect(long.truncated, isTrue);
      expect(long.glyphs.length, 30);
      expect(long.glyphs.last, '…');
    });
  });

  group('A/C 店名 · 菜名 · 引文收敛', () {
    TextStyle titleA(double size) => xatieSerifStyle(
          size: size,
          weight: 900,
          color: XatieColors.ink,
          lineHeight: 1.18,
          trackingEm: .04,
        );
    TextStyle titleC(double size) => xatieSerifStyle(
          size: size,
          weight: 900,
          color: XatieColors.ink,
          lineHeight: 1.16,
          trackingEm: .04,
        );
    XatieTextFit fitTitleA(String text) => xatieFitTitle(
          text: text,
          styleAt: titleA,
          maxSize: 110,
          minSize: 64,
          lineHeightFactor: 1.18,
          maxWidth: 912,
          maxLines: 2,
          maxHeight: 152,
        );
    XatieTextFit fitTitleC(String text) => xatieFitTitle(
          text: text,
          styleAt: titleC,
          maxSize: 92,
          minSize: 60,
          lineHeightFactor: 1.16,
          maxWidth: 912,
          maxLines: 2,
          maxHeight: 140,
        );

    test('空文本不产行、不虚报截断', () {
      for (final fit in <XatieTextFit>[fitTitleA('   '), fitTitleC('')]) {
        expect(fit.lines, isEmpty);
        expect(fit.truncated, isFalse);
        expect(fit.height, 0);
      }
      expect(fitTitleA('').fontSize, 110);
      expect(fitTitleC('').fontSize, 92);
    });

    test('短店名保持基准字号，A110 / C92', () {
      final a = fitTitleA('巷口面馆');
      expect(a.fontSize, 110);
      expect(a.lines, <String>['巷口面馆']);
      expect(a.truncated, isFalse);
      expect(a.lineBoxHeight, closeTo(110 * 1.18, 1e-9));
      expect(a.height, closeTo(110 * 1.18, 1e-9));
      final c = fitTitleC('老友火锅');
      expect(c.fontSize, 92);
      expect(c.lines, <String>['老友火锅']);
      expect(c.truncated, isFalse);
      expect(c.height, closeTo(92 * 1.16, 1e-9));
    });

    test('超长店名在下限折行，最多两行，末行省略号，不超宽不超高', () {
      final raw = _repeat('长', 40);
      for (final entry in <String, XatieTextFit>{'A': fitTitleA(raw), 'C': fitTitleC(raw)}.entries) {
        final fit = entry.value;
        final isA = entry.key == 'A';
        final minSize = isA ? 64.0 : 60.0;
        final lh = isA ? 1.18 : 1.16;
        final styleAt = isA ? titleA : titleC;
        expect(fit.fontSize, minSize, reason: entry.key);
        expect(fit.truncated, isTrue, reason: entry.key);
        expect(fit.lines.length, 2, reason: entry.key);
        expect(fit.lines.last.endsWith('…'), isTrue, reason: entry.key);
        expect(fit.height, closeTo(2 * minSize * lh, 1e-9));
        expect(fit.height, lessThanOrEqualTo(isA ? 152 : 140));
        for (final line in fit.lines) {
          expect(xatieMeasureText(line, styleAt(fit.fontSize)), lessThanOrEqualTo(912 + 1e-6));
        }
        final kept = fit.lines[0].replaceAll('…', '').length + fit.lines[1].replaceAll('…', '').length;
        expect(kept, lessThan(raw.length));
        expect(kept, greaterThan(0));
      }
    });

    test('A 单行菜名 35→24：短名不缩，长名单行截断', () {
      XatieTextFit fitDishes(String text) => xatieFitSingleLine(
            text: text,
            styleAt: (s) => xatieSerifStyle(
              size: s,
              weight: 500,
              color: XatieColors.dishes,
              lineHeight: 1.2,
              trackingEm: .05,
            ),
            maxSize: 35,
            minSize: 24,
            lineHeightFactor: 1.2,
            maxWidth: 912,
            maxHeight: 42,
          );
      final short = fitDishes('红烧牛肉面 · 凉拌黄瓜');
      expect(short.fontSize, 35);
      expect(short.lines.length, 1);
      expect(short.truncated, isFalse);
      expect(short.height, closeTo(42, 1e-9));
      final long = fitDishes(_repeat('菜', 80));
      expect(long.fontSize, 24);
      expect(long.lines.length, 1);
      expect(long.truncated, isTrue);
      expect(long.lines.single.endsWith('…'), isTrue);
      expect(long.height, closeTo(28.8, 1e-9));
      expect(
        xatieMeasureText(long.lines.single, xatieSerifStyle(size: 24, weight: 500, color: XatieColors.dishes, lineHeight: 1.2, trackingEm: .05)),
        lessThanOrEqualTo(912 + 1e-6),
      );
    });

    test('xatieFitFlow：短段落用基准字号，长段落缩到下限并截断在预算内', () {
      XatieTextFit flow(String text, {double tracking = 0, bool kai = false}) => xatieFitFlow(
            text: text,
            styleAt: (s) => kai
                ? xatieKaiStyle(size: s, color: XatieColors.quoteDeep, lineHeight: 1.5, trackingEm: tracking)
                : xatieSerifStyle(size: s, weight: 500, color: XatieColors.dishes, lineHeight: 1.5, trackingEm: tracking),
            maxSize: 56,
            minSize: 28,
            lineHeightFactor: 1.5,
            maxWidth: 912,
            maxLines: 4,
            maxHeight: 168,
          );
      final empty = flow('   ');
      expect(empty.lines, isEmpty);
      expect(empty.truncated, isFalse);
      expect(empty.fontSize, 56);
      expect(empty.height, 0);
      final short = flow('短短一句。');
      expect(short.fontSize, 56);
      expect(short.lines, <String>['短短一句。']);
      expect(short.truncated, isFalse);
      expect(short.height, closeTo(84, 1e-9));

      final raw = _repeat('长', 200);
      final long = flow(raw);
      expect(long.fontSize, 28);
      expect(long.truncated, isTrue);
      expect(long.lines.length, 4);
      expect(long.lines.last.endsWith('…'), isTrue);
      expect(long.height, closeTo(168, 1e-9));
      expect(long.height, lessThanOrEqualTo(168 + 1e-6));
      for (final line in long.lines) {
        expect(
          xatieMeasureText(line, xatieSerifStyle(size: 28, weight: 500, color: XatieColors.dishes, lineHeight: 1.5, trackingEm: 0)),
          lessThanOrEqualTo(912 + 1e-6),
        );
      }
      final kept = long.lines.join().replaceAll('…', '').length;
      expect(kept, lessThan(raw.length));
      // 28 号字在 912 宽里每行约 32 字，四行容量约 128；应尽量保留而不是提前截掉。
      expect(kept, greaterThan(120));
    });

    test('折行禁则：收束标点不落行首，开启标点不落行尾，且不丢字', () {
      const noStart = '。，、；：？！）］｝」』】》〉〕〗〙〛”’…‥·';
      const noEnd = '（［｛「『【《〈〔〖〘〚“‘';
      final raw = _repeat('一二三四五六七八九十。', 6);
      final fit = xatieFitTitle(
        text: raw,
        styleAt: titleA,
        maxSize: 28,
        minSize: 28,
        lineHeightFactor: 1.2,
        maxWidth: 300,
        maxLines: 30,
        maxHeight: 3000,
      );
      expect(fit.truncated, isFalse);
      expect(fit.lines.length, greaterThan(2));
      expect(fit.lines.join(), raw);
      for (var i = 0; i < fit.lines.length; i++) {
        final line = fit.lines[i];
        expect(line, isNotEmpty);
        if (i > 0) {
          expect(noStart.contains(line.characters.first), isFalse, reason: '第 ${i + 1} 行以禁则标点开头：$line');
        }
        expect(noEnd.contains(line.characters.last), isFalse, reason: '第 ${i + 1} 行以开启标点结尾：$line');
      }
      final rawOpen = _repeat('一二三四五六七八「九十」', 5);
      final fitOpen = xatieFitTitle(
        text: rawOpen,
        styleAt: titleA,
        maxSize: 28,
        minSize: 28,
        lineHeightFactor: 1.2,
        maxWidth: 300,
        maxLines: 30,
        maxHeight: 3000,
      );
      expect(fitOpen.lines.join(), rawOpen);
      for (var i = 0; i < fitOpen.lines.length; i++) {
        final line = fitOpen.lines[i];
        if (i > 0) expect(noStart.contains(line.characters.first), isFalse, reason: line);
        expect(noEnd.contains(line.characters.last), isFalse, reason: line);
      }
    });
  });

  group('版式 A（菜品照）/ B（没照片）/ C（同席照）', () {
    XatieLayout layoutOf(
      XatieVariant variant, {
      String name = '巷口面馆',
      List<String> dishes = const <String>['红烧牛肉面', '凉拌黄瓜'],
      String quote = '汤头是清的。',
      XatieVerdict? verdict = XatieVerdict.stillCraving,
      String date = '2026.12.28',
    }) =>
        computeXatieLayout(_data(
          variant,
          name: name,
          dishes: dishes,
          quote: quote,
          verdict: verdict,
          date: date,
          photo: 'photos/a.png',
        ));

    void expectWithinCanvas(XatieLayout layout) {
      for (final run in layout.textRuns) {
        expect(run.width, greaterThanOrEqualTo(0), reason: '${run.role} ${run.text}');
        expect(run.height, greaterThanOrEqualTo(0), reason: '${run.role} ${run.text}');
        expect(run.left, greaterThanOrEqualTo(-_eps), reason: '${run.role} ${run.text}');
        expect(run.top, greaterThanOrEqualTo(-_eps), reason: '${run.role} ${run.text}');
        expect(run.left + run.width, lessThanOrEqualTo(1080 + 1e-4), reason: '${run.role} ${run.text}');
        expect(run.top + run.height, lessThanOrEqualTo(1440 + 1e-4), reason: '${run.role} ${run.text}');
      }
    }

    void expectNoOverlap(XatieLayout layout, String label) {
      final runs = layout.textRuns;
      for (var i = 0; i < runs.length; i++) {
        for (var j = i + 1; j < runs.length; j++) {
          final a = runs[i];
          final b = runs[j];
          // 相邻行盒共用行高边界，浮点舍入容差 0.05px；超过才算压字。
          final hit = a.bounds.intersect(b.bounds);
          expect(hit.width > 0.05 && hit.height > 0.05, isFalse,
              reason: '$label 文本重叠：${a.role}《${a.text}》${a.bounds} × ${b.role}《${b.text}》${b.bounds} 交叠 ${hit.width.toStringAsFixed(4)}×${hit.height.toStringAsFixed(4)}');
        }
      }
      final seal = layout.seal;
      if (seal != null) {
        for (final run in runs) {
          expect(seal.bounds.overlaps(run.bounds), isFalse, reason: '$label 印章压字：${run.role}《${run.text}》${run.bounds}');
        }
        expect(seal.left, greaterThanOrEqualTo(0));
        expect(seal.top, greaterThanOrEqualTo(0));
        expect(seal.left + seal.width, lessThanOrEqualTo(1080));
        expect(seal.top + seal.height, lessThanOrEqualTo(1440));
      }
      for (final rule in <Rect?>[layout.titleRule, layout.kickerRule]) {
        if (rule == null) continue;
        for (final run in runs) {
          expect(rule.overlaps(run.bounds), isFalse, reason: '$label 细线压字：$rule × ${run.role}《${run.text}》${run.bounds}');
        }
      }
      for (var i = 0; i < layout.verticalCells.length; i++) {
        final c = layout.verticalCells[i];
        for (var j = i + 1; j < layout.verticalCells.length; j++) {
          final other = layout.verticalCells[j];
          final hit = c.bounds.intersect(other.bounds);
          expect(hit.width > 0.05 && hit.height > 0.05, isFalse,
              reason: '$label 竖排格重叠：《${c.glyph}》col=${c.column} row=${c.row} size=${c.fontSize} cellLeft=${c.cellLeft} top=${c.top} step=${c.step} bounds=${c.bounds} × 《${other.glyph}》col=${other.column} row=${other.row} size=${other.fontSize} cellLeft=${other.cellLeft} top=${other.top} step=${other.step} bounds=${other.bounds} 交叠 ${hit.width.toStringAsFixed(4)}×${hit.height.toStringAsFixed(4)}');
        }
        for (final run in runs) {
          expect(c.bounds.overlaps(run.bounds), isFalse, reason: '$label 竖排格压字：${c.glyph} ${c.bounds} × ${run.role}《${run.text}》${run.bounds}');
        }
        expect(c.inkBounds.left, greaterThanOrEqualTo(-_eps), reason: '$label 竖排墨迹出左边界');
        expect(c.inkBounds.right, lessThanOrEqualTo(1080 + 1e-4), reason: '$label 竖排墨迹出右边界');
        expect(c.inkBounds.top, greaterThanOrEqualTo(-_eps));
        expect(c.inkBounds.bottom, lessThanOrEqualTo(1440 + 1e-4));
      }
      final footer = layout.footer;
      expect(footer.miniGlyph.text, '馋');
      expect(footer.brand.text, 'CraveMap');
      expect(footer.slogan.text, '席有余人');
      expect(footer.miniRect.width, 46);
      expect(footer.miniRect.height, 46);
      expect(footer.miniGlyph.bounds.left, greaterThanOrEqualTo(footer.miniRect.left - _eps));
      expect(footer.miniGlyph.bounds.right, lessThanOrEqualTo(footer.miniRect.right + _eps));
      expect(footer.miniGlyph.bounds.top, greaterThanOrEqualTo(footer.miniRect.top - _eps));
      expect(footer.miniGlyph.bounds.bottom, lessThanOrEqualTo(footer.miniRect.bottom + _eps));
      expect(footer.brand.left, greaterThan(footer.miniRect.right));
      expect(footer.slogan.bounds.right, closeTo(footer.right, 1e-4));
      expect(footer.slogan.left, greaterThan(footer.brand.left + footer.brand.width));
    }

    test('A 菜品照：几何锚点与正文顺序', () {
      final layout = layoutOf(XatieVariant.dishPhoto, name: '巷口面馆', verdict: XatieVerdict.stillCraving);
      expect(layout.variant, XatieVariant.dishPhoto);
      expect(layout.heroRect, const Rect.fromLTWH(0, 0, 1080, 760));
      expect(layout.focusX, .50);
      expect(layout.focusY, .52);
      expect(layout.footer.top, 1336);
      expect(layout.footer.left, 84);
      expect(layout.footer.right, 996);
      expect(layout.contentLimit, 1328);
      expect(layout.contentBottom, lessThanOrEqualTo(1328 + 1e-6));
      expect(layout.date, isNotNull);
      expect(layout.date!.left, 84);
      expect(layout.date!.top, 816);
      expect(layout.date!.text, '2026.12.28');
      // XatieTypeQuotas：dateSize 30 × dateHeight 1.3 = 39。
      expect(layout.date!.height, closeTo(39.0, 1e-9));
      expect(layout.titleRuns, isNotEmpty);
      expect(layout.titleRuns.first.top, closeTo(816 + 39.0 + 20, 1e-9));
      expect(layout.titleRuns.first.left, 84);
      expect(layout.titleRuns.first.style.fontFamily, 'NotoSerifSC');
      expect(layout.titleRule, isNotNull);
      expect(layout.titleRule!.left, 84);
      expect(layout.titleRule!.width, 64);
      expect(layout.titleRule!.height, 4);
      expect(layout.titleRule!.top, greaterThan(layout.titleRuns.last.top + layout.titleRuns.last.height));
      expect(layout.dishes, isNotNull);
      expect(layout.dishes!.text, '红烧牛肉面 · 凉拌黄瓜');
      expect(layout.dishes!.left, 84);
      expect(layout.dishes!.style.fontFamily, 'NotoSerifSC');
      expect(layout.quoteRuns, isNotEmpty);
      expect(layout.quoteRuns.first.text, '「汤头是清的。」');
      expect(layout.quoteRuns.first.left, 84);
      expect(layout.quoteRuns.first.style.fontFamily, 'LXGWWenKai');
      expect(layout.kicker, isNull);
      expect(layout.kickerRule, isNull);
      expect(layout.verticalCells, isEmpty);
      // 自上而下：日期 < 店名 < 红线 < 菜名 < 引文 < 页脚。
      expect(layout.date!.bounds.bottom, lessThanOrEqualTo(layout.titleRuns.first.top));
      expect(layout.titleRuns.last.bounds.bottom, lessThan(layout.titleRule!.top));
      expect(layout.titleRule!.bottom, lessThanOrEqualTo(layout.dishes!.top));
      expect(layout.dishes!.bounds.bottom, lessThanOrEqualTo(layout.quoteRuns.first.top));
      expect(layout.quoteRuns.last.bounds.bottom, lessThanOrEqualTo(layout.footer.top));
      expect(layout.seal, isNotNull);
      expect(layout.seal!.left, 878);
      expect(layout.seal!.top, 688);
      expect(layout.seal!.width, 118);
      expect(layout.seal!.height, 128);
      expect(layout.seal!.rotationDeg, 4);
      expect(layout.seal!.fillColor, XatieColors.stampRed);
      expect(layout.seal!.glyphs.map((g) => g.text).join(), '还馋');
      expectWithinCanvas(layout);
      expectNoOverlap(layout, 'A');
    });

    test('C 同席照：几何锚点与 A 的差异（更低主视觉、无红线、三行引文）', () {
      final layout = layoutOf(XatieVariant.tablePhoto, name: '老友火锅', verdict: XatieVerdict.onPoint);
      expect(layout.variant, XatieVariant.tablePhoto);
      expect(layout.heroRect, const Rect.fromLTWH(0, 0, 1080, 880));
      expect(layout.focusX, .50);
      expect(layout.focusY, .46);
      expect(layout.footer.top, 1346);
      expect(layout.footer.left, 84);
      expect(layout.footer.right, 996);
      expect(layout.contentLimit, 1338);
      expect(layout.contentBottom, lessThanOrEqualTo(1338 + 1e-6));
      expect(layout.date!.left, 84);
      expect(layout.date!.top, 920);
      expect(layout.titleRuns.first.top, closeTo(920 + 39.0 + 8, 1e-9));
      expect(layout.titleRuns.first.style.fontSize, lessThanOrEqualTo(92));
      expect(layout.titleRuns.first.style.fontSize, greaterThanOrEqualTo(60));
      expect(layout.titleRule, isNull);
      expect(layout.dishes, isNotNull);
      expect(layout.dishes!.left, 84);
      expect(layout.quoteRuns.first.text, '「汤头是清的。」');
      expect(layout.seal, isNotNull);
      expect(layout.seal!.left, 878);
      expect(layout.seal!.top, 806);
      expect(layout.seal!.fillColor, XatieColors.stampOlive);
      expect(layout.seal!.glyphs.map((g) => g.text).join(), '对味');
      expect(layout.verticalCells, isEmpty);
      expect(layout.titleRuns.last.bounds.bottom, lessThanOrEqualTo(layout.dishes!.top));
      expect(layout.dishes!.bounds.bottom, lessThanOrEqualTo(layout.quoteRuns.first.top));
      expect(layout.quoteRuns.last.bounds.bottom, lessThanOrEqualTo(layout.footer.top));
      expectWithinCanvas(layout);
      expectNoOverlap(layout, 'C');
    });

    test('B 没照片：竖排店名、小标题细线、左栏正文与无主视觉', () {
      final layout = layoutOf(XatieVariant.noPhoto, name: '深夜馄饨摊', verdict: XatieVerdict.satisfied);
      expect(layout.variant, XatieVariant.noPhoto);
      expect(layout.heroRect, isNull);
      expect(layout.focusX, .5);
      expect(layout.focusY, .5);
      expect(layout.titleRuns, isEmpty);
      expect(layout.titleRule, isNull);
      expect(layout.date!.left, 118);
      expect(layout.date!.top, 112);
      expect(layout.footer.top, 1288);
      expect(layout.footer.left, 118);
      expect(layout.footer.right, 962);
      expect(layout.contentLimit, 1110);
      expect(layout.contentBottom, lessThanOrEqualTo(1110 + 1e-6));
      final fit = xatieFitVertical('深夜馄饨摊');
      expect(fit.glyphs.length, 5);
      expect(layout.verticalCells.length, 5);
      for (var i = 0; i < layout.verticalCells.length; i++) {
        final cell = layout.verticalCells[i];
        expect(cell.glyph, fit.glyphs[i]);
        expect(cell.fontSize, fit.fontSize);
        expect(cell.step, closeTo(fit.step, 1e-9));
        expect(cell.column, 0);
        expect(cell.row, i);
        expect(cell.cellLeft, closeTo(968 - fit.step, 1e-9));
        expect(cell.top, closeTo(196 + i * fit.step, 1e-9));
        expect(cell.glyphLeft, closeTo(cell.cellLeft + (fit.step - cell.glyphWidth) / 2, 1e-9));
        expect(cell.bounds.left, greaterThanOrEqualTo(778 - _eps));
        expect(cell.bounds.right, lessThanOrEqualTo(968 + _eps));
        expect(cell.bounds.bottom, lessThanOrEqualTo(1220 + _eps));
      }
      expect(layout.kicker, isNotNull);
      expect(layout.kicker!.text, '那天记下的');
      expect(layout.kicker!.left, 118);
      expect(layout.kicker!.top, 300);
      expect(layout.kicker!.style.fontFamily, 'LXGWWenKai');
      expect(layout.kickerRule, isNotNull);
      expect(layout.kickerRule!.left, closeTo(118 + layout.kicker!.width + 20, 1e-9));
      expect(layout.kickerRule!.top, closeTo(320.5, 1e-9));
      expect(layout.kickerRule!.width, 90);
      expect(layout.kickerRule!.height, 1);
      expect(layout.dishes, isNotNull);
      expect(layout.dishes!.left, 118);
      expect(layout.dishes!.top, 376);
      expect(layout.dishes!.style.fontFamily, 'NotoSerifSC');
      expect(layout.quoteRuns, isNotEmpty);
      expect(layout.quoteRuns.first.text, '「汤头是清的。」');
      expect(layout.quoteRuns.first.left, 118);
      expect(layout.quoteRuns.first.top, greaterThan(layout.dishes!.bounds.bottom));
      expect(layout.quoteRuns.first.style.fontFamily, 'LXGWWenKai');
      for (final run in <XatieTextRun>[layout.kicker!, ...layout.quoteRuns]) {
        expect(run.left + run.width, lessThanOrEqualTo(118 + 640 + 1e-4));
      }
      expect(layout.seal, isNotNull);
      expect(layout.seal!.left, 118);
      expect(layout.seal!.top, 1134);
      expect(layout.seal!.glyphs.map((g) => g.text).join(), '解馋');
      expect(layout.verticalCells.first.bounds.overlaps(layout.seal!.bounds), isFalse);
      expect(layout.quoteRuns.last.bounds.bottom, lessThanOrEqualTo(layout.footer.top));
      expectWithinCanvas(layout);
      expectNoOverlap(layout, 'B');
    });

    test('四种馋度章：两字竖排 / 四字两行；缺失不盖印章', () {
      String sealText(XatieVerdict v) => layoutOf(XatieVariant.noPhoto, verdict: v).seal!.glyphs.map((g) => g.text).join('|');
      expect(sealText(XatieVerdict.stillCraving), '还|馋');
      expect(sealText(XatieVerdict.satisfied), '解|馋');
      expect(sealText(XatieVerdict.onPoint), '对|味');
      expect(sealText(XatieVerdict.notMatching), '没对|上口');
      for (final variant in XatieVariant.values) {
        final none = layoutOf(variant, verdict: null);
        expect(none.seal, isNull, reason: '$variant 无馋度不应盖印章');
        expect(none.textRuns.any((r) => r.role == XatieTextRole.date), isTrue);
      }
      final four = layoutOf(XatieVariant.noPhoto, verdict: XatieVerdict.notMatching).seal!;
      expect(four.glyphs.length, 2);
      expect(four.fillColor, XatieColors.stampMuted);
      for (final g in four.glyphs) {
        expect(g.left, greaterThanOrEqualTo(0));
        expect(g.left + g.width, lessThanOrEqualTo(118 + 1e-4));
        expect(g.top, greaterThanOrEqualTo(0));
        expect(g.top + g.height, lessThanOrEqualTo(128 + 1e-4));
      }
    });

    test('A/C 无日期、无菜名、无引文时仍不越界；A 红线保留在标题后', () {
      for (final variant in <XatieVariant>[XatieVariant.dishPhoto, XatieVariant.tablePhoto]) {
        final layout = layoutOf(variant, date: '', dishes: const <String>[], quote: '', name: '小馆');
        final isA = variant == XatieVariant.dishPhoto;
        expect(layout.date, isNull);
        expect(layout.titleRuns.first.top, closeTo(isA ? 816 : 920, 1e-9));
        expect(layout.dishes, isNull);
        expect(layout.quoteRuns, isEmpty);
        expect(layout.titleRule, isA ? isNotNull : isNull);
        expect(layout.footer.top, isA ? 1336 : 1346);
        expectWithinCanvas(layout);
        expectNoOverlap(layout, '$variant 极简');
      }
      final onlyDate = layoutOf(XatieVariant.dishPhoto, dishes: const <String>[], quote: '', name: '');
      expect(onlyDate.titleRuns, isEmpty);
      expect(onlyDate.dishes, isNull);
      expect(onlyDate.quoteRuns, isEmpty);
      expect(onlyDate.titleRule, isNotNull);
      expectWithinCanvas(onlyDate);
    });

    test('B 无日期、无菜名时引文从固定顶位起排；无菜名无引文也不越界', () {
      final noDishes = layoutOf(XatieVariant.noPhoto, date: '', dishes: const <String>[], quote: '只有一句话。', name: '小摊');
      expect(noDishes.date, isNull);
      expect(noDishes.kicker, isNull);
      expect(noDishes.kickerRule, isNull);
      expect(noDishes.dishes, isNull);
      expect(noDishes.quoteRuns.first.text, '「只有一句话。」');
      expect(noDishes.quoteRuns.first.top, 300);
      expect(noDishes.footer.top, 1288);
      expectWithinCanvas(noDishes);
      expectNoOverlap(noDishes, 'B 无菜名');

      final bare = layoutOf(XatieVariant.noPhoto, date: '', dishes: const <String>[], quote: '', name: '小摊', verdict: null);
      expect(bare.kicker, isNull);
      expect(bare.quoteRuns, isEmpty);
      expect(bare.verticalCells, isNotEmpty);
      expect(bare.seal, isNull);
      expect(bare.contentBottom, 300);
      expectWithinCanvas(bare);
      expectNoOverlap(bare, 'B 极简');
    });

    test('压力矩阵：长店名 / 多菜名 / 长笔记 × 三种版式 / 四种馋度，全部在界内且互不压字', () {
      final names = <String>[
        '',
        '面',
        '巷口面馆',
        '巷口面馆老味道手工牛肉面十年老店',
        _repeat('长', 40),
        _repeat('长', 120),
        _repeat('字', 30),
        _repeat('字', 31),
        'A',
        'W' * 30,
      ];
      final dishesSets = <List<String>>[
        const <String>[],
        const <String>['牛肉面'],
        const <String>['牛肉面', '凉拌黄瓜', '酸梅汤', '招牌小馄饨', '红烧狮子头', '清炒时蔬', '糖醋排骨', '桂花酒酿圆子', '葱油拌面', '生煎包'],
        List<String>.generate(36, (i) => '菜$i'),
      ];
      final quotes = <String>[
        '',
        '好。',
        '汤头是清的，牛肉炖得刚好，一口下去就想起小时候巷子口的味道。',
        _repeat('这是一段很长的笔记用来测试引文在卡片里收敛', 12),
        _repeat('字', 400),
      ];
      var layouts = 0;
      for (final variant in XatieVariant.values) {
        for (final name in names) {
          for (final dishes in dishesSets) {
            for (final quote in quotes) {
              for (final verdict in <XatieVerdict?>[...XatieVerdict.values, null]) {
                final layout = computeXatieLayout(_data(
                  variant,
                  name: name,
                  dishes: dishes,
                  quote: quote,
                  verdict: verdict,
                ));
                final label = '$variant n=${name.length} d=${dishes.length} q=${quote.length} v=$verdict';
                layouts++;
                expect(layout.variant, variant, reason: label);
                expect(layout.contentBottom, lessThanOrEqualTo(layout.contentLimit + 1e-4), reason: '$label 超出正文底线');
                expectWithinCanvas(layout);
                expectNoOverlap(layout, label);
                expect(layout.seal == null, verdict == null, reason: label);
                if (variant == XatieVariant.noPhoto) {
                  expect(layout.titleRuns, isEmpty, reason: label);
                  expect(layout.heroRect, isNull, reason: label);
                  expect(layout.verticalCells.length, lessThanOrEqualTo(30), reason: label);
                  expect(layout.quoteRuns.length, lessThanOrEqualTo(7), reason: label);
                  expect(layout.textRuns.where((r) => r.role == XatieTextRole.dishes).length, lessThanOrEqualTo(3), reason: label);
                } else {
                  final isA = variant == XatieVariant.dishPhoto;
                  expect(layout.verticalCells, isEmpty, reason: label);
                  expect(layout.quoteRuns.length, lessThanOrEqualTo(isA ? 4 : 3), reason: label);
                  if (layout.dishes != null) expect(layout.dishes!.width, lessThanOrEqualTo(912 + 1e-4), reason: label);
                  for (final run in layout.titleRuns) {
                    expect(run.width, lessThanOrEqualTo(912 + 1e-4), reason: label);
                  }
                  for (final run in layout.quoteRuns) {
                    expect(run.left + run.width, lessThanOrEqualTo(84 + 912 + 1e-4), reason: label);
                  }
                  expect(layout.titleRuns.length, lessThanOrEqualTo(2), reason: label);
                }
              }
            }
          }
        }
      }
      // 3 变体 × 10 店名 × 4 菜名集 × 5 引文 × 5 馋度。
      expect(layouts, 3 * 10 * 4 * 5 * 5);
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('文件名与失败文案', () {
    test('formatXatieFileName 补零且符合存图/分享显示名格式', () {
      final name = formatXatieFileName(DateTime(2026, 1, 2, 3, 4, 5));
      expect(name, '席帖-20260102-030405.png');
      expect(formatXatieFileName(DateTime(2027, 12, 31, 23, 59, 59)), '席帖-20271231-235959.png');
      final pattern = RegExp(r'^席帖-[0-9]{8}-[0-9]{6}\.png$');
      expect(pattern.hasMatch(name), isTrue);
      expect(pattern.hasMatch(formatXatieFileName(DateTime(2026, 12, 28, 13, 5, 9))), isTrue);
    });

    test('23 个失败码各有稳定中文文案，不夹原始异常/路径', () {
      const expected = <XatieFailureCode, String>{
        XatieFailureCode.photoInvalidPath: '这张照片读不出来了',
        XatieFailureCode.photoOutsidePhotos: '这张照片读不出来了',
        XatieFailureCode.photoMissing: '这张照片读不出来了',
        XatieFailureCode.photoEmpty: '这张照片读不出来了',
        XatieFailureCode.photoDecode: '这张照片读不出来了',
        XatieFailureCode.photoSource: '这张照片没读出来，请重试',
        XatieFailureCode.fontUnavailable: '字体没加载出来，请重试',
        XatieFailureCode.renderFailed: '这张席帖没画出来，请重试',
        XatieFailureCode.encodeFailed: '这张席帖没画出来，请重试',
        XatieFailureCode.invalidImage: '这张席帖出了点问题，请重试',
        XatieFailureCode.tempWriteFailed: '手机存储暂时写不进去，请再试一次',
        XatieFailureCode.saveBusy: '正在存上一张，稍等一下',
        XatieFailureCode.saveUnsupported: '当前安卓版本暂不支持直接存图',
        XatieFailureCode.saveBadArgs: '这张席帖出了点问题，请重试',
        XatieFailureCode.saveWriteFailed: '没能存进相册，请再试一次',
        XatieFailureCode.saveUnavailable: '没能存进相册，请再试一次',
        XatieFailureCode.saveFailed: '没能存进相册，请再试一次',
        XatieFailureCode.shareBusy: '正在分享上一张，稍等一下',
        XatieFailureCode.shareBadArgs: '这张席帖出了点问题，请重试',
        XatieFailureCode.shareUnavailable: '系统分享没能打开，请再试一次',
        XatieFailureCode.shareFailed: '系统分享没能打开，请再试一次',
        XatieFailureCode.platformUnavailable: '这个功能现在用不了，请再试一次',
        XatieFailureCode.unknownMethod: '这个功能现在用不了，请再试一次',
      };
      expect(XatieFailureCode.values.length, 23);
      for (final code in XatieFailureCode.values) {
        final message = XatieFailure(code).message;
        expect(message, expected[code], reason: '$code');
        expect(message.contains('/'), isFalse);
        expect(message.contains('Exception'), isFalse);
        expect(message.contains('平台'), isFalse);
      }
    });
  });
}
