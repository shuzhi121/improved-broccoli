import 'package:flutter/material.dart';

import '../../core/services/lookup_engine.dart';

/// 翻译底部面板（双语对照）
/// 段落级别中英互译，显示原文与译文上下对照
class TranslationSheet extends StatefulWidget {
  final String text;
  final LookupEngine lookupEngine;

  const TranslationSheet({
    super.key,
    required this.text,
    required this.lookupEngine,
  });

  @override
  State<TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends State<TranslationSheet> {
  late Future<String?> _translationFuture;
  bool _isEnglish = true;
  String _targetLang = '中文';
  bool _showBilingual = true; // 双语对照模式

  @override
  void initState() {
    super.initState();
    _detectLang();
    _translationFuture = widget.lookupEngine.translateParagraph(widget.text);
  }

  void _detectLang() {
    final chineseCount = widget.text.runes.where(
      (r) => r >= 0x4E00 && r <= 0x9FFF,
    ).length;
    _isEnglish = chineseCount < widget.text.length * 0.3;
    _targetLang = _isEnglish ? '中文' : 'English';
  }

  void _swapTranslation() {
    setState(() {
      _targetLang = _targetLang == '中文' ? 'English' : '中文';
      _translationFuture = _targetLang == '中文'
          ? widget.lookupEngine.translateParagraph(widget.text)
          : widget.lookupEngine.translateToEnglish(widget.text);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.5,
      minChildSize: 0.35,
      maxChildSize: 0.8,
      expand: false,
      builder: (_, scrollController) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            children: [
              // 拖拽把手
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 12),
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              // 标题栏
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Text('翻译', style: theme.textTheme.titleMedium),
                    const Spacer(),
                    // 双语对照开关
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('对照',
                            style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant)),
                        Switch(
                          value: _showBilingual,
                          onChanged: (v) => setState(() => _showBilingual = v),
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: _swapTranslation,
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: Text(_targetLang == '中文' ? '英→中' : '中→英'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // 内容区
              Expanded(
                child: FutureBuilder<String?>(
                  future: _translationFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }

                    final translation = snapshot.data;
                    if (translation == null) {
                      return _buildError(theme);
                    }

                    if (_showBilingual) {
                      return _buildBilingualView(
                          translation, theme, scrollController);
                    }
                    return _buildSingleView(translation, theme, scrollController);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 错误状态
  Widget _buildError(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(Icons.cloud_off, size: 40,
              color: theme.colorScheme.error.withValues(alpha: 0.6)),
          const SizedBox(height: 12),
          Text(
            '翻译失败\n请检查 API Key 配置或网络连接',
            style: theme.textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// 纯译文模式（仅显示翻译结果）
  Widget _buildSingleView(
      String translation, ThemeData theme, ScrollController scrollCtrl) {
    return SingleChildScrollView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 原文标签
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              _isEnglish ? '英文原文' : '中文原文',
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            widget.text,
            style: TextStyle(
              fontSize: 13,
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          // 译文标签
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              _targetLang == '中文' ? '中文翻译' : 'English Translation',
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.secondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            translation,
            style: TextStyle(
              fontSize: 16,
              height: 1.7,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  /// 双语对照模式（原文与译文上下对照显示）
  Widget _buildBilingualView(
      String translation, ThemeData theme, ScrollController scrollCtrl) {
    return SingleChildScrollView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // --- 原文区域 ---
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: theme.colorScheme.outlineVariant,
                width: 0.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.text_fields,
                        size: 14,
                        color: theme.colorScheme.primary),
                    const SizedBox(width: 6),
                    Text(
                      _isEnglish ? 'EN' : '中文',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  widget.text,
                  style: const TextStyle(
                    fontSize: 14,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // --- 翻译箭头指示 ---
          Center(
            child: Icon(
              Icons.arrow_downward,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant
                  .withValues(alpha: 0.4),
            ),
          ),
          const SizedBox(height: 12),
          // --- 译文区域 ---
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer
                  .withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: theme.colorScheme.outlineVariant,
                width: 0.5,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.translate,
                        size: 14,
                        color: theme.colorScheme.secondary),
                    const SizedBox(width: 6),
                    Text(
                      _targetLang == '中文' ? '中文翻译' : 'EN',
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.secondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(
                  translation,
                  style: const TextStyle(
                    fontSize: 15,
                    height: 1.7,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
