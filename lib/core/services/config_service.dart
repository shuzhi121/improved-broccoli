import 'package:shared_preferences/shared_preferences.dart';

/// 应用配置服务
/// 持久化存储 API Key 等用户设置
class ConfigService {
  static const String _apiKeyKey = 'deepseek_api_key';

  ConfigService._internal();
  static final ConfigService instance = ConfigService._internal();

  SharedPreferences? _prefs;

  Future<SharedPreferences> get _sharedPrefs async {
    _prefs ??= await SharedPreferences.getInstance();
    return _prefs!;
  }

  /// 保存 DeepSeek API Key
  Future<void> setApiKey(String key) async {
    final prefs = await _sharedPrefs;
    await prefs.setString(_apiKeyKey, key);
  }

  /// 读取 DeepSeek API Key
  Future<String?> getApiKey() async {
    final prefs = await _sharedPrefs;
    return prefs.getString(_apiKeyKey);
  }

  /// 清除 API Key
  Future<void> clearApiKey() async {
    final prefs = await _sharedPrefs;
    await prefs.remove(_apiKeyKey);
  }

  /// 检查是否已配置有效 Key
  Future<bool> hasValidApiKey() async {
    final key = await getApiKey();
    return key != null && key.isNotEmpty && key != 'your_api_key_here';
  }
}
