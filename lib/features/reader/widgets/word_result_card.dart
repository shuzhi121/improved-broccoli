import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../../core/services/lookup_engine.dart';

/// 查词结果浮动卡片
/// 阅读页顶部滑入，由父组件控制动画，根据设定自动关闭或手动关闭
class WordResultCard extends StatefulWidget {
  final LookupResult result;
  final VoidCallback? onAddToVocab;
  final VoidCallback? onDismiss;
  final bool showCloseButton; // true=手动关闭模式显示 ✖️ 按钮

  const WordResultCard({
    super.key,
    required this.result,
    this.onAddToVocab,
    this.onDismiss,
    this.showCloseButton = false,
  });

  @override
  State<WordResultCard> createState() => _WordResultCardState();
}

class _WordResultCardState extends State<WordResultCard> {
  final FlutterTts _tts = FlutterTts();

  @override
  void initState() {
    super.initState();
    _speak();
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Future<void> _speak() async {
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.4);
      await _tts.speak(widget.result.word);
    } catch (_) {}
  }

  void _dismiss() {
    widget.onDismiss?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final result = widget.result;

    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 8,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.97),
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.92),
            theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Card(
          elevation: 6,
          shadowColor: theme.shadowColor.withValues(alpha: 0.3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: result.isFound
              ? _buildFound(result, theme)
              : _buildNotFound(result, theme),
        ),
      ),
    );
  }

  Widget _buildFound(LookupResult result, ThemeData theme) {
    final definitions = result.localDefinitions ?? [];
    final first = definitions.isNotEmpty ? definitions.first : null;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 第一行：单词 + 操作按钮
          Row(
            children: [
              // 单词（加粗大号）
              Expanded(
                child: Text(
                  result.word,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              // 发音按钮
              IconButton(
                icon: const Icon(Icons.volume_up, size: 20),
                tooltip: '朗读',
                onPressed: _speak,
                visualDensity: VisualDensity.compact,
              ),
              // 收藏按钮
              IconButton(
                icon: const Icon(Icons.bookmark_add_outlined, size: 20),
                tooltip: '加入生词本',
                onPressed: () {
                  widget.onAddToVocab?.call();
                  _dismiss();
                },
                visualDensity: VisualDensity.compact,
              ),
              // 关闭按钮（手动关闭模式才显示）
              if (widget.showCloseButton)
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: _dismiss,
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          if (first != null) ...[
            const SizedBox(height: 4),
            // 词性 + 音标
            Row(
              children: [
                if (first.posLabel.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      first.posLabel,
                      style: TextStyle(
                        fontSize: 11,
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                if (first.phonetic.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    first.phonetic,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            // 英文释义
            Text(
              first.englishDef,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
            if (first.chineseDef.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                first.chineseDef,
                style: TextStyle(
                  fontSize: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildNotFound(LookupResult result, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Text(
              result.displayText,
              style: TextStyle(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 18),
            onPressed: _dismiss,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
