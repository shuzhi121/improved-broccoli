import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../database/tables.dart';

/// WordNet SQLite 词库导入器
/// 负责将标准 WordNet SQLite 格式的词库数据导入到应用词典表
///
/// 支持的源格式：
/// 源表结构需要包含以下字段（标准 WordNet SQLite 格式）：
///   - word: 单词
///   - pos: 词性（a, n, v, r 等 WordNet 缩写）
///   - definition: 英文定义
///   可选字段：
///   - phonetic: 音标
///   - chinese_definition: 中文释义
///   - examples: 例句
class DictionaryImporter {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  /// 从标准 WordNet SQLite 数据库导入词条
  /// [sourcePath] 源 SQLite 文件路径
  /// [tableName] 源表名，默认 'dictionary'
  /// [mapping] 字段映射：源表字段 -> 目标表字段
  /// 返回导入的词条数
  Future<int> importFromWordNet(String sourcePath, {
    String tableName = 'dictionary',
    Map<String, String> mapping = _defaultMapping,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw Exception('词库文件不存在: $sourcePath');
    }

    // 打开源数据库（只读）
    final sourceDb = await openDatabase(
      sourcePath,
      readOnly: true,
    );

    try {
      // 检查源表是否存在
      final tables = await sourceDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [tableName],
      );
      if (tables.isEmpty) {
        throw Exception('源数据库中未找到表: $tableName');
      }

      // 检查源表字段
      final columns = await _getColumns(sourceDb, tableName);
      for (final requiredField in ['word', 'definition']) {
        if (!columns.contains(mapping[requiredField] ?? requiredField)) {
          throw Exception('源表缺少必要字段: $requiredField');
        }
      }

      // 逐批读取并插入（避免内存溢出）
      final targetDb = await _dbHelper.database;
      const batchSize = 500;
      int offset = 0;
      int totalImported = 0;

      await targetDb.transaction((txn) async {
        while (true) {
          final rows = await sourceDb.query(
            tableName,
            limit: batchSize,
            offset: offset,
          );
          if (rows.isEmpty) break;

          for (final row in rows) {
            final targetRow = _mapRow(row, mapping, columns);
            if (targetRow['word'] == null ||
                (targetRow['word'] as String).trim().isEmpty) {
              continue;
            }
            targetRow['word'] =
                (targetRow['word'] as String).trim().toLowerCase();
            targetRow['pos'] = _normalizePos(
              targetRow['pos'] as String? ?? '',
            );

            try {
              await txn.insert(
                TableNames.dictionary,
                targetRow,
                conflictAlgorithm: ConflictAlgorithm.ignore,
              );
              totalImported++;
            } catch (_) {
              // 跳过冲突行
            }
          }
          offset += batchSize;
        }
      });

      return totalImported;
    } finally {
      await sourceDb.close();
    }
  }

  /// 从 Mdict / StarDict 导出的 JSON 格式导入
  /// [jsonFilePath] JSON 文件路径
  /// JSON 格式：[{"word": "...", "phonetic": "...", "definition": "...", ...}]
  /// 返回导入的词条数
  Future<int> importFromJson(String jsonFilePath) async {
    final file = File(jsonFilePath);
    if (!await file.exists()) {
      throw Exception('JSON 文件不存在: $jsonFilePath');
    }

    await file.readAsString();
    throw UnimplementedError(
      'JSON 导入需配合 dart:convert，将在后续步骤实现',
    );
  }

  /// 插入单条词条（供测试或手动添加使用）
  Future<int> insertEntry(Map<String, dynamic> entry) async {
    final db = await _dbHelper.database;
    final normalized = {
      'word': (entry['word'] as String).trim().toLowerCase(),
      'pos': _normalizePos(entry['pos'] as String? ?? ''),
      'phonetic': entry['phonetic'] as String? ?? '',
      'english_def': entry['english_def'] as String? ?? '',
      'chinese_def': entry['chinese_def'] as String? ?? '',
      'examples': entry['examples'] as String? ?? '[]',
    };

    return await db.insert(
      TableNames.dictionary,
      normalized,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// 批量插入词条（用于测试）
  Future<int> insertBatch(List<Map<String, dynamic>> entries) async {
    final db = await _dbHelper.database;
    int count = 0;

    await db.transaction((txn) async {
      for (final entry in entries) {
        final normalized = {
          'word': (entry['word'] as String).trim().toLowerCase(),
          'pos': _normalizePos(entry['pos'] as String? ?? ''),
          'phonetic': entry['phonetic'] as String? ?? '',
          'english_def': entry['english_def'] as String? ?? '',
          'chinese_def': entry['chinese_def'] as String? ?? '',
          'examples': entry['examples'] as String? ?? '[]',
        };
        try {
          await txn.insert(
            TableNames.dictionary,
            normalized,
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          count++;
        } catch (_) {}
      }
    });

    return count;
  }

  // ---- 私有辅助方法 ----

  static const Map<String, String> _defaultMapping = {
    'word': 'word',
    'pos': 'pos',
    'phonetic': 'phonetic',
    'definition': 'definition',
    'chinese_definition': 'chinese_definition',
    'examples': 'examples',
  };

  /// 获取表的列名
  Future<List<String>> _getColumns(Database db, String tableName) async {
    final result = await db.rawQuery('PRAGMA table_info($tableName)');
    return result.map((r) => r['name'] as String).toList();
  }

  /// 映射字段名
  Map<String, dynamic> _mapRow(
    Map<String, dynamic> row,
    Map<String, String> mapping,
    List<String> sourceColumns,
  ) {
    final result = <String, dynamic>{};
    for (final entry in mapping.entries) {
      final targetKey = entry.key;
      final sourceKey = entry.value;
      if (sourceColumns.contains(sourceKey)) {
        result[targetKey] = row[sourceKey];
      }
    }
    return result;
  }

  /// 标准化词性缩写
  /// WordNet 使用单字母（a, n, v, r），转为标准形式（adj., n., v., adv.）
  String _normalizePos(String pos) {
    switch (pos.trim().toLowerCase()) {
      case 'n':
      case 'n.':
        return 'n.';
      case 'v':
      case 'v.':
        return 'v.';
      case 'a':
      case 'a.':
      case 'adj':
      case 'adj.':
        return 'adj.';
      case 'r':
      case 'r.':
      case 'adv':
      case 'adv.':
        return 'adv.';
      case 'prep':
      case 'prep.':
        return 'prep.';
      case 'pron':
      case 'pron.':
        return 'pron.';
      case 'conj':
      case 'conj.':
        return 'conj.';
      case 'interj':
      case 'interj.':
        return 'interj.';
      case 'art':
      case 'art.':
        return 'art.';
      case 'num':
      case 'num.':
        return 'num.';
      default:
        return pos;
    }
  }
}
