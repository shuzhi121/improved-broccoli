package com.english.translator.english_translator

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_PERMISSION = "com.english.translator/permission"
        private const val CHANNEL_CLIPBOARD = "com.english.translator/clipboard"
        private const val REQUEST_BATTERY_OPT = 1001
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 缓存 FlutterEngine 供无障碍服务使用
        FlutterEngineCache.getInstance().put("default_engine", flutterEngine)

        // 注册权限相关 MethodChannel
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_PERMISSION
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestBatteryOptimization" -> {
                    requestBatteryOptimization()
                    result.success(true)
                }
                "isIgnoringBatteryOptimizations" -> {
                    result.success(isIgnoringBatteryOptimizations())
                }
                "isAccessibilityServiceEnabled" -> {
                    result.success(isAccessibilityServiceEnabled())
                }
                "openAccessibilitySettings" -> {
                    openAccessibilitySettings()
                    result.success(true)
                }
                "isAccessibilityServiceRunning" -> {
                    result.success(
                        com.english.translator.english_translator.accessibility.ClipboardListenerService.isRunning
                    )
                }
                else -> result.notImplemented()
            }
        }

        // 注册剪贴板监听通道（接收从 Service 发来的数据）
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_CLIPBOARD
        ).setMethodCallHandler { call, _ ->
            if (call.method == "onClipboardChanged") {
                val text = call.arguments as? String ?: return@setMethodCallHandler
                // 将剪贴板数据转发到 Flutter UI 层
                onClipboardReceived(text)
            }
        }
    }

    // ==================== 权限请求方法 ====================

    /**
     * 请求忽略电池优化（MIUI/HyperOS 后台保活）
     */
    private fun requestBatteryOptimization() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
            ).apply {
                data = android.net.Uri.parse("package:$packageName")
            }
            startActivityForResult(intent, REQUEST_BATTERY_OPT)
        }
    }

    /**
     * 检查是否已忽略电池优化
     */
    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            return powerManager.isIgnoringBatteryOptimizations(packageName)
        }
        return true // Android 6 以下不需要
    }

    /**
     * 检查无障碍服务是否已启用
     */
    private fun isAccessibilityServiceEnabled(): Boolean {
        val am = getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
        val enabledServices = am.getEnabledAccessibilityServiceList(
            android.accessibilityservice.AccessibilityServiceInfo.FEEDBACK_GENERIC
        )
        return enabledServices.any { service ->
            service.resolveInfo.serviceInfo.packageName == packageName
        }
    }

    /**
     * 打开无障碍设置页面
     */
    private fun openAccessibilitySettings() {
        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    /**
     * 剪贴板数据回调（从 Android Service → Flutter UI）
     */
    private fun onClipboardReceived(text: String) {
        // 通过 MethodChannel 反向调用 Flutter
        // 实际数据流：AccessibilityService -> MethodChannel -> 此处
        // Flutter 侧通过 EventChannel 或重复查询获取最新数据
        runOnUiThread {
            // 缓存到共享 preferences 供 Flutter 轮询
            getSharedPreferences("clipboard_prefs", Context.MODE_PRIVATE)
                .edit()
                .putString("last_clipboard", text)
                .putLong("last_time", System.currentTimeMillis())
                .apply()
        }
    }
}
