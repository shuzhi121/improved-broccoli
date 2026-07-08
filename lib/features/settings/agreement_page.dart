import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 用户服务协议显示页
/// 可复用：启动时首次同意 + 设置页查看
class AgreementPage extends StatefulWidget {
  /// 是否为首次同意模式（含勾选框和按钮）
  final bool isFirstLaunch;

  /// 同意后回调（仅首次启动模式）
  final VoidCallback? onAccepted;

  const AgreementPage({
    super.key,
    this.isFirstLaunch = false,
    this.onAccepted,
  });

  @override
  State<AgreementPage> createState() => _AgreementPageState();
}

class _AgreementPageState extends State<AgreementPage> {
  String _content = '';
  bool _loading = true;
  bool _agreed = false;

  @override
  void initState() {
    super.initState();
    _loadContent();
  }

  Future<void> _loadContent() async {
    try {
      final data = await rootBundle.loadString('assets/user_agreement.md');
      if (mounted) {
        setState(() {
          _content = data;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _content = '无法加载协议内容，请稍后重试。';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: widget.isFirstLaunch
          ? null
          : AppBar(title: const Text('服务协议与免责声明')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // 协议标题（首次启动时显示）
                if (widget.isFirstLaunch)
                  Padding(
                    padding: EdgeInsets.only(
                      top: MediaQuery.of(context).padding.top + 16,
                      left: 24,
                      right: 24,
                      bottom: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.description_outlined,
                            color: theme.colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          '用户服务协议与免责声明',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                // 协议正文
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: SelectableText(
                      _content,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.7,
                        color: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),

                // 首次启动的勾选框 + 按钮
                if (widget.isFirstLaunch) ...[
                  const Divider(height: 1),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20,
                      12,
                      20,
                      MediaQuery.of(context).padding.bottom + 16,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              height: 24,
                              width: 24,
                              child: Checkbox(
                                value: _agreed,
                                onChanged: (v) =>
                                    setState(() => _agreed = v ?? false),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '我已阅读并同意《用户服务协议与法律责任免责声明》',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: _agreed
                                      ? theme.colorScheme.onSurface
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _agreed
                                ? () {
                                    widget.onAccepted?.call();
                                  }
                                : null,
                            child: const Text('同意并继续'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
