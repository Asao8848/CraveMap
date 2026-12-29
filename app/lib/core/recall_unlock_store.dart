import 'package:shared_preferences/shared_preferences.dart';

/// 「回味」是否已经解锁。只记一个本机布尔，不进数据库，也不进备份。
abstract interface class RecallUnlockStore {
  Future<bool> readUnlocked();

  /// 返回是否真的落盘成功；调用方只有拿到 true 才把内存状态当成已解锁。
  Future<bool> writeUnlocked(bool value);
}

class SharedPreferencesRecallUnlockStore implements RecallUnlockStore {
  static const String key = 'recall_unlocked_v1';

  @override
  Future<bool> readUnlocked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(key) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> writeUnlocked(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setBool(key, value);
    } catch (_) {
      return false;
    }
  }
}

/// 测试用，不落盘。
class MemoryRecallUnlockStore implements RecallUnlockStore {
  MemoryRecallUnlockStore({this.unlocked = false});

  bool unlocked;

  @override
  Future<bool> readUnlocked() async => unlocked;

  @override
  Future<bool> writeUnlocked(bool value) async {
    unlocked = value;
    return true;
  }
}
