import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../lib/core/database/database_helper.dart';
import '../lib/core/database/tables.dart';
import '../lib/core/services/dictionary_service.dart';
import '../lib/core/services/ecdict_service.dart';
import '../lib/core/services/vocabulary_service.dart';
import '../lib/core/services/lookup_engine.dart';
import '../lib/models/vocabulary_model.dart';

/// 全链路集成测试
/// 模拟完整用户流程：查词 → 添加生词本 → 复习
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late DatabaseHelper dbHelper;
  late DictionaryService dictionaryService;
  late VocabularyService vocabularyService;
  late LookupEngine lookupEngine;
  late String testDbPath;
  late String ecdictTestDbPath;

  setUp(() async {
    // 加载 .env（可能不存在，如在 CI 环境中）
    try { await dotenv.load(fileName: '.env'); } catch (_) {}

    testDbPath =
        '${Directory.systemTemp.path}/integration_test_${DateTime.now().millisecondsSinceEpoch}.db';
    DatabaseHelper.testDbPath = testDbPath;

    dbHelper = DatabaseHelper.instance;
    dictionaryService = DictionaryService();
    vocabularyService = VocabularyService();
    lookupEngine = LookupEngine();

    await dbHelper.database;

    // 创建 ECDICT 测试词库（供 LookupEngine 查词）
    ecdictTestDbPath =
        '${Directory.systemTemp.path}/integ_ecd_${DateTime.now().millisecondsSinceEpoch}.db';
    final ecdictDb = await openDatabase(ecdictTestDbPath);
    await ecdictDb.execute('''
      CREATE TABLE dictionary (
        word TEXT PRIMARY KEY, phonetic TEXT DEFAULT '',
        definition TEXT DEFAULT '', translation TEXT DEFAULT '', pos TEXT DEFAULT ''
      )
    ''');
    await ecdictDb.insert('dictionary', {
      'word': 'perseverance',
      'pos': 'n.',
      'phonetic': '/ˌpɜːrsəˈvɪrəns/',
      'definition': 'Persistence in doing something despite difficulty.',
      'translation': '毅力；坚持不懈',
    });
    await ecdictDb.insert('dictionary', {
      'word': 'ephemeral',
      'pos': 'adj.',
      'phonetic': '/ɪˈfemərəl/',
      'definition': 'Lasting for a very short time.',
      'translation': '短暂的；转瞬即逝的',
    });
    await ecdictDb.close();

    EcdictService.testDbPath = ecdictTestDbPath;
  });

  tearDown(() async {
    await dbHelper.close();
    DatabaseHelper.testDbPath = null;
    EcdictService.testDbPath = null;
    await EcdictService.instance.close();
    final file = File(testDbPath);
    if (await file.exists()) await file.delete();
    if (ecdictTestDbPath.isNotEmpty) {
      final ef = File(ecdictTestDbPath);
      if (await ef.exists()) await ef.delete();
    }
  });

  // ==================== 场景 1：完整查词 → 生词本 → 复习链路 ====================

  group('场景1: 完整用户链路', () {
    test('流程: 本地查词 → 加入生词本 → 查询生词本', () async {
      // 1. 查词（本地命中）
      final lookupResult = await lookupEngine.lookup('perseverance');
      expect(lookupResult.isFound, isTrue);
      expect(lookupResult.isFromLocal, isTrue);
      expect(lookupResult.localDefinitions!.first.englishDef,
          contains('Persistence'));

      // 2. 加入生词本
      final definition = lookupResult.localDefinitions!
          .map((w) => '[${w.pos}] ${w.englishDef} | ${w.chineseDef}')
          .join('\n');
      final id = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'perseverance',
          phonetic: '/ˌpɜːrsəˈvɪrəns/',
          definition: definition,
          contextSentence: 'Success requires perseverance.',
          source: 'reader',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      expect(id, greaterThanOrEqualTo(1));

      // 3. 验证生词本包含该词
      final allVocab = await vocabularyService.getAllVocabulary();
      expect(allVocab.any((v) => v.word == 'perseverance'), isTrue);

      // 4. 自动创建了复习计划
      final stats = await vocabularyService.getReviewStats();
      expect(stats['vocabulary'], greaterThanOrEqualTo(1));
      expect(stats['total_scheduled'], greaterThanOrEqualTo(1));
    });

    test('流程: 本地查词 → 多次复习（SM-2 间隔递增）', () async {
      // 1. 查两个词
      await lookupEngine.lookup('perseverance');
      await lookupEngine.lookup('ephemeral');

      // 2. 都加入生词本
      final id1 = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'perseverance',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      final id2 = await vocabularyService.addVocabulary(
        VocabularyModel(
          word: 'ephemeral',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      // 3. 模拟复习：perseverance 回答 3 次 good
      for (int i = 0; i < 3; i++) {
        await vocabularyService.applyReview(id1, ReviewGrade.good);
      }
      // 4. 模拟复习：ephemeral 回答 forget → 重置
      await vocabularyService.applyReview(id2, ReviewGrade.good);
      await vocabularyService.applyReview(id2, ReviewGrade.good);
      await vocabularyService.applyReview(id2, ReviewGrade.forget);

      // 5. 验证间隔
      final db = await dbHelper.database;
      final schedule1 = await db.query(
        TableNames.reviewSchedule,
        where: 'word_id = ?',
        whereArgs: [id1],
      );
      final r1 = schedule1.first;
      // 3次 good：间隔应 > 1 天
      expect(r1['interval_days'] as int, greaterThan(1));
      expect(r1['repetitions'] as int, equals(3));

      // ephemeral 最后一次是 forget → 间隔应重置为 1
      final schedule2 = await db.query(
        TableNames.reviewSchedule,
        where: 'word_id = ?',
        whereArgs: [id2],
      );
      final r2 = schedule2.first;
      expect(r2['interval_days'] as int, equals(1));
      expect(r2['repetitions'] as int, equals(0));
    });
  });

  // ==================== 场景 2：边界情况 ====================

  group('场景2: 边界情况', () {
    test('不存在的词：本地无结果且无 API Key 应返回 no_key', () async {
      final result = await lookupEngine.lookup('nonexistentword12345');
      expect(result.isFound, isFalse);
      expect(result.source, equals('no_key'));
      expect(result.displayText, equals('未配置 API Key'));
    });

    test('空字符串查词应返回 not_found', () async {
      final result = await lookupEngine.lookup('');
      expect(result.isNotFound, isTrue);
      expect(result.displayText, equals('未收录'));
    });

    test('特殊字符单词查词（忽略非字母字符）', () async {
      // 测试数据库查询的大小写不敏感
      final result = await lookupEngine.lookup('PERSEVERANCE');
      expect(result.isFound, isTrue);

      final result2 = await lookupEngine.lookup(' Ephemeral ');
      expect(result2.isFound, isTrue);
    });
  });

  // ==================== 场景 3：生词本操作 ====================

  group('场景3: 生词本操作', () {
    test('添加 → 搜索 → 删除 → 确认空', () async {
      // 添加
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'alpha', createdAt: DateTime.now().millisecondsSinceEpoch),
      );
      await vocabularyService.addVocabulary(
        VocabularyModel(word: 'beta', createdAt: DateTime.now().millisecondsSinceEpoch),
      );

      // 搜索
      final searchAlpha = await vocabularyService.searchVocabulary('alpha');
      expect(searchAlpha.length, equals(1));

      // 获取所有生词
      expect(await vocabularyService.getVocabularyCount(), equals(2));

      // 删除
      final all = await vocabularyService.getAllVocabulary();
      await vocabularyService.deleteVocabulary(all[0].id!);
      expect(await vocabularyService.getVocabularyCount(), equals(1));
    });

    test('生词本为空时 count 正确', () async {
      expect(await vocabularyService.getVocabularyCount(), equals(0));
      expect(await vocabularyService.getAllVocabulary(), isEmpty);
    });
  });

  // ==================== 场景 4：双语翻译 ====================

  group('场景4: 翻译', () {
    test('无 API Key 时翻译返回 null', () async {
      final result = await lookupEngine.translateParagraph('Hello world');
      expect(result, isNull);
    });

    test('无 API Key 时中译英返回 null', () async {
      final result = await lookupEngine.translateToEnglish('你好');
      expect(result, isNull);
    });
  });

  // ==================== 场景 5：API 缓存 ====================

  group('场景5: 缓存管理', () {
    test('缓存写入 → 缓存读取', () async {
      await dictionaryService.cacheApiResult('flutter', '{"def": "test"}');
      final cached = await dictionaryService.getCachedApiResult('flutter');
      expect(cached, isNotNull);
      expect(cached, contains('test'));
    });

    test('未缓存的词返回 null', () async {
      final cached = await dictionaryService.getCachedApiResult('nothing');
      expect(cached, isNull);
    });
  });
}
