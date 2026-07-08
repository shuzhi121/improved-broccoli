import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// ECDICT 全量词库查询服务
/// 查询已复制到手机私有目录的离线词库
class EcdictService {
  static const String _localDbName = 'ecdict_offline.db';

  /// 测试用：可覆盖词库路径
  static String? testDbPath;

  EcdictService._internal();
  static final EcdictService instance = EcdictService._internal();

  Database? _db;

  /// 获取本地词库路径
  Future<String> get _dbPath async {
    if (testDbPath != null) return testDbPath!;
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, _localDbName);
  }

  /// 打开词库连接（只读）
  Future<Database> get database async {
    if (_db != null) return _db!;

    final path = await _dbPath;
    if (!File(path).existsSync()) {
      throw Exception('词库文件不存在，请先运行 DictionarySeeder');
    }

    _db = await openDatabase(path, readOnly: true);
    return _db!;
  }

  /// 精确查词（忽略大小写）
  /// 返回 [{word, phonetic, definition, translation, pos}]
  Future<List<Map<String, dynamic>>> lookupWord(String word) async {
    final db = await database;
    final normalized = word.trim().toLowerCase();

    final rows = await db.query(
      'dictionary',
      columns: ['word', 'phonetic', 'definition', 'translation', 'pos'],
      where: 'word = ?',
      whereArgs: [normalized],
    );

    return rows;
  }

  /// 模糊搜索（前缀匹配）
  Future<List<Map<String, dynamic>>> fuzzySearch(
    String query, {
    int limit = 10,
  }) async {
    final db = await database;
    final normalized = query.trim().toLowerCase();

    return await db.query(
      'dictionary',
      columns: ['word', 'phonetic', 'definition', 'translation', 'pos'],
      where: 'word LIKE ?',
      whereArgs: ['$normalized%'],
      limit: limit,
    );
  }

  /// 获取词库统计信息
  Future<Map<String, dynamic>> getStats() async {
    final db = await database;
    final count = await db.rawQuery('SELECT COUNT(*) as cnt FROM dictionary');
    final size = File(await _dbPath).lengthSync();
    return {
      'count': Sqflite.firstIntValue(count) ?? 0,
      'sizeBytes': size,
      'sizeMb': (size / 1024 / 1024).toStringAsFixed(1),
    };
  }

  /// 关闭连接
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  // ==================== 静态工具方法 ====================

  /// 将 ECDICT 行的字段映射为通用格式
  /// pos 格式： n:100 / v:36/n:64 / a / p → n. / v. / adj. / pron.
  static Map<String, dynamic> normalizeRow(Map<String, dynamic> row) {
    final rawPos = (row['pos'] as String?) ?? '';
    final pos = _normalizePos(rawPos);

    String englishDef = (row['definition'] as String?) ?? '';
    String chineseDef = (row['translation'] as String?) ?? '';

    // 清理英文释义中的词性前缀（如 "n. an expression of greeting" → "an expression of greeting"）
    englishDef = englishDef.replaceFirst(RegExp(r'^[a-z]+\.\s*'), '').trim();
    // 清理中文释义中的词性前缀
    chineseDef = chineseDef.replaceFirst(RegExp(r'^[a-z]+\.\s*'), '').trim();

    // 如果一个释义为空，用另一个填充（确保用户看到内容）
    if (englishDef.isEmpty && chineseDef.isNotEmpty) {
      englishDef = chineseDef;
    } else if (chineseDef.isEmpty && englishDef.isNotEmpty) {
      chineseDef = englishDef;
    }

    return {
      'word': row['word'],
      'pos': pos,
      'phonetic': (row['phonetic'] as String?) ?? '',
      'english_def': englishDef,
      'chinese_def': chineseDef,
    };
  }

  /// 清洗 ECDICT 词性格式为可读形式
  /// 输入: "n:100" / "v:36/n:64" / "a" / "p:100"
  /// 输出: "n." / "v." / "adj." / "pron."
  static String _normalizePos(String pos) {
    if (pos.isEmpty) return '';

    // ECDICT 词性用冒号分隔，如 "n:100" 或 "v:36/n:64"
    // 取冒号前的小写字母部分
    final primary = pos.split(RegExp(r'[/:]')).first.trim().toLowerCase();

    const map = {
      'n': 'n.', 'v': 'v.', 'a': 'adj.', 'ad': 'adv.',
      'prep': 'prep.', 'pron': 'pron.', 'conj': 'conj.',
      'interj': 'interj.', 'art': 'art.', 'num': 'num.',
      'aux': 'aux.', 'modal': 'v.',
      'u': '',        // unknown → 不显示
      'p': 'pron.',   // pronoun (ECDICT 缩写)
      'c': 'conj.',   // conjunction
      'i': 'prep.',   // preposition (ECDICT 缩写)
      't': '',        // to-marker → 不显示
      'r': 'adv.',    // adverb (ECDICT 缩写 "r" for "adverb")
      'vi': 'v.', 'vt': 'v.',
    };

    return map[primary] ?? (primary.isNotEmpty ? '$primary.' : '');
  }
}
