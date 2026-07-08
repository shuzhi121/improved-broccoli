import 'package:flutter/material.dart';

import '../../core/services/vocabulary_service.dart';
import '../../models/vocabulary_model.dart';
import '../../shared/widgets/empty_state.dart';

/// 生词本页面
/// 功能：
/// 1. 多分组/多生词本支持（顶部标签切换）
/// 2. 生词列表（按时间倒序）
/// 3. 搜索
/// 4. 左滑删除
/// 5. 移动分组
class VocabularyPage extends StatefulWidget {
  const VocabularyPage({super.key});

  @override
  State<VocabularyPage> createState() => VocabularyPageState();
}

class VocabularyPageState extends State<VocabularyPage> {
  final VocabularyService _service = VocabularyService();
  final TextEditingController _searchCtrl = TextEditingController();

  List<VocabularyModel> _items = [];
  List<GroupCount> _groups = [];
  String _currentGroup = '全部';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 公开方法：外部可触发刷新（由 MainShell 调用）
  void refresh() => _load();

  Future<void> _load({String? query}) async {
    setState(() => _loading = true);

    // 加载分组
    _groups = await _service.getAllGroups();
    // 确保当前分组仍然有效
    if (_currentGroup != '全部' && !_groups.any((g) => g.group == _currentGroup)) {
      _currentGroup = '全部';
    }

    // 加载单词
    final items = _currentGroup == '全部'
        ? (query != null && query.isNotEmpty
            ? await _service.searchVocabulary(query)
            : await _service.getAllVocabulary())
        : (query != null && query.isNotEmpty
            ? await _service.searchVocabulary(query, group: _currentGroup)
            : await _service.getVocabularyByGroup(_currentGroup));

    if (mounted) {
      setState(() {
        _items = items;
        _loading = false;
      });
    }
  }

  void _onSearch(String value) => _load(query: value);

  void _switchGroup(String group) {
    setState(() => _currentGroup = group);
    _load(query: _searchCtrl.text.isNotEmpty ? _searchCtrl.text : null);
  }

  Future<void> _delete(int id) async {
    await _service.deleteVocabulary(id);
    _load(query: _searchCtrl.text.isNotEmpty ? _searchCtrl.text : null);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已删除'),
          duration: Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _showMoveGroup(VocabularyModel item) async {
    final allGroups = _groups.map((g) => g.group).toSet().toList()..sort();
    final controller = TextEditingController();
    final newGroup = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移动分组'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...allGroups.where((g) => g != item.group).map((g) => ListTile(
              title: Text(g),
              leading: const Icon(Icons.folder_outlined),
              dense: true,
              onTap: () => Navigator.pop(ctx, g),
            )),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                hintText: '新建分组...',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
        ],
      ),
    );

    if (newGroup != null && newGroup.isNotEmpty) {
      await _service.moveToGroup(item.id!, newGroup);
      _load(query: _searchCtrl.text.isNotEmpty ? _searchCtrl.text : null);
    }
  }

  void _showDetail(VocabularyModel item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _DetailSheet(
        item: item,
        service: _service,
        onGroupChanged: () => _load(),
      ),
    ).then((_) => _load(query: _searchCtrl.text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('生词本')),
      body: Column(
        children: [
          // 分组标签栏
          _buildGroupBar(),
          // 搜索栏
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearch,
              decoration: InputDecoration(
                hintText: '搜索生词...',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
          // 列表
          Expanded(child: _buildList()),
        ],
      ),
    );
  }

  Widget _buildGroupBar() {
    if (_groups.isEmpty && _loading) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: 12),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _buildGroupChip('全部', null, theme),
          ..._groups.map((g) => _buildGroupChip(g.group, g.count, theme)),
        ],
      ),
    );
  }

  Widget _buildGroupChip(String label, int? count, ThemeData theme) {
    final selected = _currentGroup == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (count != null) ...[
              const SizedBox(width: 4),
              Text('$count',
                  style: TextStyle(fontSize: 11, color: theme.colorScheme.onSurfaceVariant)),
            ],
          ],
        ),
        selected: selected,
        onSelected: (_) => _switchGroup(label),
      ),
    );
  }

  Widget _buildList() {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_items.isEmpty) {
      final msg = _currentGroup == '全部'
          ? '生词本为空\n阅读时点击"加入生词本"即可开始积累词汇'
          : '$_currentGroup 分组下没有生词';
      return EmptyState(
        icon: Icons.bookmark_border,
        title: _currentGroup == '全部' ? '生词本为空' : '空分组',
        subtitle: msg,
      );
    }

    final theme = Theme.of(context);
    return RefreshIndicator(
      onRefresh: () => _load(query: _searchCtrl.text),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: _items.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
        itemBuilder: (context, index) {
          final item = _items[index];
          return Dismissible(
            key: ValueKey(item.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              color: theme.colorScheme.error,
              child: Icon(Icons.delete_outline, color: theme.colorScheme.onError),
            ),
            confirmDismiss: (_) async {
              return await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('删除'),
                  content: Text('确定删除"${item.word}"？'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('删除'),
                    ),
                  ],
                ),
              );
            },
            onDismissed: (_) => _delete(item.id!),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                child: Text(
                  item.word[0].toUpperCase(),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              title: Text(
                item.word,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Row(
                children: [
                  if (item.group != '默认')
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      margin: const EdgeInsets.only(right: 4),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        item.group,
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                  Text(
                    item.phonetic.isNotEmpty ? item.phonetic : item.sourceLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.drive_file_move_outlined, size: 18),
                    tooltip: '移动分组',
                    onPressed: () => _showMoveGroup(item),
                  ),
                  Text(
                    _formatDate(item.createdAt),
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
              onTap: () => _showDetail(item),
            ),
          );
        },
      ),
    );
  }

  String _formatDate(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${dt.month}/${dt.day}';
  }
}

/// 生词详情面板（含移动分组功能）
class _DetailSheet extends StatelessWidget {
  final VocabularyModel item;
  final VocabularyService service;
  final VoidCallback? onGroupChanged;

  const _DetailSheet({
    required this.item,
    required this.service,
    this.onGroupChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.3,
        maxChildSize: 0.8,
        expand: false,
        builder: (_, scrollCtrl) {
          return Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 8, bottom: 12),
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.word,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.group,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      item.sourceLabel,
                      style: TextStyle(
                        fontSize: 12, color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.phonetic.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Row(
                    children: [
                      Text(
                        item.phonetic,
                        style: TextStyle(
                          fontStyle: FontStyle.italic,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              if (item.contextSentence.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                  child: Card(
                    elevation: 0,
                    color: theme.colorScheme.surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('上下文',
                              style: TextStyle(
                                fontSize: 11,
                                color: theme.colorScheme.onSurfaceVariant,
                              )),
                          const SizedBox(height: 4),
                          Text(
                            item.contextSentence,
                            style: const TextStyle(fontStyle: FontStyle.italic, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (item.definition.isNotEmpty) ...[
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('释义快照',
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            )),
                        const SizedBox(height: 6),
                        Text(
                          item.definition,
                          style: const TextStyle(height: 1.6, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (item.definition.isEmpty && item.contextSentence.isEmpty)
                Expanded(
                  child: Center(
                    child: Text(
                      '暂无详细数据',
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
