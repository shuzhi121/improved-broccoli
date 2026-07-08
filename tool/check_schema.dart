// 检查 ECDICT 数据库结构
import 'dart:io';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final dbPath = 'assets/dictionaries/stardict.db';
  if (!File(dbPath).existsSync()) {
    print('文件不存在: $dbPath');
    return;
  }

  final db = await databaseFactory.openDatabase(dbPath);

  // 查看所有表名
  final tables = await db.rawQuery(
    "SELECT name, sql FROM sqlite_master WHERE type='table'"
  );
  print('表:');
  for (final t in tables) {
    print('  ${t['name']}');
    print('  SQL: ${t['sql']}');
  }

  if (tables.isEmpty) {
    print('没有找到任何表！');
    await db.close();
    return;
  }

  final tableName = tables.first['name'] as String;

  // 查看表结构
  final columns = await db.rawQuery('PRAGMA table_info($tableName)');
  print('\n$tableName 表结构:');
  for (final col in columns) {
    print('  ${col['name']} (${col['type']})');
  }

  // 查看总行数
  final count = await db.rawQuery('SELECT COUNT(*) as cnt FROM $tableName');
  print('总行数: ${count.first['cnt']}');

  // 查看样本数据
  final samples = await db.rawQuery('SELECT * FROM stardict LIMIT 3');
  print('\n样本数据:');
  for (final row in samples) {
    print('  $row');
  }

  // 查看 Collins 分布
  try {
    final collinsDist = await db.rawQuery(
      'SELECT collins, COUNT(*) as cnt FROM $tableName GROUP BY collins ORDER BY collins'
    );
    print('\nCollins 星级分布:');
    for (final row in collinsDist) {
      print('  ${row['collins']} 星: ${row['cnt']} 词');
    }
  } catch (e) {
    print('\nCollins 字段访问失败: $e');
  }

  // 样本数据
  try {
    final samples = await db.rawQuery('SELECT * FROM $tableName LIMIT 3');
    print('\n样本数据:');
    for (final row in samples) {
      print('  $row');
    }
  } catch (e) {
    print('样本读取失败: $e');
  }

  await db.close();
}
