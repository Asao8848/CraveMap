import 'package:flutter/services.dart';

import 'xatie_tokens.dart';

/// 随包 OFL 字体只加载一次；失败时清掉缓存，让用户点重试时还有机会加载。
abstract final class XatieFonts {
  static const String serifAsset = 'assets/fonts/NotoSerifSC-VF.ttf';
  static const String kaiAsset = 'assets/fonts/LXGWWenKai-Regular.ttf';

  static Future<void>? _loading;

  static Future<void> ensureLoaded() {
    final pending = _loading;
    if (pending != null) return pending;
    final future = _load();
    _loading = future;
    return future;
  }

  static Future<void> _load() async {
    try {
      final serif = FontLoader(XatieTokens.serifFamily)
        ..addFont(rootBundle.load(serifAsset));
      final kai = FontLoader(XatieTokens.kaiFamily)
        ..addFont(rootBundle.load(kaiAsset));
      await Future.wait<void>(<Future<void>>[serif.load(), kai.load()]);
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }
}
