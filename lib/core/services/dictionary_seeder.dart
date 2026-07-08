import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 词库复制器
/// 首次启动时从 assets 复制全量 ecdict.db（gzip 压缩）到手机私有目录并解压
/// 后续查询直接访问本地解压后的数据库文件
class DictionarySeeder {
  static const String _assetPath = 'assets/dictionaries/ecdict.db';

  /// 本地解压后的词库文件名
  static const String _localDbName = 'ecdict_offline.db';

  /// 标记是否正在复制中
  bool _isCopying = false;

  /// 获取本地词库文件的完整路径
  Future<String> get localDbPath async {
    final dir = await getApplicationDocumentsDirectory();
    return p.join(dir.path, _localDbName);
  }

  /// 检查本地词库是否已就绪
  Future<bool> isReady() async {
    final path = await localDbPath;
    return File(path).exists();
  }

  /// 首次启动时从 assets 复制词库到手机私有目录
  /// 自动检测 gzip 压缩并解压；非 gzip 直接复制
  /// 返回 true 表示复制成功，false 表示已存在或失败
  Future<bool> copyIfNeeded() async {
    if (_isCopying) return false;
    if (await isReady()) return false; // 已存在，无需复制

    _isCopying = true;
    try {
      // 从 assets 读取
      final byteData = await rootBundle.load(_assetPath);
      final bytes = byteData.buffer.asUint8List();

      // 检测是否为 gzip 压缩（魔数 0x1F 0x8B）
      final bool isGzip = bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B;

      final rawBytes = isGzip ? GZipCodec().decode(bytes) : bytes;

      // 写入到手机私有目录
      final destPath = await localDbPath;
      await File(destPath).writeAsBytes(rawBytes);

      final sizeMb = rawBytes.length / 1024 / 1024;
      print('DictionarySeeder: 词库就绪 → $destPath (${sizeMb.toStringAsFixed(1)} MB${isGzip ? ", 已解压" : ""})');
      return true;
    } catch (e) {
      print('DictionarySeeder: 词库复制失败 — $e');
      return false;
    } finally {
      _isCopying = false;
    }
  }
}
