import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../lib/core/database/database_helper.dart';
import '../lib/core/database/tables.dart';
import '../lib/core/services/deepseek_api_service.dart';
import '../lib/core/services/dictionary_service.dart';
import '../lib/core/services/ecdict_service.dart';
import '../lib/core/services/lookup_engine.dart';
import '../lib/models/word_model.dart';

/// API 层测试
/// 测试目标：
/// 1. DeepSeekApiService 基本结构
/// 2. 无 API Key 时的行为（返回 null）
/// 3. 双层查词引擎的本地查词路径（通过 ECDICT）
/// 4. 双层查词引擎的无 API Key 路径
/// 5. 翻译功能（无 Key 兜底）
void main() {
  // 初始化 sqflite_ffi
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late DatabaseHelper dbHelper;
  late DictionaryService dictionaryService;
  late LookupEngine lookupEngine;
  late DeepSeekApiService apiService;
  late String testDbPath;
  String ecdictTestDbPath = '';

  setUp(() async {
    testDbPath =
        '${Directory.systemTemp.path}/api_test_${DateTime.now().millisecondsSinceEpoch}.db';
    DatabaseHelper.testDbPath = testDbPath;

    dbHelper = DatabaseHelper.instance;
    dictionaryService = DictionaryService();
    lookupEngine = LookupEngine();
    apiService = DeepSeekApiService.instance;

    // 初始化数据库
    await dbHelper.database;

    // 加载 .env（可能不存在，如在 CI 环境中）
    try { await dotenv.load(fileName: '.env'); } catch (_) {}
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

  // ==================== 测试组 1：API 服务基本结构 ====================

  group('DeepSeekApiService 基本结构', () {
    test('isApiKeySet 在默认配置下应为 false', () async {
      expect(await apiService.isApiKeySet, isFalse);
    });

    test('查词超时常量应为 3000 毫秒', () {
      expect(DeepSeekApiService.lookupTimeoutMs, equals(3000));
    });

    test('翻译超时常量应为 5000 毫秒', () {
      expect(DeepSeekApiService.translateTimeoutMs, equals(5000));
    });

    test('无 API Key 时 lookupWord 应返回 null', () async {
      final result = await apiService.lookupWord('hello');
      expect(result, isNull);
    });

    test('无 API Key 时 translate 应返回 null', () async {
      final result = await apiService.translate('hello world');
      expect(result, isNull);
    });

    test('translateToChinese 无 Key 时应返回 null', () async {
      final result = await apiService.translateToChinese('hello');
      expect(result, isNull);
    });

    test('translateToEnglish 无 Key 时应返回 null', () async {
      final result = await apiService.translateToEnglish('你好');
      expect(result, isNull);
    });

    test('空文本翻译应返回"无法翻译"', () async {
      // 空文本检查是本地逻辑，在 API Key 检查之前
      final result = await apiService.translate('');
      expect(result, equals('无法翻译'));
    });
  });

  // ==================== 测试组 2：双层查词引擎 ====================

  group('双层查词引擎', () {
    setUp(() async {
      // 创建 ECDICT 测试词库文件
      ecdictTestDbPath =
          '${Directory.systemTemp.path}/ecdict_test_${DateTime.now().millisecondsSinceEpoch}.db';
      final ecdictDb = await openDatabase(ecdictTestDbPath);

      await ecdictDb.execute('''
        CREATE TABLE dictionary (
          word TEXT PRIMARY KEY,
          phonetic TEXT DEFAULT '',
          definition TEXT DEFAULT '',
          translation TEXT DEFAULT '',
          pos TEXT DEFAULT ''
        )
      ''');

      await ecdictDb.insert('dictionary', {
        'word': 'apple',
        'pos': 'n.',
        'phonetic': '/ˈæp.əl/',
        'definition': 'A round fruit with red or green skin.',
        'translation': '苹果',
      });
      await ecdictDb.insert('dictionary', {
        'word': 'cachedword',
        'pos': 'n.',
        'phonetic': '/kæʃt/',
        'definition': 'A test cached definition.',
        'translation': '测试缓存释义',
      });
      await ecdictDb.close();

      // 设置 ECDICT 测试路径
      EcdictService.testDbPath = ecdictTestDbPath;

      // 插入 API 缓存词条到主数据库
      final db = await dbHelper.database;
      await db.insert(TableNames.cacheEntries, {
        'word': 'cachedword',
        'raw_response': '[n.]: A test cached definition. | [测试缓存释义]',
        'source': 'api',
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    });

    test('本地存在的词应返回 source=local 和完整释义', () async {
      final result = await lookupEngine.lookup('apple');
      expect(result.isFound, isTrue);
      expect(result.isFromLocal, isTrue);
      expect(result.localDefinitions, isNotEmpty);
      expect(result.localDefinitions!.first.englishDef, contains('fruit'));
      expect(result.displayText, contains('苹果'));
    });

    test('本地查词忽略大小写', () async {
      final result = await lookupEngine.lookup('APPLE');
      expect(result.isFromLocal, isTrue);
    });

    test('本地不存在的词且无 API Key 应返回 no_key', () async {
      final result = await lookupEngine.lookup('xyznotfound');
      expect(result.isFound, isFalse);
      expect(result.source, equals('no_key'));
      expect(result.displayText, equals('未配置 API Key'));
    });

    test('API 缓存命中的词在本地也有时优先返回本地', () async {
      // cachedword 在 ECDICT 测试库中存在，应该返回 local 来源
      final result = await lookupEngine.lookup('cachedword');
      expect(result.isFound, isTrue);
      expect(result.isFromLocal, isTrue); // ECDICT 优先
      expect(result.localDefinitions, isNotEmpty);
    });

    test('空字符串查询应返回 not_found', () async {
      final result = await lookupEngine.lookup('');
      expect(result.isNotFound, isTrue);
    });

    test('本地词库优先于 API（即便 forceApi=false）', () async {
      final result = await lookupEngine.lookup('apple');
      expect(result.isFromLocal, isTrue);
    });

    test('forceApi=true 应跳过本地词库', () async {
      // apple 在本地存在，但 forceApi=true 且无 API Key → no_key
      final result = await lookupEngine.lookup('apple', forceApi: true);
      // 无 Key 时即使 forceApi 也会返回 no_key
      expect(result.source, equals('no_key'));
    });
  });

  // ==================== 测试组 3：翻译 ====================

  group('翻译功能', () {
    test('无 API Key 时 translateParagraph 应返回 null', () async {
      final result = await lookupEngine.translateParagraph('Hello world');
      expect(result, isNull);
    });

    test('无 API Key 时 translateToEnglish 应返回 null', () async {
      final result = await lookupEngine.translateToEnglish('你好');
      expect(result, isNull);
    });
  });

  // ==================== 测试组 4：LookupResult 模型 ====================

  group('LookupResult 模型', () {
    test('local 结果 isFromLocal=true', () {
      final result = LookupResult(
        word: 'test',
        source: 'local',
        localDefinitions: [
          WordModel(
            word: 'test',
            pos: 'v.',
            englishDef: 'To examine.',
            chineseDef: '测试',
          ),
        ],
      );
      expect(result.isFromLocal, isTrue);
      expect(result.isFound, isTrue);
      expect(result.displayText, contains('测试'));
    });

    test('api 结果 displayText 返回原始响应', () {
      final result = LookupResult(
        word: 'test',
        source: 'api',
        apiRawResponse: '[n.]: A test. | [测试]',
      );
      expect(result.isFromApi, isTrue);
      expect(result.displayText, contains('A test'));
    });

    test('not_found 结果 displayText 返回"未收录"', () {
      final result = LookupResult(word: 'xyz', source: 'not_found');
      expect(result.isNotFound, isTrue);
      expect(result.displayText, equals('未收录'));
    });

    test('timeout 结果 displayText 返回"网络超时"', () {
      final result = LookupResult(word: 'test', source: 'timeout');
      expect(result.displayText, equals('网络超时'));
    });

    test('no_key 结果 displayText 返回未配置提示', () {
      final result = LookupResult(word: 'test', source: 'no_key');
      expect(result.displayText, equals('未配置 API Key'));
    });
  });

  // ==================== 测试组 5：批量查词 ====================

  group('批量查词', () {
    setUp(() async {
      ecdictTestDbPath =
          '${Directory.systemTemp.path}/ecdict_batch_${DateTime.now().millisecondsSinceEpoch}.db';
      final ecdictDb = await openDatabase(ecdictTestDbPath);

      await ecdictDb.execute('''
        CREATE TABLE dictionary (
          word TEXT PRIMARY KEY,
          phonetic TEXT DEFAULT '',
          definition TEXT DEFAULT '',
          translation TEXT DEFAULT '',
          pos TEXT DEFAULT ''
        )
      ''');

      await ecdictDb.insert('dictionary', {
        'word': 'cat',
        'pos': 'n.',
        'definition': 'A small domesticated carnivorous mammal.',
        'translation': '猫',
      });
      await ecdictDb.insert('dictionary', {
        'word': 'dog',
        'pos': 'n.',
        'definition': 'A domesticated carnivorous mammal.',
        'translation': '狗',
      });
      await ecdictDb.close();

      EcdictService.testDbPath = ecdictTestDbPath;
    });

    test('批量查词应返回所有结果', () async {
      final results = await lookupEngine.lookupAll(['cat', 'dog', 'unknown']);
      expect(results.length, equals(3));
      expect(results['cat']!.isFromLocal, isTrue);
      expect(results['dog']!.isFromLocal, isTrue);
      expect(results['unknown']!.isFound, isFalse);
    });

    test('批量查词应去重', () async {
      final results = await lookupEngine.lookupAll(['cat', 'CAT', 'cat']);
      expect(results.length, equals(1)); // 三个相同单词去重为 1
    });
  });
}
