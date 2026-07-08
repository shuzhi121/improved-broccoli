import 'package:flutter/material.dart';

import '../../core/services/vocabulary_service.dart';
import '../../models/vocabulary_model.dart';
import '../../shared/widgets/empty_state.dart';

/// 复习页面（SM-2 间隔重复）
/// 功能：
/// 1. 展示待复习卡片（正面英文，背面释义）
/// 2. 点击翻转
/// 3. 三个按钮：忘记 / 模糊 / 记得
/// 4. 进度统计
class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  final VocabularyService _service = VocabularyService();
  List<Map<String, dynamic>> _queue = [];
  int _currentIndex = 0;
  bool _showAnswer = false;
  bool _loading = true;
  int _completedCount = 0;

  @override
  void initState() {
    super.initState();
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    setState(() => _loading = true);
    final reviews = await _service.getTodayReviews();
    if (mounted) {
      setState(() {
        _queue = reviews;
        _currentIndex = 0;
        _showAnswer = false;
        _loading = false;
        _completedCount = 0;
      });
    }
  }

  VocabularyModel? get _currentVocab {
    if (_queue.isEmpty || _currentIndex >= _queue.length) return null;
    return VocabularyModel.fromMap(_queue[_currentIndex]);
  }

  int get _currentId => _queue[_currentIndex]['id'] as int;

  Future<void> _answer(ReviewGrade grade) async {
    if (_currentIndex >= _queue.length) return;

    await _service.applyReview(_currentId, grade);
    _completedCount++;

    if (mounted) {
      setState(() {
        if (_currentIndex < _queue.length - 1) {
          _currentIndex++;
          _showAnswer = false;
        } else {
          // 全部完成
          _queue = [];
          _showAnswer = false;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('复习'),
        actions: [
          if (_queue.isNotEmpty && !_loading)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Text(
                  '$_completedCount/${_queue.length}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_queue.isEmpty) {
      return const EmptyState(
        icon: Icons.celebration_outlined,
        title: '今日复习已完成！',
        subtitle: '没有待复习的单词\n添加更多生词或明天再来',
      );
    }

    final vocab = _currentVocab;
    if (vocab == null) {
      return const EmptyState(
        icon: Icons.check_circle_outline,
        title: '全部完成！',
      );
    }

    final theme = Theme.of(context);
    final progress = _completedCount / (_queue.length);

    return Column(
      children: [
        // 进度条
        LinearProgressIndicator(
          value: progress,
          minHeight: 3,
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
        ),
        const SizedBox(height: 8),
        // 卡片区域
        Expanded(
          child: Center(
            child: GestureDetector(
              onTap: () => setState(() => _showAnswer = !_showAnswer),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _showAnswer ? _buildAnswerSide(vocab, theme) : _buildQuestionSide(vocab, theme),
              ),
            ),
          ),
        ),
        // 按钮区域
        _buildButtonBar(theme),
        const SizedBox(height: 16),
      ],
    );
  }

  /// 正面：显示单词
  Widget _buildQuestionSide(VocabularyModel vocab, ThemeData theme) {
    return Card(
      key: const ValueKey('question'),
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 240),
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lightbulb_outline,
                size: 24, color: theme.colorScheme.primary.withValues(alpha: 0.5)),
            const SizedBox(height: 20),
            Text(
              vocab.word,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                letterSpacing: 1,
              ),
              textAlign: TextAlign.center,
            ),
            if (vocab.phonetic.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                vocab.phonetic,
                style: TextStyle(
                  fontSize: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              '点击翻转',
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 背面：显示释义
  Widget _buildAnswerSide(VocabularyModel vocab, ThemeData theme) {
    return Card(
      key: const ValueKey('answer'),
      elevation: 2,
      margin: const EdgeInsets.symmetric(horizontal: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(minHeight: 240),
        padding: const EdgeInsets.all(32),
        child: SingleChildScrollView(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                vocab.word,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                vocab.definition.isNotEmpty
                    ? vocab.definition
                    : '暂无释义',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.6,
                  color: vocab.definition.isNotEmpty
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              if (vocab.contextSentence.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    vocab.contextSentence,
                    style: TextStyle(
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 评分按钮（仅翻转后显示）
  Widget _buildButtonBar(ThemeData theme) {
    if (!_showAnswer) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          // 忘记
          Expanded(
            child: _reviewButton(
              label: '忘记',
              icon: Icons.replay,
              color: Colors.red,
              onTap: () => _answer(ReviewGrade.forget),
            ),
          ),
          const SizedBox(width: 8),
          // 模糊
          Expanded(
            child: _reviewButton(
              label: '模糊',
              icon: Icons.help_outline,
              color: Colors.orange,
              onTap: () => _answer(ReviewGrade.hard),
            ),
          ),
          const SizedBox(width: 8),
          // 记得
          Expanded(
            child: _reviewButton(
              label: '记得',
              icon: Icons.check_circle_outline,
              color: Colors.green,
              onTap: () => _answer(ReviewGrade.good),
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewButton({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      height: 56,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color.withValues(alpha: 0.12),
          foregroundColor: color,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
