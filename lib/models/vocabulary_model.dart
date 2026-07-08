/// 生词本条目数据模型（对应 vocabulary 表）
class VocabularyModel {
  final int? id;
  final String word;
  final String phonetic;
  final String definition; // 释义快照
  final String contextSentence; // 上下文句子
  final String source; // 来源：'reader' | 'clipboard' | 'manual'
  final String group; // 分组：'默认' | '阅读中' | '考试' | 自定义
  final int createdAt; // 添加时间戳（毫秒）

  const VocabularyModel({
    this.id,
    required this.word,
    this.phonetic = '',
    this.definition = '',
    this.contextSentence = '',
    this.source = 'manual',
    this.group = '默认',
    required this.createdAt,
  });

  factory VocabularyModel.fromMap(Map<String, dynamic> map) {
    return VocabularyModel(
      id: map['id'] as int?,
      word: map['word'] as String,
      phonetic: (map['phonetic'] as String?) ?? '',
      definition: (map['definition'] as String?) ?? '',
      contextSentence: (map['context_sentence'] as String?) ?? '',
      source: (map['source'] as String?) ?? 'manual',
      group: (map['group'] as String?) ?? '默认',
      createdAt: map['created_at'] as int,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'word': word,
      'phonetic': phonetic,
      'definition': definition,
      'context_sentence': contextSentence,
      'source': source,
      'group': group,
      'created_at': createdAt,
    };
  }

  String get sourceLabel {
    switch (source) {
      case 'reader': return '阅读';
      case 'clipboard': return '剪贴板';
      case 'manual': return '手动添加';
      default: return source;
    }
  }

  String get formattedDate {
    final dt = DateTime.fromMillisecondsSinceEpoch(createdAt);
    return '${dt.year}-${_pad(dt.month)}-${_pad(dt.day)} '
        '${_pad(dt.hour)}:${_pad(dt.minute)}';
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  @override
  String toString() => 'Vocabulary($word, $group, $source, $createdAt)';
}
