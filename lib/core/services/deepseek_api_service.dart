import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

import 'config_service.dart';

/// API 提供商配置
class ApiProvider {
  final String id;
  final String name;
  final String baseUrl;
  final String modelName;

  const ApiProvider({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.modelName,
  });
}

/// DeepSeek API 通信服务
/// 职责：
/// 1. 单词查词（防幻觉 System Prompt）
/// 2. 中英互译（纯译文输出）
/// 3. 3 秒超时机制
class DeepSeekApiService {
  /// 内置提供商列表
  static const List<ApiProvider> providers = [
    ApiProvider(
      id: 'deepseek',
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1/chat/completions',
      modelName: 'deepseek-chat',
    ),
    ApiProvider(
      id: 'openai',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1/chat/completions',
      modelName: 'gpt-4o-mini',
    ),
    ApiProvider(
      id: 'qwen',
      name: '通义千问',
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions',
      modelName: 'qwen-turbo',
    ),
    ApiProvider(
      id: 'glm',
      name: '智谱清言',
      baseUrl: 'https://open.bigmodel.cn/api/paas/v4/chat/completions',
      modelName: 'glm-4-flash',
    ),
  ];

  /// 默认使用 DeepSeek
  String _baseUrl = providers[0].baseUrl;
  String _modelName = providers[0].modelName;

  /// 切换 API 提供商
  void setProvider(String providerId) {
    for (final p in providers) {
      if (p.id == providerId) {
        _baseUrl = p.baseUrl;
        _modelName = p.modelName;
        return;
      }
    }
  }

  /// 获取当前提供商信息
  String get currentProviderId {
    for (final p in providers) {
      if (p.baseUrl == _baseUrl) return p.id;
    }
    return 'deepseek';
  }

  String get currentProviderName {
    for (final p in providers) {
      if (p.baseUrl == _baseUrl) return p.name;
    }
    return 'DeepSeek';
  }

  /// 查词 API 的超时时间（毫秒）
  static const int lookupTimeoutMs = 3000;

  /// 翻译 API 的超时时间（毫秒）
  static const int translateTimeoutMs = 5000;

  /// 单例模式
  DeepSeekApiService._internal();
  static final DeepSeekApiService instance = DeepSeekApiService._internal();

  /// 缓存运行时 API Key
  String? _cachedApiKey;

  /// 获取 API Key（优先级：运行时缓存 > SharedPreferences > 环境变量）
  Future<String?> getApiKey() async {
    // 1. 运行时缓存
    if (_cachedApiKey != null) return _cachedApiKey;

    // 2. SharedPreferences（App 设置页面输入）
    try {
      final configKey = await ConfigService.instance.getApiKey();
      if (configKey != null && configKey.isNotEmpty && configKey != 'your_api_key_here') {
        _cachedApiKey = configKey;
        return _cachedApiKey;
      }
    } catch (_) {}

    // 3. 环境变量（.env 文件）
    try {
      final envKey = dotenv.env['DEEPSEEK_API_KEY'];
      if (envKey != null && envKey.isNotEmpty && envKey != 'your_api_key_here') {
        _cachedApiKey = envKey;
        return _cachedApiKey;
      }
    } catch (_) {}

    return null;
  }

  /// 设置运行时 API Key（从设置页面调用）
  Future<void> setApiKey(String key) async {
    _cachedApiKey = key;
    await ConfigService.instance.setApiKey(key);
  }

  /// 清除 API Key
  Future<void> clearApiKey() async {
    _cachedApiKey = null;
    await ConfigService.instance.clearApiKey();
  }

  Future<bool> get isApiKeySet async {
    final key = await getApiKey();
    return key != null && key.isNotEmpty;
  }

  // ==================== 核心调用方法 ====================

  /// 检查设备是否联网
  Future<bool> get isOnline async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true; // 无法检测时默认在线
    }
  }

  /// 通用 chat completion 调用（含指数退避重试）
  /// [systemPrompt] 系统提示词
  /// [userMessage] 用户输入
  /// [timeoutMs] 超时毫秒数，默认 5000
  /// [maxRetries] 最大重试次数
  /// 返回 API 返回的文本内容，或在超时/失败时返回 null
  Future<String?> _callDeepSeek({
    required String systemPrompt,
    required String userMessage,
    int timeoutMs = 5000,
    int maxRetries = 2,
  }) async {
    final apiKey = await getApiKey();
    if (apiKey == null) return null;

    // 先检查网络
    if (!await isOnline) return null;

    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        final response = await http
            .post(
              Uri.parse(_baseUrl),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $apiKey',
              },
              body: jsonEncode({
                'model': _modelName,
                'messages': [
                  {'role': 'system', 'content': systemPrompt},
                  {'role': 'user', 'content': userMessage},
                ],
                'temperature': 0.1,
                'max_tokens': 500,
                'stream': false,
              }),
            )
            .timeout(Duration(milliseconds: timeoutMs));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final choices = body['choices'] as List<dynamic>?;
          if (choices == null || choices.isEmpty) return null;

          final message = choices.first['message'] as Map<String, dynamic>?;
          if (message == null) return null;

          return (message['content'] as String?)?.trim();
        }

        // 429 或 5xx 可重试，4xx 不重试
        if (response.statusCode >= 400 && response.statusCode < 500 &&
            response.statusCode != 429) {
          return null;
        }
      } catch (_) {
        // 超时或网络错误，继续重试
      }

      if (attempt < maxRetries) {
        // 指数退避：1s, 2s
        await Future.delayed(Duration(seconds: 1 << attempt));
      }
    }

    return null;
  }

  // ==================== 通用联网聊天 ====================

  /// 闲聊/Chat 模式（用于 AI 助手）
  /// [messages] 对话历史
  /// [timeoutMs] 超时毫秒数，默认 30 秒
  /// 返回 AI 回复，失败返回 null
  Future<String?> chat(List<Map<String, String>> messages, {int timeoutMs = 30000}) async {
    final apiKey = await getApiKey();
    if (apiKey == null) return null;

    try {
      final response = await http
          .post(
            Uri.parse(_baseUrl),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'model': 'deepseek-chat',
              'messages': messages,
              'temperature': 0.7,
              'max_tokens': 2000,
              'stream': false,
            }),
          )
          .timeout(Duration(milliseconds: timeoutMs));

      if (response.statusCode != 200) return null;

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = body['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) return null;

      final message = choices.first['message'] as Map<String, dynamic>?;
      if (message == null) return null;

      return (message['content'] as String?)?.trim();
    } catch (e) {
      return null;
    }
  }

  // ==================== 流式输出（打字机效果） ====================

  /// 流式聊天（SSE 流式响应，打字机效果）
  /// [messages] 对话历史
  /// [onChunk] 每收到一个文本块时的回调
  /// [timeoutMs] 超时毫秒数，默认 60 秒
  /// 返回 true=成功, false=失败
  Future<bool> chatStream(
    List<Map<String, String>> messages, {
    required void Function(String chunk) onChunk,
    int timeoutMs = 60000,
  }) async {
    final apiKey = await getApiKey();
    if (apiKey == null) return false;

    try {
      final request = http.Request('POST', Uri.parse(_baseUrl));
      request.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      });
      request.body = jsonEncode({
        'model': 'deepseek-chat',
        'messages': messages,
        'temperature': 0.7,
        'max_tokens': 2000,
        'stream': true, // 启用流式
      });

      final response = await request
          .send()
          .timeout(Duration(milliseconds: timeoutMs));

      if (response.statusCode != 200) return false;

      // 解析 SSE 流
      await for (final chunk in response.stream.transform(utf8.decoder)) {
        // SSE 格式: "data: {...}\n\n"
        for (final line in chunk.split('\n')) {
          if (!line.startsWith('data: ')) continue;

          final data = line.substring(6).trim();
          if (data == '[DONE]') break;

          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final choices = json['choices'] as List<dynamic>?;
            if (choices == null || choices.isEmpty) continue;

            final delta = choices.first['delta'] as Map<String, dynamic>?;
            if (delta == null) continue;

            final content = delta['content'] as String?;
            if (content != null && content.isNotEmpty) {
              onChunk(content);
            }
          } catch (_) {
            // 跳过解析失败的 chunk
          }
        }
      }

      return true;
    } catch (e) {
      return false;
    }
  }

  // ==================== 查词功能 ====================

  /// 防幻觉的 System Prompt（严格格式）
  static const String _lookupSystemPrompt = '''
你是一个字典查询工具。不要添加任何寒暄、建议或情感词汇。只输出结构化的定义。如果该单词查不到，必须只回复"未找到"。格式必须为：[词性]：[英文释义] | [中文释义]。
示例 输入: hello
输出: [interj.]: Used as a greeting. | [你好；喂]
  [n.]: An utterance of "hello". | [问候语]
  ''';

  /// 查词（带 3 秒超时）
  /// [word] 要查询的单词
  /// 返回格式化字符串，或在超时/失败时返回 null
  Future<String?> lookupWord(String word) async {
    final normalized = word.trim().toLowerCase();
    return _callDeepSeek(
      systemPrompt: _lookupSystemPrompt,
      userMessage: normalized,
      timeoutMs: lookupTimeoutMs,
    );
  }

  // ==================== 翻译功能 ====================

  /// 翻译 System Prompt（只输出译文）
  static const String _translateSystemPrompt = '''
你是一个翻译工具。只翻译为{target_language}，不要任何多余的解释，只输出翻译结果。
不要添加寒暄、建议或额外说明。
如果输入为空，只回复"无法翻译"。
  ''';

  /// 翻译文本
  /// [text] 待翻译文本
  /// [targetLanguage] 目标语言，默认 '中文'
  /// 返回翻译后的文本，或在超时/失败时返回 null
  Future<String?> translate(String text, {String targetLanguage = '中文'}) async {
    if (text.trim().isEmpty) return '无法翻译';

    final systemPrompt = _translateSystemPrompt.replaceAll(
      '{target_language}',
      targetLanguage,
    );

    return _callDeepSeek(
      systemPrompt: systemPrompt,
      userMessage: text.trim(),
      timeoutMs: translateTimeoutMs,
    );
  }

  /// 中译英快捷方法
  Future<String?> translateToEnglish(String text) async {
    return translate(text, targetLanguage: 'English');
  }

  /// 英译中快捷方法
  Future<String?> translateToChinese(String text) async {
    return translate(text, targetLanguage: '中文');
  }
}
