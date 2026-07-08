import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';
import '../database/tables.dart';
import '../../models/vocabulary_model.dart';
import '../../models/review_model.dart';

/// 评分等级（SM-2 算法）
/// forget: 忘记（0 分）
/// hard:   模糊（1 分）
/// good:   记得（3 分）
/// easy:   轻松（5 分）
enum ReviewGrade {
  forget,
  hard,
  good,
  easy,
}

/// 生词本管理服务
/// 负责生词本的 CRUD 操作和 SM-2 复习调度
class VocabularyService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  // ==================== 生词本 CRUD ====================

  /// 添加生词（自动关联 SM-2 复习计划）
  /// 如果单词已存在，返回已有的 id
  Future<int> addVocabulary(VocabularyModel model) async {
    final db = await _dbHelper.database;
    final id = await db.insert(
      TableNames.vocabulary,
      model.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    // 如果是新插入的（id != 0），创建对应复习计划
    if (id != 0) {
      await db.insert(
        TableNames.reviewSchedule,
        ReviewModel(
          wordId: id,
          nextReviewDate: DateTime.now().millisecondsSinceEpoch,
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }

    // 如果冲突（单词已存在），查找已有 id
    if (id == 0) {
      final existing = await db.query(
        TableNames.vocabulary,
        columns: ['id'],
        where: 'word = ?',
        whereArgs: [model.word],
      );
      if (existing.isNotEmpty) {
        return existing.first['id'] as int;
      }
    }

    return id;
  }

  /// 获取所有生词列表（按添加时间倒序）
  Future<List<VocabularyModel>> getAllVocabulary({int? limit, int? offset}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.vocabulary,
      orderBy: 'created_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map((r) => VocabularyModel.fromMap(r)).toList();
  }

  /// 获取指定分组的生词列表
  Future<List<VocabularyModel>> getVocabularyByGroup(String group, {int? limit, int? offset}) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.vocabulary,
      where: '"group" = ?',
      whereArgs: [group],
      orderBy: 'created_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map((r) => VocabularyModel.fromMap(r)).toList();
  }

  /// 搜索生词（可限定分组）
  Future<List<VocabularyModel>> searchVocabulary(String query, {String? group}) async {
    final db = await _dbHelper.database;
    final normalized = query.trim().toLowerCase();
    final rows = await db.query(
      TableNames.vocabulary,
      where: group != null
          ? 'word LIKE ? AND "group" = ?'
          : 'word LIKE ?',
      whereArgs: group != null
          ? ['$normalized%', group]
          : ['$normalized%'],
      orderBy: 'created_at DESC',
    );
    return rows.map((r) => VocabularyModel.fromMap(r)).toList();
  }

  /// 获取所有分组及其词数
  Future<List<GroupCount>> getAllGroups() async {
    final db = await _dbHelper.database;
    final rows = await db.rawQuery('''
      SELECT "group", COUNT(*) as cnt FROM vocabulary
      GROUP BY "group" ORDER BY cnt DESC
    ''');
    return rows.map((r) => GroupCount(
      r['group'] as String? ?? '默认',
      (r['cnt'] as int?) ?? 0,
    )).toList();
  }

  /// 移动单词到其他分组
  Future<void> moveToGroup(int wordId, String newGroup) async {
    final db = await _dbHelper.database;
    await db.update(
      TableNames.vocabulary,
      {'group': newGroup},
      where: 'id = ?',
      whereArgs: [wordId],
    );
  }

  /// 获取各分组的词数
  Future<int> getVocabularyCountByGroup(String group) async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as cnt FROM vocabulary WHERE "group" = ?', [group]);
    return Sqflite.firstIntValue(result) ?? 0;
  }


  /// 获取单个生词详情
  Future<VocabularyModel?> getVocabularyById(int id) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.vocabulary,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return VocabularyModel.fromMap(rows.first);
  }

  /// 删除生词（同时级联删除复习计划）
  Future<int> deleteVocabulary(int id) async {
    final db = await _dbHelper.database;
    // 外键 ON DELETE CASCADE，但 SQLite 默认需要手动开启 PRAGMA foreign_keys
    await db.delete(
      TableNames.reviewSchedule,
      where: 'word_id = ?',
      whereArgs: [id],
    );
    return await db.delete(
      TableNames.vocabulary,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 获取生词总数
  Future<int> getVocabularyCount() async {
    final db = await _dbHelper.database;
    final result = await db
        .rawQuery('SELECT COUNT(*) as cnt FROM ${TableNames.vocabulary}');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // ==================== SM-2 复习算法 ====================

  /// SM-2 复习结果
  /// 返回更新后的复习计划
  Future<ReviewModel> applyReview(int wordId, ReviewGrade grade) async {
    final db = await _dbHelper.database;

    // 读取当前复习计划
    final rows = await db.query(
      TableNames.reviewSchedule,
      where: 'word_id = ?',
      whereArgs: [wordId],
    );

    if (rows.isEmpty) {
      // 无复习计划则创建新的
      final now = DateTime.now().millisecondsSinceEpoch;
      final review = ReviewModel(
        wordId: wordId,
        easinessFactor: 2.5,
        intervalDays: 0,
        repetitions: 0,
        nextReviewDate: now,
        lastReviewDate: now,
      );
      await db.insert(
        TableNames.reviewSchedule,
        review.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return _applySM2(review, grade);
    }

    final current = ReviewModel.fromMap(rows.first);
    final updated = _applySM2(current, grade);

    // 写入更新
    await db.update(
      TableNames.reviewSchedule,
      updated.toMap(),
      where: 'word_id = ?',
      whereArgs: [wordId],
    );

    return updated;
  }

  /// 核心 SM-2 算法实现
  ReviewModel _applySM2(ReviewModel current, ReviewGrade grade) {
    final quality = _gradeToQuality(grade);
    final now = DateTime.now().millisecondsSinceEpoch;

    double newEF = current.easinessFactor;
    int newInterval;
    int newRepetitions;

    if (quality < 3) {
      // 回答质量低于 3（忘记或模糊）：重置间隔
      newRepetitions = 0;
      newInterval = 1;
    } else {
      // 回答质量 >= 3：正常递增
      newRepetitions = current.repetitions + 1;
      if (newRepetitions == 1) {
        newInterval = 1;
      } else if (newRepetitions == 2) {
        newInterval = 6;
      } else {
        newInterval = (current.intervalDays * newEF).round();
      }
    }

    // 更新轻松因子（EF）
    newEF += 0.1 - (5 - quality) * (0.08 + (5 - quality) * 0.02);
    newEF = newEF.clamp(1.3, 3.0); // EF 范围 [1.3, 3.0]

    // 计算下次复习日期
    final nextDate = DateTime.now()
        .add(Duration(days: newInterval));
    final nextReviewMs = nextDate.millisecondsSinceEpoch;

    return ReviewModel(
      wordId: current.wordId,
      easinessFactor: newEF,
      intervalDays: newInterval,
      repetitions: newRepetitions,
      nextReviewDate: nextReviewMs,
      lastReviewDate: now,
    );
  }

  /// 将评分等级转为 SM-2 质量分数（0-5）
  int _gradeToQuality(ReviewGrade grade) {
    switch (grade) {
      case ReviewGrade.forget:
        return 0;
      case ReviewGrade.hard:
        return 1;
      case ReviewGrade.good:
        return 3;
      case ReviewGrade.easy:
        return 5;
    }
  }

  /// 获取今日待复习的单词列表
  Future<List<Map<String, dynamic>>> getTodayReviews() async {
    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    final rows = await db.rawQuery('''
      SELECT v.*, r.easiness_factor, r.interval_days,
             r.repetitions, r.next_review_date, r.last_review_date
      FROM ${TableNames.vocabulary} v
      INNER JOIN ${TableNames.reviewSchedule} r ON v.id = r.word_id
      WHERE r.next_review_date <= ?
      ORDER BY r.next_review_date ASC
    ''', [now]);

    return rows;
  }

  /// 统计复习概况
  Future<Map<String, int>> getReviewStats() async {
    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    final dueCount = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM ${TableNames.reviewSchedule} WHERE next_review_date <= ?',
      [now],
    ));

    final totalCount = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM ${TableNames.reviewSchedule}',
    ));

    final vocabCount = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM ${TableNames.vocabulary}',
    ));

    final matureCount = Sqflite.firstIntValue(await db.rawQuery(
      'SELECT COUNT(*) FROM ${TableNames.reviewSchedule} WHERE interval_days >= 21',
    ));

    return {
      'due': dueCount ?? 0,
      'total_scheduled': totalCount ?? 0,
      'vocabulary': vocabCount ?? 0,
      'mature': matureCount ?? 0,
    };
  }
}

/// 分组词数统计辅助类
class GroupCount {
  final String group;
  final int count;
  const GroupCount(this.group, this.count);
}
