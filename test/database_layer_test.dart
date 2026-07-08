import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../lib/core/database/database_helper.dart';
import '../lib/core/database/tables.dart';
import '../lib/core/services/dictionary_service.dart';
import '../lib/core/services/vocabulary_service.dart';
import '../lib/core/services/dictionary_importer.dart';
import '../lib/models/word_model.dart';
import '../lib/models/vocabulary_model.dart';
import '../lib/models/review_model.dart';

/// 数据库层集成测试
/// 测试目标：
/// 1. 数据库初始化与建表
/// 2. 词库数据插入与查询
/// 3. 词库导入器（批量插入）
/// 4. 生词本 CRUD
/// 5. SM-2 复习算法
/// 6. API 缓存管理
void main() {
  // 初始化 sqflite_ffi（桌面/CI 环境无需 Android 原生）
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late DatabaseHelper dbHelper;
  late DictionaryService dictionaryService;
  late VocabularyService vocabularyService;
  late DictionaryImporter dictionaryImporter;
  late String testDbPath;

  setUp(() async {
    // 在系统临时目录创建测试数据库文件
    testDbPath = '${Directory.systemTemp.path}/english_translator_test_${DateTime.now().millisecondsSinceEpoch}.db';

    // 设置测试数据库路径（避免使用 path_provider 的平台通道）
    DatabaseHelper.testDbPath = testDbPath;

    dbHelper = DatabaseHelper.instance;
    dictionaryService = DictionaryService();
    vocabularyService = VocabularyService();
    dictionaryImporter = DictionaryImporter();

    // 初始化数据库（建表）
    await dbHelper.database;
  });

  tearDown(() async {
    await dbHelper.close();
    DatabaseHelper.testDbPath = null;
    // 清理测试数据库文件
    final file = File(testDbPath);
    if (await file.exists()) {
      await file.delete();
    }
  });

  // ==================== 测试组 1：数据库初始化 ====================

  group('数据库初始化', () {
    test('创建数据库后所有表应存在', () async {
      final db = await dbHelper.database;
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name",
      );
      final tableNames = tables.map((r) => r['name'] as String).toList();

      expect(tableNames, contains(TableNames.dictionary));
      expect(tableNames, contains(TableNames.cacheEntries));
      expect(tableNames, contains(TableNames.vocabulary));
      expect(tableNames, contains(TableNames.reviewSchedule));
    });

    test('数据库应包含必要索引', () async {
      final db = await dbHelper.database;
      final indexes = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='index'",
      );
      final indexNames = indexes.map((r) => r['name'] as String).toList();

      expect(indexNames, contains('idx_vocabulary_word'));
      expect(indexNames, contains('idx_review_next_date'));
      expect(indexNames, contains('idx_cache_created'));
    });

    test('初始化后各表应为空', () async {
      final db = await dbHelper.database;
      expect(
        Sqflite.firstIntValue(
              await db.rawQuery('SELECT COUNT(*) FROM ${TableNames.dictionary}'),
            ) ??
            0,
        equals(0),
      );
      expect(
        Sqflite.firstIntValue(
              await db.rawQuery('SELECT COUNT(*) FROM ${TableNames.vocabulary}'),
            ) ??
            0,
        equals(0),
      );
    });

    test('hasDictionaryData 应返回 false', () async {
      expect(await dbHelper.hasDictionaryData(), isFalse);
    });

    test('getDictionaryEntryCount 应返回 0', () async {
      expect(await dictionaryService.getDictionaryEntryCount(), equals(0));
    });
  });

  // ==================== 测试组 2：词库查询 ====================

  group('词库查询', () {
    setUp(() async {
      // 插入测试词条
      final db = await dbHelper.database;
      await db.insert(TableNames.dictionary, {
        'word': 'hello',
        'pos': 'interj.',
        'phonetic': '/həˈloʊ/',
        'english_def': 'Used as a greeting.',
        'chinese_def': '你好；喂',
        'examples': '["Hello, how are you?"]',
      });
      await db.insert(TableNames.dictionary, {
        'word': 'hello',
        'pos': 'n.',
        'phonetic': '/həˈloʊ/',
        'english_def': 'An utterance of "hello".',
        'chinese_def': '问候语',
        'examples': '[]',
      });
      await db.insert(TableNames.dictionary, {
        'word': 'world',
        'pos': 'n.',
        'phonetic': '/wɜːrld/',
        'english_def': 'The earth, with all its people.',
        'chinese_def': '世界；地球',
        'examples': '["The whole world is watching."]',
      });
    });

    test('精确查询应返回所有词性', () async {
      final results = await dictionaryService.lookupWord('hello');
      expect(results.length, equals(2));
      expect(results[0].word, equals('hello'));
      expect(results[0].pos, isNotEmpty);
    });

    test('精确查询忽略大小写', () async {
      final results = await dictionaryService.lookupWord('HELLO');
      expect(results.length, equals(2));
    });

    test('查询不存在的词应返回空列表', () async {
      final results = await dictionaryService.lookupWord('xyzabc');
      expect(results, isEmpty);
    });

    test('模糊搜索可按前缀匹配', () async {
      final results = await dictionaryService.fuzzySearch('hel');
      expect(results.length, equals(2)); // hello 有两个词性
      expect(results.every((w) => w.word.startsWith('hel')), isTrue);
    });

    test('模糊搜索支持 limit 参数', () async {
      final results = await dictionaryService.fuzzySearch('h', limit: 1);
      expect(results.length, equals(1));
    });

    test('WordModel 应正确解析例句', () async {
      final results = await dictionaryService.lookupWord('hello');
      final first = results.firstWhere((w) => w.pos == 'interj.');
      expect(first.examples, isNotEmpty);
      expect(first.examples.first, contains('Hello'));
    });

    test('WordModel posLabel 应返回中文', () async {
      final results = await dictionaryService.lookupWord('hello');
      final noun = results.firstWhere((w) => w.pos == 'n.');
      expect(noun.posLabel, equals('名词'));
    });
  });

  // ==================== 测试组 3：词库导入器 ====================

  group('词库导入器', () {
    test('insertEntry 应插入单条记录', () async {
      final id = await dictionaryImporter.insertEntry({
        'word': 'test',
        'pos': 'v.',
        'phonetic': '/test/',
        'english_def': 'To examine or evaluate.',
        'chinese_def': '测试',
      });
      expect(id, greaterThanOrEqualTo(1));
      expect(await dictionaryService.getDictionaryEntryCount(), equals(1));
    });

    test('insertBatch 应批量插入并去重', () async {
      final entries = [
        {
          'word': 'apple',
          'pos': 'n.',
          'phonetic': '/ˈæp.əl/',
          'english_def': 'A round fruit.',
          'chinese_def': '苹果',
        },
        {
          'word': 'banana',
          'pos': 'n.',
          'phonetic': '/bəˈnæn.ə/',
          'english_def': 'A long curved fruit.',
          'chinese_def': '香蕉',
        },
        {
          'word': 'apple', // 重复词（相同 word + pos），忽略
          'pos': 'n.',
          'english_def': 'Duplicate.',
          'chinese_def': '重复',
        },
      ];
      final count = await dictionaryImporter.insertBatch(entries);
      expect(count, greaterThanOrEqualTo(2));

      final totalEntries = await dictionaryService.getDictionaryEntryCount();
      expect(totalEntries, equals(2));
    });

    test('无法导入不存在的文件时应抛出异常', () async {
      expect(
        () => dictionaryImporter.importFromWordNet('/fake/path.db'),
        throwsException,
      );
    });
  });

  // ==================== 测试组 4：生词本 CRUD ====================

  group('生词本', () {
    test('添加生词应成功并返回 id', () async {
      final id = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'example',
          phonetic: '/ɪɡˈzæm.pəl/',
          definition: '{"english": "a thing serving as a model", "chinese": "例子"}',
          contextSentence: 'This is an example.',
          source: 'reader',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      expect(id, greaterThanOrEqualTo(1));
    });

    test('重复添加同一生词应返回相同 id', () async {
      final id1 = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'unique',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      final id2 = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'unique',
          contextSentence: 'duplicate',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      expect(id2, equals(id1));
    });

    test('添加生词后应自动创建复习计划', () async {
      await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'review-test',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      final db = await dbHelper.database;
      final reviews = await db.query(TableNames.reviewSchedule);
      expect(reviews.length, equals(1));
      expect(reviews.first['easiness_factor'], equals(2.5));
    });

    test('获取所有生词应按时间倒序', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'first', createdAt: now - 10000),
      );
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'second', createdAt: now),
      );

      final all = await vocabularyService.getAllVocabulary();
      expect(all.length, equals(2));
      expect(all[0].word, equals('second')); // 最新的排在前面
    });

    test('搜索生词应按前缀匹配', () async {
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'fast', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'faster', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'slowly', createdAt: DateTime.now().millisecondsSinceEpoch),
      );

      final results = await vocabularyService.searchVocabulary('fast');
      expect(results.length, equals(2));
      expect(results.map((v) => v.word), containsAll(['fast', 'faster']));
    });

    test('删除生词应同时删除复习计划', () async {
      final id = await vocabularyService.addVocabulary(
        VocabularyModel(word: 'delete-me', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      await vocabularyService.deleteVocabulary(id);

      final all = await vocabularyService.getAllVocabulary();
      expect(all, isEmpty);

      final db = await dbHelper.database;
      final reviews = await db.query(TableNames.reviewSchedule);
      expect(reviews, isEmpty);
    });

    test('getVocabularyCount 应返回正确数量', () async {
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'a', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'b', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      expect(await vocabularyService.getVocabularyCount(), equals(2));
    });
  });

  // ==================== 测试组 5：SM-2 复习算法 ====================

  group('SM-2 复习算法', () {
    late int wordId;

    setUp(() async {
      wordId = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'sm2-test',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    });

    test('首次回答 "good" 后间隔应为 1 天', () async {
      final result = await vocabularyService.applyReview(
        wordId,
        ReviewGrade.good,
      );
      expect(result.intervalDays, equals(1));
      expect(result.repetitions, equals(1));
    });

    test('第二次回答 "good" 后间隔应为 6 天', () async {
      await vocabularyService.applyReview(wordId, ReviewGrade.good);
      final result = await vocabularyService.applyReview(wordId, ReviewGrade.good);
      expect(result.intervalDays, equals(6));
      expect(result.repetitions, equals(2));
    });

    test('第三次回答后间隔应乘以 EF', () async {
      for (int i = 0; i < 2; i++) {
        await vocabularyService.applyReview(wordId, ReviewGrade.good);
      }
      final result = await vocabularyService.applyReview(wordId, ReviewGrade.good);
      expect(result.intervalDays, equals(13)); // round(6 * 2.22), 每次 good 稍微降低 EF
      expect(result.repetitions, equals(3));
    });

    test('回答 "forget" 应重置间隔为 1 天', () async {
      for (int i = 0; i < 2; i++) {
        await vocabularyService.applyReview(wordId, ReviewGrade.good);
      }
      final result = await vocabularyService.applyReview(wordId, ReviewGrade.forget);
      expect(result.intervalDays, equals(1));
      expect(result.repetitions, equals(0));
    });

    test('EF 值应在 [1.3, 3.0] 范围内', () async {
      double minEF = 3.0, maxEF = 1.3;

      for (int i = 0; i < 10; i++) {
        final result = await vocabularyService.applyReview(
          wordId,
          i % 2 == 0 ? ReviewGrade.easy : ReviewGrade.good,
        );
        minEF = min(minEF, result.easinessFactor);
        maxEF = max(maxEF, result.easinessFactor);
      }
      expect(minEF, greaterThanOrEqualTo(1.3));
      expect(maxEF, lessThanOrEqualTo(3.0));
    });

    test('多次 "easy" 回答后 EF 应高于 "good" 后的值', () async {
      for (int i = 0; i < 3; i++) {
        await vocabularyService.applyReview(wordId, ReviewGrade.good);
      }
      final efAfterGood =
          (await vocabularyService.applyReview(wordId, ReviewGrade.good)).easinessFactor;

      // 重置：新词从头开始
      await vocabularyService.deleteVocabulary(wordId);
      wordId = await vocabularyService.addVocabulary(
        VocabularyModel(word: 'sm2-easy-test', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      for (int i = 0; i < 3; i++) {
        await vocabularyService.applyReview(wordId, ReviewGrade.easy);
      }
      final efAfterEasy =
          (await vocabularyService.applyReview(wordId, ReviewGrade.easy)).easinessFactor;

      expect(efAfterEasy, greaterThan(efAfterGood));
    });

    test('getReviewStats 应返回正确的统计数据', () async {
      final stats = await vocabularyService.getReviewStats();
      expect(stats['vocabulary'], equals(1));
      expect(stats['total_scheduled'], equals(1));
      expect(stats['due'], greaterThanOrEqualTo(0));
    });
  });

  // ==================== 测试组 6：缓存管理 ====================

  group('API 缓存', () {
    test('缓存结果后应能读取', () async {
      await dictionaryService.cacheApiResult('flutter', '{"def": "a framework"}');
      final cached = await dictionaryService.getCachedApiResult('flutter');
      expect(cached, isNotNull);
      expect(cached, contains('framework'));
    });

    test('未缓存的词应返回 null', () async {
      final cached = await dictionaryService.getCachedApiResult('nonexistent');
      expect(cached, isNull);
    });

    test('缓存查询忽略大小写', () async {
      await dictionaryService.cacheApiResult('Test', '{"def": "test data"}');
      final cached = await dictionaryService.getCachedApiResult('test');
      expect(cached, isNotNull);
    });
  });
}
