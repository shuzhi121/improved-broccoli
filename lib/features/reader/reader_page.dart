import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/services/lookup_engine.dart';
import '../../core/services/vocabulary_service.dart';
import '../../models/vocabulary_model.dart';
import '../../shared/widgets/empty_state.dart';
import '../settings/permission_settings_page.dart';
import '../translation/translation_sheet.dart';
import 'widgets/word_result_card.dart';
import 'widgets/word_span.dart';

/// 阅读页（三合一：输入 → 阅读 → 即点即查）
class ReaderPage extends StatefulWidget {
  final VoidCallback? onWordSaved;

  const ReaderPage({super.key, this.onWordSaved});

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage>
    with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final LookupEngine _lookupEngine = LookupEngine();
  final VocabularyService _vocabService = VocabularyService();
  final ScrollController _scrollController = ScrollController();

  static const String _draftKey = 'reader_draft_text';
  static const String _dwellTimeKey = 'card_dwell_time';

  String _content = '';
  bool _isReading = false;
  bool _tapToLookup = true;
  bool _isSaving = false;

  // 浮动查词卡片状态（始终在 widget tree 中，通过动画控制显示）
  LookupResult? _lastResult;
  bool _showResultCard = false;
  Timer? _cardTimer;
  late AnimationController _cardAnimCtrl;
  late Animation<Offset> _cardSlideAnim;
  int _cardDwellTime = 3; // 默认 3 秒自动关闭

  @override
  void initState() {
    super.initState();
    _enableKeepScreenOn();
    _loadDraft();
    _loadDwellTimeSetting();
    _cardAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _cardSlideAnim = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _cardAnimCtrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _saveDraftNow(_inputController.text);
    _cardTimer?.cancel();
    _cardAnimCtrl.dispose();
    _inputController.dispose();
    _scrollController.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  // ==================== 草稿持久化 ====================

  /// 从 SharedPreferences 恢复上次编辑的文本
  Future<void> _loadDraft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_draftKey) ?? '';
      if (saved.isNotEmpty && _inputController.text.isEmpty) {
        _inputController.text = saved;
      }
    } catch (_) {}
  }

  /// 立即保存草稿到 SharedPreferences
  Future<void> _saveDraftNow(String text) async {
    if (_isSaving) return;
    _isSaving = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (text.isNotEmpty) {
        await prefs.setString(_draftKey, text);
      }
    } catch (_) {}
    _isSaving = false;
  }

  /// 加载查词弹窗停留时间设置
  Future<void> _loadDwellTimeSetting() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _cardDwellTime = prefs.getInt(_dwellTimeKey) ?? 3;
    } catch (_) {}
  }

  /// 进入阅读模式时保存一次
  void _startReading() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    // 保存草稿
    _saveDraftNow(text);

    setState(() {
      _isReading = true;
      _content = text;
      _showResultCard = false;
      _lastResult = null;
    });

    // 自动隐藏键盘
    FocusScope.of(context).unfocus();
  }

  /// 返回编辑模式
  void _backToInput() => setState(() {
        _isReading = false;
        _showResultCard = false;
        _lastResult = null;
      });

  /// 粘贴到当前文本末尾（追加模式），而非覆盖
  void _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text == null || data!.text!.isEmpty) return;

    final pasted = data.text!;
    final current = _inputController.text;

    if (current.isEmpty) {
      // 空文本框：直接粘贴
      _inputController.text = pasted;
    } else {
      // 非空：追加到末尾（先加个换行）
      final separator = current.endsWith('\n') ? '' : '\n';
      _inputController.text = '$current$separator$pasted';
    }

    // 光标移到末尾
    _inputController.selection = TextSelection.fromPosition(
      TextPosition(offset: _inputController.text.length),
    );

    // 保存草稿
    _saveDraftNow(_inputController.text);
  }

  Future<void> _enableKeepScreenOn() async {
    try {
      await WakelockPlus.enable();
    } catch (_) {}
  }

  // ==================== 即点即查核心方法 ====================

  /// 单击单词 → 查词 → 显示浮动卡片（动画控制，不重建 widget）
  void _onWordTap(String word) {
    if (!_tapToLookup) return;
    final clean = word.replaceAll(RegExp("[^a-zA-Z'\\-]"), '');
    if (clean.isEmpty) return;

    _lookupEngine.lookup(clean).then((result) {
      if (!mounted) return;
      setState(() {
        _lastResult = result;
        _showResultCard = true;
      });
      _cardTimer?.cancel();
      _cardAnimCtrl.forward(from: 0);

      // 自动关闭计时（0=手动关闭）
      if (_cardDwellTime > 0) {
        _cardTimer = Timer(Duration(seconds: _cardDwellTime), () {
          if (mounted) _dismissCard();
        });
      }
    });
  }

  /// 关闭浮动卡片（反向动画）
  void _dismissCard() {
    _cardTimer?.cancel();
    _cardAnimCtrl.reverse().then((_) {
      if (mounted) setState(() => _showResultCard = false);
    });
  }

  /// 加入生词本
  Future<void> _addToVocabulary() async {
    final result = _lastResult;
    if (result == null || !result.isFound) return;

    final definition = result.isFromLocal && result.localDefinitions != null
        ? result.localDefinitions!
            .map((w) => '[${w.pos}] ${w.englishDef} | ${w.chineseDef}')
            .join('\n')
        : (result.apiRawResponse ?? '');

    final phonetic = result.localDefinitions?.first.phonetic ?? '';

    await _vocabService.addVocabulary(
      VocabularyModel(
        word: result.word,
        phonetic: phonetic,
        definition: definition,
        source: 'reader',
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已加入生词本：${result.word}'),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
      // 通知主壳刷新生词本列表
      widget.onWordSaved?.call();
    }
  }

  // ==================== 弹窗方式（备选） ====================

  void _showTranslation(String text) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TranslationSheet(text: text, lookupEngine: _lookupEngine),
    );
  }

  void _translateFull() {
    if (_content.isNotEmpty) _showTranslation(_content);
  }

  /// 查词弹窗（独立于阅读模式，带加载状态和结果展示）
  void _openWordLookup() {
    final ctrl = TextEditingController();
    LookupResult? lookupResult;
    bool isSearching = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              title: const Text('查词'),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: ctrl,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        hintText: '输入英文单词',
                        border: OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: Icon(Icons.search, size: 20),
                      ),
                      onSubmitted: (v) async {
                        final word = v.trim();
                        if (word.isEmpty || isSearching) return;
                        isSearching = true;
                        setDialogState(() {});
                        final result = await _lookupEngine.lookup(word);
                        isSearching = false;
                        setDialogState(() => lookupResult = result);
                      },
                    ),
                    const SizedBox(height: 12),
                    if (isSearching)
                      const Row(
                        children: [
                          SizedBox(width: 16, height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2)),
                          SizedBox(width: 12),
                          Text('查询中...', style: TextStyle(fontSize: 13)),
                        ],
                      )
                    else if (lookupResult != null) ...[
                      if (lookupResult!.isFound)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(lookupResult!.word,
                                style: const TextStyle(
                                    fontSize: 18, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 4),
                            if (lookupResult!.localDefinitions != null &&
                                lookupResult!.localDefinitions!.isNotEmpty)
                              ...lookupResult!.localDefinitions!
                                  .map((d) => Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Text(
                                          '[${d.pos}] ${d.englishDef}',
                                          style: const TextStyle(height: 1.4),
                                        ),
                                      ))
                            else
                              Text(lookupResult!.displayText,
                                  style: const TextStyle(height: 1.4)),
                          ],
                        )
                      else
                        Row(
                          children: [
                            Icon(Icons.info_outline, size: 16,
                                color: Theme.of(ctx).colorScheme.error),
                            const SizedBox(width: 8),
                            Text('未找到该词',
                                style: TextStyle(
                                  color: Theme.of(ctx).colorScheme.error,
                                )),
                          ],
                        ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  List<String> _paragraphs(String text) {
    return text
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
  }

  // ==================== 构建 UI ====================

  @override
  Widget build(BuildContext context) {
    return _isReading ? _buildReaderPage() : _buildInputPage();
  }

  Widget _buildInputPage() {
    return Scaffold(
      appBar: AppBar(
        title: const Text('英语阅读翻译器'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: '权限设置',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const PermissionSettingsPage(),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: '查词',
            onPressed: _openWordLookup,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: TextField(
                    controller: _inputController,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                      contentPadding: EdgeInsets.all(16),
                      hintText: '在此粘贴或输入英文文本...\n\n单击单词即查，长按段落可翻译',
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pasteFromClipboard,
                    icon: const Icon(Icons.content_paste, size: 20),
                    label: const Text('粘贴'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _startReading,
                    icon: const Icon(Icons.menu_book, size: 20),
                    label: const Text('开始阅读'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 阅读页（含浮动查词卡片）
  Widget _buildReaderPage() {
    final theme = Theme.of(context);
    final paragraphs = _paragraphs(_content);

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('阅读'),
            actions: [
              // 单击查词模式开关
              IconButton(
                icon: Icon(
                  _tapToLookup ? Icons.touch_app : Icons.touch_app_outlined,
                  color: _tapToLookup ? theme.colorScheme.primary : null,
                ),
                tooltip: _tapToLookup ? '单击查词：开' : '单击查词：关',
                onPressed: () =>
                    setState(() => _tapToLookup = !_tapToLookup),
              ),
              IconButton(
                icon: const Icon(Icons.search),
                tooltip: '查词',
                onPressed: _openWordLookup,
              ),
              IconButton(
                icon: const Icon(Icons.translate),
                tooltip: '翻译全文',
                onPressed: _translateFull,
              ),
              IconButton(
                icon: const Icon(Icons.edit_note),
                tooltip: '返回编辑',
                onPressed: _backToInput,
              ),
            ],
          ),
          body: paragraphs.isEmpty
              ? const EmptyState(
                  icon: Icons.article_outlined, title: '没有可读的内容')
              : GestureDetector(
                  onLongPressStart: (details) {
                    showMenu<int>(
                      context: context,
                      position: RelativeRect.fromLTRB(
                        details.globalPosition.dx,
                        details.globalPosition.dy,
                        details.globalPosition.dx + 1,
                        details.globalPosition.dy + 1,
                      ),
                      items: [
                        const PopupMenuItem(
                          value: 3,
                          child: ListTile(
                            leading: Icon(Icons.translate),
                            title: Text('翻译全文'),
                            dense: true,
                          ),
                        ),
                      ],
                    ).then((v) {
                      if (v == 3) _translateFull();
                    });
                  },
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    padding: const EdgeInsets.only(
                      left: 16, right: 16, top: 16, bottom: 100,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children:
                          paragraphs.map((p) => _buildParagraph(p, theme)).toList(),
                    ),
                  ),
                ),
        ),

        // ====== 浮动查词卡片（始终在 widget tree 中，由父级动画控制） ======
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: !_showResultCard,
            child: SlideTransition(
              position: _cardSlideAnim,
              child: _lastResult != null
                  ? WordResultCard(
                      result: _lastResult!,
                      onAddToVocab: _addToVocabulary,
                      onDismiss: _dismissCard,
                      showCloseButton: _cardDwellTime == 0,
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ),

        // ====== 底部模式提示条 ======
        Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 8,
                bottom: MediaQuery.of(context).padding.bottom + 4,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    theme.colorScheme.surface.withValues(alpha: 0.95),
                    theme.colorScheme.surface.withValues(alpha: 0),
                  ],
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    _tapToLookup ? Icons.touch_app : Icons.lightbulb_outline,
                    size: 14,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _tapToLookup
                        ? '单击单词查词 · 长按段落翻译'
                        : '长按段落翻译',
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildParagraph(String text, ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GestureDetector(
        onLongPress: () => _showTranslation(text),
        onDoubleTap: () => _showTranslation(text),
        child: Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _tapToLookup
                ? RichText(
                    text: TextSpan(
                      children: buildWordSpans(
                        text: text,
                        onTapWord: _onWordTap,
                        baseStyle: TextStyle(
                          height: 1.8,
                          fontSize: 16,
                          letterSpacing: 0.4,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  )
                : SelectableText(
                    text,
                    style: TextStyle(
                      height: 1.8,
                      fontSize: 16,
                      letterSpacing: 0.4,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
