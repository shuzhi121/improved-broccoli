import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../database/tables.dart';
import '../../models/word_model.dart';

/// 本地词库查询服务
/// 封装对 dictionary 表和 cache_entries 表的访问
class DictionaryService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  // ---- 本地词库查询 ----

  /// 在本地词库中精确查找一个单词
  /// 返回该单词的所有词性定义列表（如 n. / v. 等）
  Future<List<WordModel>> lookupWord(String word) async {
    final db = await _dbHelper.database;
    final normalized = word.trim().toLowerCase();

    final rows = await db.query(
      TableNames.dictionary,
      where: 'word = ?',
      whereArgs: [normalized],
      orderBy: 'pos ASC',
    );

    return rows.map((row) => WordModel.fromMap(row)).toList();
  }

  /// 模糊搜索（用于拼写建议或自动补全）
  /// [query] 搜索前缀
  /// [limit] 最大返回条数，默认 10
  Future<List<WordModel>> fuzzySearch(String query, {int limit = 10}) async {
    final db = await _dbHelper.database;
    final normalized = query.trim().toLowerCase();

    final rows = await db.query(
      TableNames.dictionary,
      where: 'word LIKE ?',
      whereArgs: ['$normalized%'],
      orderBy: 'word ASC',
      limit: limit,
    );

    return rows.map((row) => WordModel.fromMap(row)).toList();
  }

  // ---- 缓存管理 ----

  /// 缓存 API 返回结果
  Future<void> cacheApiResult(String word, String rawResponse) async {
    final db = await _dbHelper.database;
    final normalized = word.trim().toLowerCase();

    await db.insert(
      TableNames.cacheEntries,
      {
        'word': normalized,
        'raw_response': rawResponse,
        'source': 'api',
        'created_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 读取 API 缓存
  Future<String?> getCachedApiResult(String word) async {
    final db = await _dbHelper.database;
    final normalized = word.trim().toLowerCase();

    // 清除超过 24 小时的旧缓存
    final cutoff =
        DateTime.now().subtract(const Duration(hours: 24)).millisecondsSinceEpoch;
    await db.delete(
      TableNames.cacheEntries,
      where: 'word = ? AND created_at < ?',
      whereArgs: [normalized, cutoff],
    );

    final rows = await db.query(
      TableNames.cacheEntries,
      where: 'word = ?',
      whereArgs: [normalized],
    );

    if (rows.isEmpty) return null;
    return rows.first['raw_response'] as String?;
  }

  /// 获取词典数据条目总数
  Future<int> getDictionaryEntryCount() async {
    final db = await _dbHelper.database;
    final result = await db
        .rawQuery('SELECT COUNT(*) as cnt FROM ${TableNames.dictionary}');
    return Sqflite.firstIntValue(result) ?? 0;
  }
}
