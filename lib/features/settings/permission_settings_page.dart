import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/services/deepseek_api_service.dart';
import '../../core/services/dictionary_pack_service.dart';
import '../../core/services/permission_service.dart';
import 'agreement_page.dart';

/// 权限与设置页面
/// 管理：
/// 1. DeepSeek API Key 配置
/// 2. 无障碍服务开关引导（仅 Android）
/// 3. 电池优化权限（仅 Android）
class PermissionSettingsPage extends StatefulWidget {
  const PermissionSettingsPage({super.key});

  @override
  State<PermissionSettingsPage> createState() => _PermissionSettingsPageState();
}

class _PermissionSettingsPageState extends State<PermissionSettingsPage> {
  final PermissionService _permissionService = PermissionService.instance;
  final DeepSeekApiService _apiService = DeepSeekApiService.instance;
  final TextEditingController _apiKeyCtrl = TextEditingController();

  bool _batteryOptimized = false;
  bool _accessibilityEnabled = false;
  bool _accessibilityRunning = false;
  bool _loading = true;
  bool _apiKeySet = false;
  bool _showApiKey = false;

  /// 平台检测
  bool _isAndroid = false;
  bool _isDesktop = false;

  // 语言包管理
  final DictionaryPackService _packService = DictionaryPackService();
  DictionaryPack? _currentPack;
  List<DictionaryPack> _remotePacks = [];
  bool _downloadingPack = false;
  double _downloadProgress = 0;

  // 模型提供商选择
  String _selectedProvider = 'deepseek';
  static const String _providerPrefKey = 'api_provider_id';

  // 查词弹窗设置
  int _cardDwellTime = 3;
  static const String _dwellTimePrefKey = 'card_dwell_time';
  String get _dwellTimeDesc {
    switch (_cardDwellTime) {
      case 0: return '手动点击 ✖️ 关闭';
      case 3: return '3 秒后自动关闭';
      case 10: return '10 秒后自动关闭';
      default: return '$_cardDwellTime 秒后自动关闭';
    }
  }

  @override
  void initState() {
    super.initState();
    _isAndroid = _detectAndroid();
    _isDesktop = _detectDesktop();
    _loadProvider();
    _refresh();
  }

  bool _detectAndroid() {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  bool _detectDesktop() {
    try {
      return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);

    final battery = await _permissionService.isIgnoringBatteryOptimizations();
    final accessibilityEnabled =
        await _permissionService.isAccessibilityServiceEnabled();
    final accessibilityRunning =
        await _permissionService.isAccessibilityServiceRunning();
    final keySet = await _apiService.isApiKeySet;
    final savedKey = await _apiService.getApiKey();
    if (savedKey != null) {
      _apiKeyCtrl.text = savedKey;
    }

    // 加载语言包信息
    _currentPack = await _packService.getCurrentPack();
    if (!_isDesktop) {
      _remotePacks = await _packService.fetchRemotePacks();
    }

    if (mounted) {
      setState(() {
        _batteryOptimized = battery;
        _accessibilityEnabled = accessibilityEnabled;
        _accessibilityRunning = accessibilityRunning;
        _apiKeySet = keySet;
        _loading = false;
      });
    }
  }

  /// 从 SharedPreferences 加载上次选择的模型提供商 + 弹窗设置
  Future<void> _loadProvider() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_providerPrefKey) ?? 'deepseek';
      _selectedProvider = saved;
      _apiService.setProvider(saved);
      _cardDwellTime = prefs.getInt(_dwellTimePrefKey) ?? 3;
    } catch (_) {}
  }

  /// 保存模型提供商选择
  Future<void> _saveProvider(String id) async {
    setState(() => _selectedProvider = id);
    _apiService.setProvider(id);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_providerPrefKey, id);
    } catch (_) {}
  }

  /// 保存查词弹窗停留时间
  Future<void> _saveDwellTime(int seconds) async {
    setState(() => _cardDwellTime = seconds);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_dwellTimePrefKey, seconds);
    } catch (_) {}
  }

  /// 打开 API 官网（跳转前弹窗提醒保存 Key）
  Future<void> _openApiWebsite() async {
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('前往获取 API Key'),
        content: const Text(
          '⚠️  请先确认已保存当前的 API Key（如有）。\n\n'
          '离开此页面后，Key 将不可见（仅显示已配置状态）。\n\n'
          '如需查看或更换 Key，需清除后重新输入。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('前往官网'),
          ),
        ],
      ),
    );

    if (proceed == true) {
      final urls = {
        'deepseek': 'https://platform.deepseek.com/',
        'openai': 'https://platform.openai.com/api-keys',
        'qwen': 'https://bailian.console.aliyun.com/',
        'glm': 'https://open.bigmodel.cn/usercenter/apikeys',
      };
      final url = urls[_selectedProvider] ?? 'https://platform.deepseek.com/';
      try {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
  }

  /// 查询 DeepSeek 余额
  Future<void> _checkBalance() async {
    // 非 DeepSeek 提供商，跳转官网查看
    if (_selectedProvider != 'deepseek') {
      final urls = {
        'openai': 'https://platform.openai.com/usage',
        'qwen': 'https://bailian.console.aliyun.com/',
        'glm': 'https://open.bigmodel.cn/',
      };
      final url = urls[_selectedProvider] ?? 'https://platform.deepseek.com/';
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('查看用量'),
          content: Text('${_apiService.currentProviderName} 不提供余额查询接口。\n\n是否前往官网查看用量？'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('前往官网')),
          ],
        ),
      );
      if (go == true) {
        try {
          await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        } catch (_) {}
      }
      return;
    }

    // DeepSeek 余额查询
    final apiKey = await _apiService.getApiKey();
    if (apiKey == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先配置 API Key'), behavior: SnackBarBehavior.floating),
        );
      }
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const AlertDialog(
        content: Row(children: [
          CircularProgressIndicator(strokeWidth: 2),
          SizedBox(width: 16),
          Text('查询中...'),
        ]),
      ),
    );

    try {
      final response = await http.get(
        Uri.parse('https://api.deepseek.com/user/balance'),
        headers: {'Authorization': 'Bearer $apiKey'},
      ).timeout(const Duration(seconds: 10));

      if (mounted) Navigator.pop(context); // 关闭加载框

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final infos = data['balance_infos'] as List<dynamic>?;
        if (infos != null && infos.isNotEmpty) {
          final info = infos.first as Map<String, dynamic>;
          final total = double.tryParse((info['total_balance'] as String?) ?? '0') ?? 0;
          final isAvailable = data['is_available'] as bool? ?? false;

          // 估算可用次数（按平均每次 0.01 元估算）
          final estimatedCalls = total > 0 ? (total / 0.01).toInt() : 0;

          if (mounted) {
            showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Row(children: [
                  Icon(Icons.account_balance_wallet_outlined,
                      color: total > 1 ? Colors.green : Colors.orange, size: 22),
                  const SizedBox(width: 8),
                  const Text('余额'),
                ]),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('可用余额：¥$total',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text('账户状态：${isAvailable ? "正常" : "不可用"}',
                        style: TextStyle(color: isAvailable ? Colors.green : Colors.red)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.blue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('💰 大概能用多久？',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(
                            '日常使用（查词 + 翻译 + AI 助手）约 ¥0.01-0.05/次。\n'
                            '$estimatedCalls 次估算可调用约 $estimatedCalls 次。\n'
                            '重度用户每月约消耗 ¥3-10。',
                            style: TextStyle(fontSize: 12, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('知道了'),
                  ),
                ],
              ),
            );
          }
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('查询失败（${response.statusCode}）'), behavior: SnackBarBehavior.floating),
          );
        }
      }
    } catch (_) {
      if (mounted) Navigator.pop(context); // 关闭加载框
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('网络错误，无法查询余额'), behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  Future<void> _saveApiKey() async {
    final key = _apiKeyCtrl.text.trim();
    if (key.isEmpty) return;

    await _apiService.setApiKey(key);
    setState(() => _apiKeySet = true);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('API Key 已保存'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _clearApiKey() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清除 API Key'),
        content: const Text('确定要清除已保存的 API Key 吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清除')),
        ],
      ),
    );
    if (confirm == true) {
      await _apiService.clearApiKey();
      _apiKeyCtrl.clear();
      setState(() => _apiKeySet = false);
    }
  }

  Future<void> _requestBatteryOpt() async {
    await _permissionService.requestBatteryOptimization();
    await Future.delayed(const Duration(milliseconds: 500));
    _refresh();
  }

  Future<void> _openAccessibilitySettings() async {
    await _permissionService.openAccessibilitySettings();
    await Future.delayed(const Duration(seconds: 2));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('权限与设置')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // ---- AI 服务配置（全平台） ----
                _buildSectionHeader('AI 服务', Icons.cloud, theme),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 模型提供商选择
                        Row(
                          children: [
                            Icon(Icons.smart_toy_outlined, size: 16,
                                color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text('模型提供商',
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500)),
                            const Spacer(),
                            DropdownButton<String>(
                              value: _selectedProvider,
                              isDense: true,
                              underline: const SizedBox(),
                              items: DeepSeekApiService.providers.map((p) {
                                return DropdownMenuItem(
                                  value: p.id,
                                  child: Text(p.name, style: const TextStyle(fontSize: 13)),
                                );
                              }).toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _selectedProvider = v);
                                  _saveProvider(v);
                                }
                              },
                            ),
                          ],
                        ),
                        const Divider(height: 16),
                        // API Key 输入
                        TextField(
                          controller: _apiKeyCtrl,
                          obscureText: !_showApiKey,
                          decoration: InputDecoration(
                            labelText: 'API Key',
                            hintText: 'sk-...',
                            border: const OutlineInputBorder(),
                            isDense: true,
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: Icon(
                                    _showApiKey ? Icons.visibility_off : Icons.visibility,
                                    size: 20,
                                  ),
                                  onPressed: () => setState(() => _showApiKey = !_showApiKey),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _saveApiKey,
                                icon: const Icon(Icons.save, size: 18),
                                label: const Text('保存'),
                              ),
                            ),
                            if (_apiKeySet) ...[
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: _clearApiKey,
                                style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                                child: const Text('清除'),
                              ),
                            ],
                          ],
                        ),
                        if (_apiKeySet)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Icon(Icons.check_circle, size: 14, color: Colors.green),
                                const SizedBox(width: 4),
                                Text('已配置（${_apiService.currentProviderName}）',
                                    style: TextStyle(fontSize: 12, color: Colors.green)),
                              ],
                            ),
                          )
                        else
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              'Key 仅在此页面可见，保存后不再显示',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        // 一键跳转官网按钮
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _openApiWebsite,
                            icon: const Icon(Icons.open_in_new, size: 16),
                            label: Text('注册 / 获取 $_selectedProvider API Key'),
                          ),
                        ),
                        const SizedBox(height: 8),
                        // 余额查询按钮
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _apiKeySet ? _checkBalance : null,
                            icon: const Icon(Icons.account_balance_wallet_outlined, size: 16),
                            label: Text(_selectedProvider == 'deepseek'
                                ? '查询余额 / 估算可用次数'
                                : '查看用量'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // ---- Android 专属：无障碍服务 + 电池优化 ----
                if (_isAndroid) ...[
                  const SizedBox(height: 24),
                  _buildSectionHeader('剪贴板监听', Icons.content_paste, theme),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('无障碍服务'),
                          subtitle: const Text('在任意 App 复制文本后自动弹出查词'),
                          value: _accessibilityEnabled,
                          onChanged: (_) => _openAccessibilitySettings(),
                          secondary: Icon(
                            Icons.accessibility_new,
                            color: _accessibilityEnabled
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_accessibilityEnabled)
                          ListTile(
                            leading: Icon(
                              Icons.circle,
                              size: 12,
                              color: _accessibilityRunning ? Colors.green : Colors.orange,
                            ),
                            title: Text(
                              _accessibilityRunning ? '服务运行中' : '服务未运行',
                              style: TextStyle(
                                color: _accessibilityRunning ? Colors.green : Colors.orange,
                              ),
                            ),
                            subtitle: Text(
                              _accessibilityRunning
                                  ? '正在监听剪贴板变化'
                                  : '服务已启用但暂未运行，请重启应用',
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildInfoCard(
                    icon: Icons.info_outline,
                    text: '启用后，在任何 App 中复制文字，英语翻译器将自动识别并显示查词或翻译结果。',
                    theme: theme,
                  ),

                  const SizedBox(height: 24),
                  _buildSectionHeader('后台保活', Icons.battery_charging_full, theme),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          title: const Text('忽略电池优化'),
                          subtitle: const Text('防止 MIUI/HyperOS 杀后台'),
                          value: _batteryOptimized,
                          onChanged: (_) => _requestBatteryOpt(),
                          secondary: const Icon(Icons.battery_saver),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildInfoCard(
                    icon: Icons.info_outline,
                    text: '小米 14 Ultra 的 HyperOS 系统可能会在后台关闭应用。'
                        '开启此选项可确保剪贴板监听服务持续运行。',
                    theme: theme,
                  ),
                ],

                const SizedBox(height: 24),

                // ---- 查词弹窗设置（全平台） ----
                _buildSectionHeader('查词设置', Icons.touch_app, theme),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        Icon(Icons.timer_outlined, size: 18, color: theme.colorScheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('查词弹窗停留时间',
                                  style: TextStyle(fontSize: 14)),
                              Text(
                                _dwellTimeDesc,
                                style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        DropdownButton<int>(
                          value: _cardDwellTime,
                          isDense: true,
                          underline: const SizedBox(),
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('手动关闭', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 3, child: Text('3 秒', style: TextStyle(fontSize: 13))),
                            DropdownMenuItem(value: 10, child: Text('10 秒', style: TextStyle(fontSize: 13))),
                          ],
                          onChanged: (v) {
                            if (v != null) _saveDwellTime(v);
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // ---- 语言包管理（全平台） ----
                _buildSectionHeader('离线词库', Icons.storage, theme),
                const SizedBox(height: 8),
                _buildPackManager(theme),

                const SizedBox(height: 24),

                // ---- 服务协议 ----
                _buildSectionHeader('法律信息', Icons.description_outlined, theme),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: Icon(Icons.article_outlined,
                        color: theme.colorScheme.primary),
                    title: const Text('服务协议与免责声明'),
                    subtitle: const Text('用户协议 · 隐私说明 · AI 免责'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AgreementPage(),
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 24),

                // ---- 关于 ----
                _buildSectionHeader('关于', Icons.info_outline, theme),
                const SizedBox(height: 8),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.menu_book, size: 18, color: theme.colorScheme.primary),
                            const SizedBox(width: 8),
                            Text('英语阅读翻译器',
                                style: TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text('v1.0.0 · 源码已开源',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            )),
                        const Divider(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.warning_amber_rounded, size: 14,
                                color: theme.colorScheme.error),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '本 App 开发者仅在抖音发布，其他平台均为盗版，请勿购买。',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.code, size: 14,
                                color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 6),
                            Text('GitHub 开源',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: theme.colorScheme.onSurfaceVariant,
                                )),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 24),
                Center(
                  child: TextButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('刷新状态'),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// 语言包管理器
  Widget _buildPackManager(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 当前词库信息
            Row(
              children: [
                Icon(Icons.check_circle, size: 16,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _currentPack != null
                        ? '${_currentPack!.name}（${_currentPack!.wordCount ~/ 10000}万词）'
                        : '未加载',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            if (_currentPack != null) ...[
              const SizedBox(height: 4),
              Text(
                '${_currentPack!.description} · ${_currentPack!.sizeMb}MB',
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],

            // 下载进度
            if (_downloadingPack) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _downloadProgress),
              const SizedBox(height: 4),
              Text(
                '下载中 ${(_downloadProgress * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],

            // 可用语言包列表
            if (_remotePacks.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Text('可下载词库',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurfaceVariant,
                  )),
              const SizedBox(height: 4),
              ..._remotePacks
                  .where((p) => p.id != _currentPack?.id)
                  .map((p) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.cloud_download_outlined, size: 20),
                        title: Text(p.name, style: const TextStyle(fontSize: 14)),
                        subtitle: Text(
                          '${p.wordCount ~/ 10000}万词 · ${p.sizeMb}MB',
                          style: TextStyle(
                            fontSize: 12,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        trailing: _downloadingPack
                            ? const SizedBox(
                                width: 20, height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(Icons.download, size: 18),
                        onTap: _downloadingPack ? null : () => _downloadPack(p),
                      )),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _downloadPack(DictionaryPack pack) async {
    setState(() {
      _downloadingPack = true;
      _downloadProgress = 0;
    });

    final success = await _packService.downloadPack(
      pack,
      onProgress: (p) {
        if (mounted) setState(() => _downloadProgress = p);
      },
    );

    if (mounted) {
      setState(() => _downloadingPack = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(success ? '词库升级完成！' : '下载失败，请检查网络'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      _refresh();
    }
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String text,
    required ThemeData theme,
  }) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 16, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
