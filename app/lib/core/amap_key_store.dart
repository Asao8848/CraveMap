import 'package:shared_preferences/shared_preferences.dart';

/// 把用户自己的高德 Android Key 留在本机，供每次启动时读取。
abstract interface class AmapKeyStore {
  Future<String?> readKey();
  Future<void> saveKey(String key);
}

/// 去掉从剪贴板带进来的首尾空白，Key 本身原样保存。
String normalizeAmapKey(String raw) => raw.trim();

/// 只检查形状：32 位十六进制字符。是否真能用，要等高德 SDK 联网才见分晓。
bool looksLikeAmapAndroidKey(String raw) =>
    RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(normalizeAmapKey(raw));

class SharedPreferencesAmapKeyStore implements AmapKeyStore {
  static const _key = 'amap_android_key_v1';

  @override
  Future<String?> readKey() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_key);
  }

  @override
  Future<void> saveKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(_key, normalizeAmapKey(key));
    if (!saved) throw StateError('amap key was not saved');
  }
}

/// 测试用，不落盘。
class MemoryAmapKeyStore implements AmapKeyStore {
  MemoryAmapKeyStore([this.value]);

  String? value;

  @override
  Future<String?> readKey() async => value;

  @override
  Future<void> saveKey(String key) async => value = normalizeAmapKey(key);
}
