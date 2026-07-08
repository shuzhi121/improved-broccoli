import 'package:flutter/material.dart';

import '../../core/services/lookup_engine.dart';
import '../../core/services/vocabulary_service.dart';
import '../../models/vocabulary_model.dart';
import '../../models/word_model.dart';
import '../../shared/widgets/source_badge.dart';

/// 单词查词底部面板
/// 显示：英文释义（最前）→ 中文释义 → 词性 → 来源 → 操作按钮
class LookupSheet extends StatefulWidget {
  final String word;
  final LookupEngine lookupEngine;

  const LookupSheet({
    super.key,
    required this.word,
    required this.lookupEngine,
  });

  @override
  State<LookupSheet> createState() => _LookupSheetState();
}

class _LookupSheetState extends State<LookupSheet> {
  late Future<LookupResult> _resultFuture;
  final VocabularyService _vocabService = VocabularyService();
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _resultFuture = widget.lookupEngine.lookup(widget.word);
  }

  Future<void> _addToVocabulary(LookupResult result) async {
    final definition = result.isFromLocal && result.localDefinitions != null
        ? result.localDefinitions!
            .map((w) => '[${w.pos}] ${w.englishDef} | ${w.chineseDef}')
            .join('\n')
        : (result.apiRawResponse ?? '');

    await _vocabService.addVocabulary(
      VocabularyModel(
        word: widget.word,
        phonetic: result.localDefinitions?.first.phonetic ?? '',
        definition: definition,
        source: 'reader',
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    if (mounted) {
      setState(() => _saved = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已加入生词本'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 分解 API 返回的结构化文本
  List<Map<String, String>> _parseApiResponse(String raw) {
    final lines = raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
    final results = <Map<String, String>>[];
    for (final line in lines) {
      // 格式: [interj.]: Used as a greeting. | [你好；喂]
      final posMatch = RegExp(r'^\[(.+?)\]\s*:').firstMatch(line);
      final parts = line.split('|');
      if (parts.length >= 2) {
        final eng = parts[0].replaceFirst(RegExp(r'^\[.+?\]\s*:\s*'), '').trim();
        final chn = parts[1].trim().replaceAll(RegExp(r'^\[|\]$'), '');
        results.add({
          'pos': posMatch?.group(1) ?? '',
          'english': eng,
          'chinese': chn,
        });
      }
    }
    return results;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.45,
      minChildSize: 0.3,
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
                    Expanded(
                      child: Text(
                        widget.word,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              // 内容区
              Expanded(
                child: FutureBuilder<LookupResult>(
                  future: _resultFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    final result = snapshot.data;
                    if (result == null || !result.isFound) {
                      return _buildNotFound(theme, result);
                    }

                    return _buildFound(result, theme, scrollController);
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// 未找到 / 超时
  Widget _buildNotFound(ThemeData theme, LookupResult? result) {
    final message = result?.displayText ?? '查询失败';

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.search_off, size: 48,
              color: theme.colorScheme.error.withValues(alpha: 0.6)),
          const SizedBox(height: 12),
          Text(message, style: theme.textTheme.bodyLarge),
          if (result != null) ...[
            const SizedBox(height: 8),
            SourceBadge(source: result.source),
          ],
          if (result?.source == 'no_key') ...[
            const SizedBox(height: 16),
            Text(
              '请在 .env 文件中配置 DEEPSEEK_API_KEY',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  /// 找到释义
  Widget _buildFound(LookupResult result, ThemeData theme, ScrollController scrollCtrl) {
    return ListView(
      controller: scrollCtrl,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        // 来源标签
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SourceBadge(source: result.source),
        ),
        // 释义列表
        if (result.isFromLocal) ...[
          for (final def in result.localDefinitions!) ...[
            _buildLocalDef(def, theme),
          ],
        ] else if (result.apiRawResponse != null) ...[
          for (final entry in _parseApiResponse(result.apiRawResponse!)) ...[
            _buildApiDef(entry, theme),
          ],
        ],
        const Divider(height: 32),
        // 操作按钮
        Row(
          children: [
            Expanded(
              child: _saved
                  ? OutlinedButton.icon(
                      onPressed: null,
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('已保存'),
                    )
                  : FilledButton.tonalIcon(
                      onPressed: () => _addToVocabulary(result),
                      icon: const Icon(Icons.bookmark_add, size: 18),
                      label: const Text('加入生词本'),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  /// 本地词库释义卡片
  Widget _buildLocalDef(WordModel definition, ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 词性 + 音标
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    definition.posLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (definition.phonetic.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    definition.phonetic,
                    style: TextStyle(
                      fontSize: 13,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            // 英文释义（最前面，加粗突出）
            Text(
              definition.englishDef,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (definition.chineseDef.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                definition.chineseDef,
                style: TextStyle(
                  fontSize: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            // 例句
            if (definition.examples.isNotEmpty) ...[
              const SizedBox(height: 8),
              ...definition.examples.map((ex) => Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• ',
                        style: TextStyle(color: theme.colorScheme.primary)),
                    Expanded(
                      child: Text(
                        ex,
                        style: TextStyle(
                          fontSize: 13,
                          color: theme.colorScheme.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              )),
            ],
          ],
        ),
      ),
    );
  }

  /// API 返回释义卡片
  Widget _buildApiDef(Map<String, String> entry, ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (entry['pos']!.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  entry['pos']!,
                  style: TextStyle(
                    fontSize: 12,
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 10),
            // 英文释义（最前面，加粗突出）
            Text(
              entry['english']!,
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (entry['chinese']!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                entry['chinese']!,
                style: TextStyle(
                  fontSize: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
