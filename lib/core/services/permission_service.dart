import 'package:flutter/services.dart';

/// Android 原生权限通信服务
/// 通过 MethodChannel 与 MainActivity.kt 交互
class PermissionService {
  static const _permissionChannel = MethodChannel('com.english.translator/permission');

  PermissionService._internal();
  static final PermissionService instance = PermissionService._internal();

  /// 请求忽略电池优化（MIUI/HyperOS 后台保活）
  Future<bool> requestBatteryOptimization() async {
    try {
      await _permissionChannel.invokeMethod('requestBatteryOptimization');
      return true;
    } catch (e) {
      return false;
    }
  }

  /// 检查是否已忽略电池优化
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      final result = await _permissionChannel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 检查无障碍服务是否已启用
  Future<bool> isAccessibilityServiceEnabled() async {
    try {
      final result = await _permissionChannel.invokeMethod<bool>(
        'isAccessibilityServiceEnabled',
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 检查无障碍服务是否正在运行
  Future<bool> isAccessibilityServiceRunning() async {
    try {
      final result = await _permissionChannel.invokeMethod<bool>(
        'isAccessibilityServiceRunning',
      );
      return result ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 打开无障碍设置页面
  Future<void> openAccessibilitySettings() async {
    try {
      await _permissionChannel.invokeMethod('openAccessibilitySettings');
    } catch (e) {
      // ignore
    }
  }
}
