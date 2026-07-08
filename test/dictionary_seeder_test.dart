import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../lib/core/services/ecdict_service.dart';

/// DictionarySeeder + EcdictService 测试
///
/// 测试目标：
/// 1. EcdictService 正确查询
/// 2. 模糊搜索
/// 3. 统计信息
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late String ecdictTestDbPath;

  /// 创建测试用的 ECDICT 格式词库
  Future<Uint8List> _createTestEcdict(List<Map<String, dynamic>> entries) async {
    final path = '${Directory.systemTemp.path}/ecd_test_${DateTime.now().millisecondsSinceEpoch}.db';
    final db = await openDatabase(path);

    await db.execute('''
      CREATE TABLE dictionary (
        word TEXT PRIMARY KEY,
        phonetic TEXT DEFAULT '',
        definition TEXT DEFAULT '',
        translation TEXT DEFAULT '',
        pos TEXT DEFAULT ''
      )
    ''');

    for (final entry in entries) {
      await db.insert('dictionary', entry, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await db.close();

    final file = File(path);
    final bytes = await file.readAsBytes();
    await file.delete();
    return bytes;
  }

  setUp(() async {});

  tearDown(() async {
    EcdictService.testDbPath = null;
    await EcdictService.instance.close();
    if (ecdictTestDbPath.isNotEmpty) {
      final f = File(ecdictTestDbPath);
      if (await f.exists()) await f.delete();
    }
  });

  group('EcdictService', () {
    test('精确查词返回正确结果', () async {
      // 创建测试词库文件
      ecdictTestDbPath = '${Directory.systemTemp.path}/ecd_svc_${DateTime.now().millisecondsSinceEpoch}.db';
      final db = await openDatabase(ecdictTestDbPath);
      await db.execute('''
        CREATE TABLE dictionary (
          word TEXT PRIMARY KEY, phonetic TEXT DEFAULT '',
          definition TEXT DEFAULT '', translation TEXT DEFAULT '', pos TEXT DEFAULT ''
        )
      ''');
      await db.insert('dictionary', {
        'word': 'test',
        'pos': 'v.',
        'phonetic': '/test/',
        'definition': 'To try or evaluate.',
        'translation': '测试',
      });
      await db.close();

      EcdictService.testDbPath = ecdictTestDbPath;
      final svc = EcdictService.instance;

      final rows = await svc.lookupWord('test');
      expect(rows.length, equals(1));
      expect(rows.first['definition'], contains('evaluate'));
    });

    test('查词忽略大小写', () async {
      ecdictTestDbPath = '${Directory.systemTemp.path}/ecd_case_${DateTime.now().millisecondsSinceEpoch}.db';
      final db = await openDatabase(ecdictTestDbPath);
      await db.execute('''
        CREATE TABLE dictionary (
          word TEXT PRIMARY KEY, phonetic TEXT DEFAULT '',
          definition TEXT DEFAULT '', translation TEXT DEFAULT '', pos TEXT DEFAULT ''
        )
      ''');
      await db.insert('dictionary', {
        'word': 'apple', 'pos': 'n.',
        'definition': 'A fruit.', 'translation': '苹果',
      });
      await db.close();

      EcdictService.testDbPath = ecdictTestDbPath;
      final svc = EcdictService.instance;

      final rows = await svc.lookupWord('APPLE');
      expect(rows.length, equals(1));
      expect(rows.first['translation'], equals('苹果'));
    });

    test('不存在的词返回空列表', () async {
      ecdictTestDbPath = '${Directory.systemTemp.path}/ecd_empty_${DateTime.now().millisecondsSinceEpoch}.db';
      final db = await openDatabase(ecdictTestDbPath);
      await db.execute('''
        CREATE TABLE dictionary (
          word TEXT PRIMARY KEY, phonetic TEXT DEFAULT '',
          definition TEXT DEFAULT '', translation TEXT DEFAULT '', pos TEXT DEFAULT ''
        )
      ''');
      await db.close();

      EcdictService.testDbPath = ecdictTestDbPath;
      final svc = EcdictService.instance;

      final rows = await svc.lookupWord('zzznotexist');
      expect(rows, isEmpty);
    });

    test('normalizeRow 正确转换词性', () {
      final result = EcdictService.normalizeRow({
        'word': 'hello',
        'pos': 'interj',
        'phonetic': '/hɛˈloʊ/',
        'definition': 'A greeting.',
        'translation': '你好',
      });
      expect(result['pos'], equals('interj.'));
      expect(result['english_def'], equals('A greeting.'));
      expect(result['chinese_def'], equals('你好'));
    });

    test('normalizeRow ECDICT 格式 n:100 转 n.', () {
      final result = EcdictService.normalizeRow({
        'word': 'apple', 'pos': 'n:100',
        'definition': 'A fruit.', 'translation': '苹果',
      });
      expect(result['pos'], equals('n.'));
    });

    test('normalizeRow ECDICT 格式 v:36/n:64 取首词性', () {
      final result = EcdictService.normalizeRow({
        'word': 'test', 'pos': 'v:36/n:64',
        'definition': 'A trial.', 'translation': '测试',
      });
      expect(result['pos'], equals('v.'));
    });

    test('normalizeRow 缺英文释义时用中文填充', () {
      final result = EcdictService.normalizeRow({
        'word': 'hello', 'pos': '',
        'definition': '',
        'translation': '你好',
      });
      expect(result['english_def'] as String, equals('你好'));
      expect(result['chinese_def'] as String, equals('你好'));
    });

    test('normalizeRow 缺中文释义时用英文填充', () {
      final result = EcdictService.normalizeRow({
        'word': 'hello', 'pos': '',
        'definition': 'A greeting.',
        'translation': '',
      });
      expect(result['english_def'] as String, equals('A greeting.'));
      expect(result['chinese_def'] as String, equals('A greeting.'));
    });
  });
}
