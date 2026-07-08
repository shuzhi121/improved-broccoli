import 'dart:convert';

/// 字典词条的数据模型（对应 dictionary 表）
class WordModel {
  final String word;
  final String pos; // 词性：n. v. adj. adv. prep. 等
  final String phonetic; // 音标
  final String englishDef; // 英文释义
  final String chineseDef; // 中文释义
  final List<String> examples; // 例句列表

  const WordModel({
    required this.word,
    required this.pos,
    this.phonetic = '',
    required this.englishDef,
    this.chineseDef = '',
    this.examples = const [],
  });

  /// 从 SQLite 行数据构造
  factory WordModel.fromMap(Map<String, dynamic> map) {
    return WordModel(
      word: map['word'] as String,
      pos: map['pos'] as String,
      phonetic: (map['phonetic'] as String?) ?? '',
      englishDef: map['english_def'] as String,
      chineseDef: (map['chinese_def'] as String?) ?? '',
      examples: _parseExamples(map['examples'] as String?),
    );
  }

  /// 转换为 SQLite 行数据
  Map<String, dynamic> toMap() {
    return {
      'word': word,
      'pos': pos,
      'phonetic': phonetic,
      'english_def': englishDef,
      'chinese_def': chineseDef,
      'examples': _stringifyExamples(examples),
    };
  }

  /// 获取显示标签（如 "verb" 对应中文 "动词"）
  String get posLabel {
    const labels = {
      'n.': '名词',
      'v.': '动词',
      'adj.': '形容词',
      'adv.': '副词',
      'pron.': '代词',
      'prep.': '介词',
      'conj.': '连词',
      'interj.': '感叹词',
      'art.': '冠词',
      'num.': '数词',
    };
    return labels[pos] ?? pos;
  }

  @override
  String toString() =>
      '$word ($pos) : $englishDef | $chineseDef';

  // ---- 私有辅助方法 ----

  static List<String> _parseExamples(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => e.toString()).toList();
    } catch (_) {
      return [];
    }
  }

  static String _stringifyExamples(List<String> examples) {
    return jsonEncode(examples);
  }
}
