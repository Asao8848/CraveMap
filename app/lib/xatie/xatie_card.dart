import 'package:flutter/widgets.dart';

import '../data/models.dart';
import 'xatie_tokens.dart';

/// 三种版式：C 同席照、A 菜品照、B 没照片。
enum XatieVariant { tablePhoto, dishPhoto, noPhoto }

/// 店级馋度到印章的固定映射；未知值/空值返回 null，不猜不补。
enum XatieVerdict {
  stillCraving('还馋', XatieColors.stampRed, false),
  satisfied('解馋', XatieColors.stampRed, false),
  onPoint('对味', XatieColors.stampOlive, false),
  notMatching('没对上口', XatieColors.stampMuted, true);

  const XatieVerdict(this.label, this.color, this.isFourGlyph);

  final String label;
  final Color color;
  final bool isFourGlyph;

  static XatieVerdict? fromShop(int? motivation) {
    switch (motivation) {
      case 3:
        return XatieVerdict.stillCraving;
      case 2:
        return XatieVerdict.onPoint;
      case 1:
        return XatieVerdict.satisfied;
      case 0:
        return XatieVerdict.notMatching;
      default:
        return null;
    }
  }
}

/// 卡片内容白名单：只有变体、已格式化日期、店名、菜名、店级馋度、首句引文、选中照片引用。
/// 不携带整条记录，也不携带同席人、地址、坐标、分类、id、菜品笔记/馋度。
@immutable
class XatieCardData {
  XatieCardData({
    required this.variant,
    required this.dateText,
    required this.shopName,
    required List<String> dishNames,
    required this.verdict,
    required this.quote,
    required this.photoPath,
  }) : dishNames = List<String>.unmodifiable(
          dishNames.map((name) => name.trim()).where((name) => name.isNotEmpty),
        );

  factory XatieCardData.fromShop(
    Shop shop, {
    required XatieVariant variant,
    String? photoPath,
    Duration? utcOffset,
  }) {
    final dishes = <String>[];
    for (final dish in shop.dishes) {
      final name = dish.name.trim();
      if (name.isNotEmpty) dishes.add(name);
    }
    final selectedPhoto = variant == XatieVariant.noPhoto
        ? null
        : (photoPath ?? (variant == XatieVariant.tablePhoto ? shop.tablePhotoPath : null));
    return XatieCardData(
      variant: variant,
      dateText: formatXatieDate(shop.createdAt, utcOffset: utcOffset),
      shopName: shop.name.trim(),
      dishNames: dishes,
      verdict: XatieVerdict.fromShop(shop.verdict),
      quote: firstXatieSentence(shop.note),
      photoPath: selectedPhoto,
    );
  }

  final XatieVariant variant;
  final String dateText;
  final String shopName;
  final List<String> dishNames;
  final XatieVerdict? verdict;
  final String quote;
  final String? photoPath;

  String get dishesLine => dishNames.join(' · ');

  /// 供自检/审阅输出字段名；值里可能含用户内容，不用于日志。
  Map<String, Object?> toInspectableMap() => <String, Object?>{
    'variant': variant.name,
    'dateText': dateText,
    'shopName': shopName,
    'dishNames': dishNames,
    'verdict': verdict?.name,
    'quote': quote,
    'photoPath': photoPath,
  };
}

/// 把 `shops.created_at`（UTC 毫秒）按本地时区印成 `YYYY.MM.DD`；缺失返回空串。
/// 传入 [utcOffset] 时按该固定偏移计算，便于确定性核对。
String formatXatieDate(int? millisecondsSinceEpoch, {Duration? utcOffset}) {
  if (millisecondsSinceEpoch == null) return '';
  final DateTime moment;
  if (utcOffset != null) {
    moment = DateTime.fromMillisecondsSinceEpoch(
      millisecondsSinceEpoch,
      isUtc: true,
    ).add(utcOffset);
  } else {
    moment = DateTime.fromMillisecondsSinceEpoch(millisecondsSinceEpoch);
  }
  final year = moment.year.toString().padLeft(4, '0');
  final month = moment.month.toString().padLeft(2, '0');
  final day = moment.day.toString().padLeft(2, '0');
  return '$year.$month.$day';
}

const String _sentenceTerminators = '。！？；!?;';
const String _closingFollowers = '”’」』）】》〉〕〗〙〛］｝';
const String _punctuationOnly = '。！？；!?;，,、：:…—–···～~「」『』“”‘’"\'（）()《》〈〉【】[]{}｛｝〔〕〖〗〘〙〚〛﹏＿_\\/-.';

/// 取店级笔记的第一句：按 `。！？；!?;` 与换行切，连续终止标点归前句，跳过纯空白/纯标点。
String firstXatieSentence(String? note) {
  if (note == null || note.isEmpty) return '';
  final buffer = StringBuffer();
  var cursor = 0;
  while (cursor < note.length) {
    final unit = note[cursor];
    if (unit == '\r' || unit == '\n') {
      final candidate = buffer.toString().trim();
      if (_hasSubstance(candidate)) return candidate;
      buffer.clear();
      if (unit == '\r' && cursor + 1 < note.length && note[cursor + 1] == '\n') {
        cursor++;
      }
      cursor++;
      continue;
    }
    if (_sentenceTerminators.contains(unit)) {
      buffer.write(unit);
      while (cursor + 1 < note.length &&
          (_sentenceTerminators.contains(note[cursor + 1]) ||
              _closingFollowers.contains(note[cursor + 1]))) {
        cursor++;
        buffer.write(note[cursor]);
      }
      final candidate = buffer.toString().trim();
      if (_hasSubstance(candidate)) return candidate;
      buffer.clear();
      cursor++;
      continue;
    }
    buffer.write(unit);
    cursor++;
  }
  final tail = buffer.toString().trim();
  return _hasSubstance(tail) ? tail : '';
}

bool _hasSubstance(String fragment) {
  for (final rune in fragment.runes) {
    final single = String.fromCharCode(rune);
    if (single.trim().isEmpty) continue;
    if (_punctuationOnly.contains(single)) continue;
    return true;
  }
  return false;
}
