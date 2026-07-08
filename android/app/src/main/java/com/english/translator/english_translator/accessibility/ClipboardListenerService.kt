package com.english.translator.english_translator.accessibility

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import android.util.Log
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.plugin.common.MethodChannel

/**
 * 剪贴板监听无障碍服务
 *
 * 功能：
 * 1. 监听全局剪贴板变化
 * 2. 提取复制文本并发送到 Flutter 层
 * 3. MIUI/HyperOS 后台保活适配
 */
class ClipboardListenerService : AccessibilityService() {

    companion object {
        private const val TAG = "ClipboardService"
        private const val CHANNEL = "com.english.translator/clipboard"

        // 服务是否正在运行
        var isRunning = false
            private set

        // 上次处理的剪贴板内容（防重复推送）
        private var lastClipboardContent: String? = null
        private var lastProcessedTime: Long = 0
    }

    private var methodChannel: MethodChannel? = null

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        Log.d(TAG, "无障碍服务已创建")

        // 初始化 MethodChannel（通过缓存的 FlutterEngine）
        try {
            val engine = FlutterEngineCache.getInstance()
                .get("default_engine")
            if (engine != null) {
                methodChannel = MethodChannel(
                    engine.dartExecutor.binaryMessenger,
                    CHANNEL
                )
            }
        } catch (e: Exception) {
            Log.e(TAG, "MethodChannel 初始化失败: ${e.message}")
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        Log.d(TAG, "无障碍服务已连接")

        // 配置服务信息
        val info = AccessibilityServiceInfo().apply {
            // 监听全局窗口状态变化（剪贴板变化时触发）
            eventTypes = AccessibilityEvent.TYPES_ALL_MASK

            // 监听所有包
            packageNames = null

            // 不直接获取窗口内容（降低耗电）
            feedbackType = AccessibilityServiceInfo.FEEDBACK_GENERIC

            // 监听通知和窗口变化
            flags = AccessibilityServiceInfo.FLAG_REPORT_VIEW_IDS or
                    AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS
        }
        serviceInfo = info
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        // 只处理 TYPE_WINDOW_STATE_CHANGED 事件
        // 当用户切换应用或复制文本后切换窗口时触发
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return
        }

        // 防抖：1 秒内不重复处理
        val now = System.currentTimeMillis()
        if (now - lastProcessedTime < 1000) return
        lastProcessedTime = now

        // 读取剪贴板
        checkClipboard()
    }

    override fun onInterrupt() {
        Log.d(TAG, "无障碍服务被中断")
    }

    override fun onDestroy() {
        super.onDestroy()
        isRunning = false
        Log.d(TAG, "无障碍服务已销毁")
    }

    /**
     * 检查剪贴板内容并推送到 Flutter
     */
    private fun checkClipboard() {
        try {
            val clipboard = getSystemService(CLIPBOARD_SERVICE) as ClipboardManager
            val clipData = clipboard.primaryClip ?: return
            val itemCount = clipData.itemCount
            if (itemCount <= 0) return

            val text = clipData.getItemAt(0)?.text?.toString() ?: return
            if (text.isBlank()) return

            // 去重：与上次相同则跳过
            if (text == lastClipboardContent) return
            lastClipboardContent = text

            // 提取第一个单词（如果文本较短则整体发送）
            val word = if (text.length <= 50) {
                text.trim()
            } else {
                // 长文本取第一行或前 20 个字符
                text.trim().split("\n").firstOrNull()?.take(50) ?: text.take(50)
            }

            Log.d(TAG, "检测到剪贴板变化: $word")

            // 推送到 Flutter 层
            sendToFlutter(word)
        } catch (e: Exception) {
            Log.e(TAG, "读取剪贴板失败: ${e.message}")
        }
    }

    /**
     * 通过 MethodChannel 发送数据到 Flutter
     */
    private fun sendToFlutter(text: String) {
        try {
            methodChannel?.invokeMethod("onClipboardChanged", text, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    Log.d(TAG, "剪贴板数据已发送到 Flutter")
                }

                override fun error(code: String, message: String?, details: Any?) {
                    Log.e(TAG, "发送到 Flutter 失败: $code $message")
                }

                override fun notImplemented() {
                    Log.w(TAG, "Flutter 未实现剪贴板监听通道")
                }
            })
        } catch (e: Exception) {
            Log.e(TAG, "MethodChannel 调用失败: ${e.message}")
        }
    }
}
