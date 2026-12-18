import 'package:shared_preferences/shared_preferences.dart';

/// 高德 SDK 首次初始化前的隐私同意记录：null 未表态、true 同意、false 不同意。
abstract interface class MapConsentStore {
  Future<bool?> readMapConsent();
  Future<void> writeMapConsent(bool agreed);
}

class SharedPreferencesMapConsentStore implements MapConsentStore {
  static const _key = 'amap_privacy_consent_v1';

  @override
  Future<bool?> readMapConsent() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key);
  }

  @override
  Future<void> writeMapConsent(bool agreed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, agreed);
  }
}

/// 测试或没有地图时用，不碰磁盘。
class MemoryMapConsentStore implements MapConsentStore {
  MemoryMapConsentStore([this.value]);

  bool? value;

  @override
  Future<bool?> readMapConsent() async => value;

  @override
  Future<void> writeMapConsent(bool agreed) async => value = agreed;
}
