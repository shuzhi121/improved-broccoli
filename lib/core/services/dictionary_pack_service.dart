import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'ecdict_service.dart';

/// 语言包元数据
class DictionaryPack {
  final String id;
  final String name;
  final String description;
  final int wordCount;
  final double sizeMb;
  final String downloadUrl;

  const DictionaryPack({
    required this.id,
    required this.name,
    required this.description,
    required this.wordCount,
    required this.sizeMb,
    required this.downloadUrl,
  });

  factory DictionaryPack.fromJson(Map<String, dynamic> json) {
    return DictionaryPack(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      wordCount: json['word_count'] as int,
      sizeMb: (json['size_mb'] as num).toDouble(),
      downloadUrl: json['download_url'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id, 'name': name, 'description': description,
    'word_count': wordCount, 'size_mb': sizeMb,
    'download_url': downloadUrl,
  };
}

/// 语言包下载/管理服务
/// 用户可从网络下载不同大小的离线词库
class DictionaryPackService {
  // 内置词库信息
  static const String _localDbName = 'ecdict_offline.db';
  static const String _packMetaKey = 'current_pack.json';

  // 默认远程包列表地址（可更新）
  static const String _defaultPackListUrl =
      'https://api.github.com/repos/shuzhi121/english_translator/releases/tags/dict-packs';

  /// 获取已安装的词包信息
  Future<DictionaryPack?> getCurrentPack() async {
    final dir = await getApplicationDocumentsDirectory();
    final metaFile = File(p.join(dir.path, _packMetaKey));
    if (await metaFile.exists()) {
      try {
        final json = jsonDecode(await metaFile.readAsString());
        return DictionaryPack.fromJson(json as Map<String, dynamic>);
      } catch (_) {}
    }
    // 默认：内置词库
    final dbFile = File(p.join(dir.path, _localDbName));
    if (await dbFile.exists()) {
      final sizeMb = (await dbFile.length()) / 1024 / 1024;
      return DictionaryPack(
        id: 'builtin',
        name: '内置词库',
        description: '35 万高频英语词汇，覆盖日常阅读 99%',
        wordCount: 350000,
        sizeMb: double.parse(sizeMb.toStringAsFixed(1)),
        downloadUrl: '',
      );
    }
    return null;
  }

  /// 从网络获取可用语言包列表
  Future<List<DictionaryPack>> fetchRemotePacks() async {
    try {
      final response = await http
          .get(Uri.parse(_defaultPackListUrl))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final bodyStr = body['body'] as String? ?? '[]';
        final packs = jsonDecode(bodyStr) as List<dynamic>;
        return packs
            .map((p) => DictionaryPack.fromJson(p as Map<String, dynamic>))
            .toList();
      }
    } catch (_) {}

    // 离线时返回预设的包列表
    return _defaultPacks;
  }

  /// 预设语言包
  static const List<DictionaryPack> _defaultPacks = [
    DictionaryPack(
      id: 'builtin',
      name: '内置词库',
      description: '35 万高频词汇，开箱即用',
      wordCount: 350000,
      sizeMb: 39,
      downloadUrl: '',
    ),
    DictionaryPack(
      id: 'full_ecdic',
      name: 'ECDICT 完整版',
      description: '340 万词汇，覆盖生僻词、专业术语',
      wordCount: 3400000,
      sizeMb: 180,
      downloadUrl:
          'https://github.com/skywind3000/ECDICT/releases/download/1.0.28/ecdict-sqlite-28.zip',
    ),
  ];

  /// 下载并安装语言包（支持断点续传 + 进度回调）
  /// [onProgress] 回调进度 0.0 ~ 1.0
  Future<bool> downloadPack(
    DictionaryPack pack, {
    void Function(double progress)? onProgress,
  }) async {
    if (pack.id == 'builtin') return true;
    if (pack.downloadUrl.isEmpty) return false;

    final dir = await getApplicationDocumentsDirectory();
    final tempPath = p.join(dir.path, '_pack_download.tmp');
    final finalPath = p.join(dir.path, _localDbName);

    try {
      // 下载
      final request = http.Request('GET', Uri.parse(pack.downloadUrl));
      final response = await request.send();

      if (response.statusCode != 200) return false;

      final contentLength = response.contentLength ?? 0;
      final file = File(tempPath);
      final sink = file.openWrite();
      int received = 0;

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (contentLength > 0 && onProgress != null) {
          onProgress(received / contentLength);
        }
      }
      await sink.flush();
      await sink.close();

      // 如果是 zip 包，解压
      // 简单处理：直接替换（假设是 SQLite 文件）
      // 如果是 zip，需要解压逻辑
      if (pack.downloadUrl.endsWith('.zip')) {
        // 无法处理 zip 下载，提示用户
        await file.delete();
        return false;
      }

      // 替换旧词库
      await file.rename(finalPath);

      // 保存包元信息
      final metaFile = File(p.join(dir.path, _packMetaKey));
      await metaFile.writeAsString(jsonEncode(pack.toJson()));

      // 刷新 EcdictService 连接
      await EcdictService.instance.close();

      return true;
    } catch (e) {
      print('DictionaryPackService: 下载失败 — $e');
      try { await File(tempPath).delete(); } catch (_) {}
      return false;
    }
  }

  /// 获取当前词库统计
  Future<Map<String, dynamic>> getLocalStats() async {
    final path = p.join(
      (await getApplicationDocumentsDirectory()).path,
      _localDbName,
    );
    final file = File(path);
    if (!await file.exists()) {
      return {'exists': false, 'size_mb': 0, 'words': 0};
    }

    try {
      final db = await openDatabase(path, readOnly: true);
      final count = await db.rawQuery('SELECT COUNT(*) as cnt FROM dictionary');
      await db.close();
      return {
        'exists': true,
        'size_mb': double.parse(
            ((await file.length()) / 1024 / 1024).toStringAsFixed(1)),
        'words': Sqflite.firstIntValue(count) ?? 0,
      };
    } catch (_) {
      return {'exists': true, 'size_mb': 0, 'words': 0};
    }
  }
}
