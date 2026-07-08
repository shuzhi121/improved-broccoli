import '../../models/word_model.dart';
import 'deepseek_api_service.dart';
import 'dictionary_service.dart';
import 'ecdict_service.dart';

/// 查词结果
class LookupResult {
  final String word;
  final String source; // 'local' | 'api' | 'not_found' | 'timeout' | 'no_key'
  final List<WordModel>? localDefinitions;
  final String? apiRawResponse;

  const LookupResult({
    required this.word,
    required this.source,
    this.localDefinitions,
    this.apiRawResponse,
  });

  bool get isFound =>
      source == 'local' || source == 'api';
  bool get isFromLocal => source == 'local';
  bool get isFromApi => source == 'api';
  bool get isNotFound => source == 'not_found';

  /// 获取显示的释义文本
  String get displayText {
    if (source == 'local' && localDefinitions != null) {
      return localDefinitions!
          .map((w) => '${w.posLabel} — ${w.englishDef}\n'
              '      ${w.chineseDef}')
          .join('\n');
    }
    if (source == 'api' && apiRawResponse != null) {
      return apiRawResponse!;
    }
    switch (source) {
      case 'timeout':
        return '网络超时';
      case 'no_key':
        return '未配置 API Key';
      default:
        return '未收录';
    }
  }
}

/// 三层查词引擎
/// 策略：ECDICT 全量词库 → API 缓存 → DeepSeek API（3秒超时）→ 未收录
class LookupEngine {
  final DictionaryService _dictionaryService = DictionaryService();
  final DeepSeekApiService _apiService = DeepSeekApiService.instance;
  final EcdictService _ecdictService = EcdictService.instance;

  /// 完整查词流程
  /// [word] 待查单词
  /// [forceApi] 强制使用 API（跳过本地）
  Future<LookupResult> lookup(String word, {bool forceApi = false}) async {
    final normalized = word.trim().toLowerCase();
    if (normalized.isEmpty) {
      return LookupResult(word: word, source: 'not_found');
    }

    // ---- 第 1 层：本地 ECDICT 全量词库 ----
    if (!forceApi) {
      try {
        final rows = await _ecdictService.lookupWord(normalized);
        if (rows.isNotEmpty) {
          final definitions = rows.map((row) {
            final normalized = EcdictService.normalizeRow(row);
            return WordModel(
              word: normalized['word'] as String,
              pos: normalized['pos'] as String,
              phonetic: normalized['phonetic'] as String,
              englishDef: normalized['english_def'] as String,
              chineseDef: normalized['chinese_def'] as String,
            );
          }).toList();

          return LookupResult(
            word: word,
            source: 'local',
            localDefinitions: definitions,
          );
        }
      } catch (_) {
        // ECDICT 词库未就绪，静默降级
      }
    }

    // ---- 第 2 层：API 缓存（来自之前 API 查询的结果） ----
    if (!forceApi) {
      final cached = await _dictionaryService.getCachedApiResult(normalized);
      if (cached != null) {
        return LookupResult(
          word: word,
          source: 'api',
          apiRawResponse: cached,
        );
      }
    }

    // ---- 第 3 层：DeepSeek API（3 秒超时） ----
    if (!await _apiService.isApiKeySet) {
      return LookupResult(
        word: word,
        source: 'no_key',
      );
    }

    final apiResult = await _apiService.lookupWord(normalized);

    if (apiResult != null) {
      if (apiResult == '未找到') {
        return LookupResult(word: word, source: 'not_found');
      }

      // API 成功 → 存入缓存
      await _dictionaryService.cacheApiResult(normalized, apiResult);
      return LookupResult(
        word: word,
        source: 'api',
        apiRawResponse: apiResult,
      );
    }

    // ---- 超时或异常 ----
    return LookupResult(
      word: word,
      source: 'timeout',
    );
  }

  /// 批量查词（用于段落预览）
  Future<Map<String, LookupResult>> lookupAll(List<String> words) async {
    final results = <String, LookupResult>{};
    for (final word in words) {
      if (!results.containsKey(word.toLowerCase())) {
        results[word.toLowerCase()] = await lookup(word);
      }
    }
    return results;
  }

  // ---- 句子翻译 ----

  /// 整段翻译（英译中）
  Future<String?> translateParagraph(String text) async {
    if (!await _apiService.isApiKeySet) return null;
    return _apiService.translateToChinese(text);
  }

  /// 整段翻译（中译英）
  Future<String?> translateToEnglish(String text) async {
    if (!await _apiService.isApiKeySet) return null;
    return _apiService.translateToEnglish(text);
  }
}
