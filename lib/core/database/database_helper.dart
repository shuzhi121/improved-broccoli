import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'tables.dart';

/// 数据库管理器（单例）
/// 负责 SQLite 的打开、建表、迁移和关闭
class DatabaseHelper {
  // ---- 单例模式 ----
  DatabaseHelper._internal();
  static final DatabaseHelper instance = DatabaseHelper._internal();

  static const int _dbVersion = 3;
  static const String _dbName = 'english_translator.db';

  Database? _database;

  /// 测试用：可覆盖数据库路径（默认 null 表示使用 path_provider）
  static String? testDbPath;

  /// 获取数据库实例（懒加载）
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  /// 初始化数据库
  Future<Database> _initDatabase() async {
    final dbPath = testDbPath ?? await _defaultDbPath();

    return await openDatabase(
      dbPath,
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: _onConfigure,
    );
  }

  /// 默认数据库路径（使用 path_provider）
  Future<String> _defaultDbPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, _dbName);
  }

  /// 配置连接参数
  Future<void> _onConfigure(Database db) async {
    // 开启外键约束
    await db.execute('PRAGMA foreign_keys = ON');
  }

  /// 首次创建数据库时执行
  Future<void> _onCreate(Database db, int version) async {
    await db.execute(TableSQL.createDictionary);
    await db.execute(TableSQL.createCacheEntries);
    await db.execute(TableSQL.createVocabulary);
    await db.execute(TableSQL.createReviewSchedule);
    await db.execute(TableSQL.createChatSessions);
    await db.execute(TableSQL.createChatMessages);

    // 创建索引
    await db.execute(TableSQL.createIndexVocabularyWord);
    await db.execute(TableSQL.createIndexReviewDate);
    await db.execute(TableSQL.createIndexCacheTime);
    await db.execute(TableSQL.createIndexChatSessionTime);
    await db.execute(TableSQL.createIndexChatMessageSession);
  }

  /// 数据库版本升级
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // v1 → v2: vocabulary 表增加 group 列
      try {
        await db.execute('ALTER TABLE vocabulary ADD COLUMN "group" TEXT DEFAULT \'默认\'');
      } catch (_) {}
    }
    if (oldVersion < 3) {
      // v2 → v3: 新增 chat_sessions 和 chat_messages 表
      await db.execute(TableSQL.createChatSessions);
      await db.execute(TableSQL.createChatMessages);
      await db.execute(TableSQL.createIndexChatSessionTime);
      await db.execute(TableSQL.createIndexChatMessageSession);
    }
  }

  // ---- 词库导入工具 ----

  /// 从 assets 复制词库 SQLite 文件到应用私有目录
  /// [assetPath] assets 中词库文件的路径
  /// 返回目标文件路径，如果词库已存在则直接返回路径
  Future<String> importDictionaryFromAssets(String assetPath) async {
    final dir = await getApplicationDocumentsDirectory();
    final fileName = p.basename(assetPath);
    final destPath = p.join(dir.path, fileName);

    final destFile = File(destPath);
    if (await destFile.exists()) {
      return destPath; // 已导入，跳过
    }

    // 从 assets 读取并写入
    final byteData = await rootBundle.load(assetPath);
    await destFile.writeAsBytes(
      byteData.buffer.asUint8List(),
    );

    return destPath;
  }

  /// 检查字典是否已包含数据
  Future<bool> hasDictionaryData() async {
    final db = await database;
    final result =
        await db.rawQuery('SELECT COUNT(*) as cnt FROM ${TableNames.dictionary}');
    final count = Sqflite.firstIntValue(result) ?? 0;
    return count > 0;
  }

  /// 关闭数据库
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
