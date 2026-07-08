import 'package:flutter/material.dart';

import '../../core/services/chat_history_service.dart';
import '../../core/services/deepseek_api_service.dart';
import '../../models/chat_message.dart';
import '../../models/chat_session.dart';

/// AI 助手页面
/// 对标 DeepSeek 原生聊天 UI：
/// 1. 聊天气泡（用户右/深色、AI 左/浅色）
/// 2. 历史会话管理与切换
/// 3. 新建对话
/// 4. 流式输出（打字机效果）
/// 5. 全部数据 sqflite 本地存储
class AiChatPage extends StatefulWidget {
  const AiChatPage({super.key});

  @override
  State<AiChatPage> createState() => _AiChatPageState();
}

class _AiChatPageState extends State<AiChatPage> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final DeepSeekApiService _api = DeepSeekApiService.instance;
  final ChatHistoryService _history = ChatHistoryService();

  // 当前会话状态
  int? _currentSessionId;
  List<ChatMessage> _messages = [];
  bool _loading = false;

  // 流式输出
  String _streamingContent = '';
  bool _isStreaming = false;

  static const String _systemPrompt =
      '你是一个英语学习助手。你可以：\n'
      '1. 翻译中英文句子\n'
      '2. 解释英语单词的用法和语法\n'
      '3. 润色英语写作\n'
      '4. 回答英语学习相关问题\n\n'
      '请用简洁的语言回答，不要过多的寒暄。如果用户要求翻译，只输出翻译结果。';

  @override
  void initState() {
    super.initState();
    _loadOrCreateSession();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// 启动时：尝试恢复最后活跃会话，若没有则创建新会话
  Future<void> _loadOrCreateSession() async {
    final sessions = await _history.getAllSessions();
    if (sessions.isNotEmpty) {
      await _loadSession(sessions.first.id!);
    } else {
      await _newSession();
    }
  }

  /// 创建新会话
  Future<void> _newSession() async {
    final id = await _history.createSession();
    setState(() {
      _currentSessionId = id;
      _messages = [];
      _streamingContent = '';
      _isStreaming = false;
    });
  }

  /// 加载指定会话的消息
  Future<void> _loadSession(int sessionId) async {
    final messages = await _history.getMessages(sessionId);
    if (mounted) {
      setState(() {
        _currentSessionId = sessionId;
        _messages = messages;
        _streamingContent = '';
        _isStreaming = false;
      });
      _scrollToBottom();
    }
  }

  /// 显示历史会话列表底部弹窗
  void _showHistorySheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _HistorySheet(
        historyService: _history,
        currentSessionId: _currentSessionId,
        onSelectSession: (sessionId) {
          Navigator.pop(ctx);
          _loadSession(sessionId);
        },
        onNewSession: () {
          Navigator.pop(ctx);
          _newSession();
        },
        onSessionDeleted: () {
          // 如果删除的是当前会话，切到最近会话或新建
          if (_currentSessionId != null) {
            _history.getAllSessions().then((sessions) {
              if (sessions.isNotEmpty) {
                _loadSession(sessions.first.id!);
              } else {
                _newSession();
              }
            });
          }
        },
      ),
    );
  }

  /// 发送消息
  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _loading || _isStreaming) return;

    _inputCtrl.clear();

    final sessionId = _currentSessionId!;

    // 保存用户消息
    await _history.addMessage(sessionId, 'user', text);

    // 如果是第一条用户消息，自动生成标题
    final msgCount = _messages.where((m) => m.isUser).length;
    if (msgCount == 0) {
      final title = text.length > 30 ? '${text.substring(0, 30)}...' : text;
      await _history.updateSessionTitle(sessionId, title);
    }

    // 重新加载消息
    final updatedMessages = await _history.getMessages(sessionId);
    setState(() {
      _messages = updatedMessages;
      _loading = true;
      _isStreaming = true;
      _streamingContent = '';
    });
    _scrollToBottom();

    // 检查 API Key
    if (!await _api.isApiKeySet) {
      setState(() {
        _messages.add(ChatMessage(
          sessionId: sessionId,
          role: 'assistant',
          content: '请先在 ⚙ 设置页面配置 DeepSeek API Key 后再使用 AI 助手。',
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ));
        _loading = false;
        _isStreaming = false;
      });
      _scrollToBottom();
      return;
    }

    // 构建消息历史（给 API）
    final apiMessages = <Map<String, String>>[
      {'role': 'system', 'content': _systemPrompt},
      for (final msg in _messages)
        {'role': msg.role, 'content': msg.content},
    ];

    // 调用 API（流式）
    String fullReply = '';
    try {
      await _api.chatStream(
        apiMessages,
        onChunk: (chunk) {
          fullReply += chunk;
          if (mounted) {
            setState(() => _streamingContent = fullReply);
            _scrollToBottom();
          }
        },
      );
    } catch (_) {
      fullReply = '请求失败，请检查网络连接或 API Key 是否有效。';
    }

    if (mounted) {
      // 保存完整回复
      if (fullReply.isNotEmpty) {
        await _history.addMessage(sessionId, 'assistant', fullReply);
      }
      final finalMessages = await _history.getMessages(sessionId);
      setState(() {
        _messages = finalMessages;
        _loading = false;
        _isStreaming = false;
        _streamingContent = '';
      });
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // ==================== 构建 UI ====================

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.history),
          tooltip: '历史记录',
          onPressed: _showHistorySheet,
        ),
        title: const Text('AI 助手'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: '新建对话',
            onPressed: _newSession,
          ),
        ],
      ),
      body: Column(
        children: [
          // 消息列表
          Expanded(child: _buildMessageList(theme)),
          // 输入栏
          _buildInputBar(theme),
        ],
      ),
    );
  }

  Widget _buildMessageList(ThemeData theme) {
    if (_messages.isEmpty && !_isStreaming) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome, size: 48,
                color: theme.colorScheme.primary.withValues(alpha: 0.3)),
            const SizedBox(height: 12),
            Text(
              '想问什么？',
              style: TextStyle(
                fontSize: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '翻译、解释单词、润色写作...',
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      itemCount: _messages.length + (_isStreaming ? 1 : 0),
      itemBuilder: (_, i) {
        // 流式输出中的消息
        if (_isStreaming && i == _messages.length) {
          return _buildBubble(
            ChatMessage(
              sessionId: _currentSessionId ?? 0,
              role: 'assistant',
              content: _streamingContent,
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
            theme,
            isStreaming: true,
          );
        }
        return _buildBubble(_messages[i], theme);
      },
    );
  }

  /// 构建单个聊天气泡
  Widget _buildBubble(ChatMessage msg, ThemeData theme, {bool isStreaming = false}) {
    final isUser = msg.isUser;
    final isEmptyStreaming = isStreaming && msg.content.isEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // AI 头像（左侧）
          if (!isUser) ...[
            CircleAvatar(
              radius: 15,
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(Icons.auto_awesome, size: 15,
                  color: theme.colorScheme.onPrimaryContainer),
            ),
            const SizedBox(width: 10),
          ],

          // 气泡内容
          Flexible(
            child: Container(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.72,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: isUser
                    ? theme.colorScheme.primary
                    : theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(20).copyWith(
                  bottomRight: isUser ? const Radius.circular(4) : null,
                  bottomLeft: !isUser ? const Radius.circular(4) : null,
                ),
              ),
              child: isEmptyStreaming
                  ? const SizedBox(
                      width: 16, height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          msg.content +
                              (isStreaming && !isEmptyStreaming ? ' ▎' : ''),
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.6,
                            color: isUser
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                        // 流式输出中的打字指示器
                        if (isStreaming && !isEmptyStreaming)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              '正在输入...',
                              style: TextStyle(
                                fontSize: 11,
                                color: (isUser
                                        ? theme.colorScheme.onPrimary
                                        : theme.colorScheme.onSurfaceVariant)
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),

          // 用户头像（右侧）
          if (isUser) ...[
            const SizedBox(width: 10),
            CircleAvatar(
              radius: 15,
              backgroundColor: theme.colorScheme.secondaryContainer,
              child: Icon(Icons.person, size: 15,
                  color: theme.colorScheme.onSecondaryContainer),
            ),
          ],
        ],
      ),
    );
  }

  /// 底部输入栏
  Widget _buildInputBar(ThemeData theme) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 8, 8, MediaQuery.of(context).padding.bottom + 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant, width: 0.5),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _inputCtrl,
              focusNode: _focusNode,
              textInputAction: TextInputAction.send,
              maxLines: 5,
              minLines: 1,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: '输入英语问题或句子...',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest,
                contentPadding: const EdgeInsets.symmetric(
                    horizontal: 18, vertical: 12),
              ),
            ),
          ),
          const SizedBox(width: 8),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            child: IconButton.filled(
              onPressed: (_loading || _isStreaming) ? null : _send,
              icon: _loading
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded),
              style: IconButton.styleFrom(
                backgroundColor: theme.colorScheme.primary,
                foregroundColor: theme.colorScheme.onPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 历史会话列表底部弹窗
class _HistorySheet extends StatefulWidget {
  final ChatHistoryService historyService;
  final int? currentSessionId;
  final void Function(int sessionId) onSelectSession;
  final VoidCallback onNewSession;
  final VoidCallback onSessionDeleted;

  const _HistorySheet({
    required this.historyService,
    this.currentSessionId,
    required this.onSelectSession,
    required this.onNewSession,
    required this.onSessionDeleted,
  });

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  List<ChatSession> _sessions = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sessions = await widget.historyService.getAllSessions();
    if (mounted) {
      setState(() {
        _sessions = sessions;
        _loading = false;
      });
    }
  }

  Future<void> _delete(int id) async {
    await widget.historyService.deleteSession(id);
    widget.onSessionDeleted();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 顶部拖拽条
          Container(
            margin: const EdgeInsets.only(top: 8, bottom: 8),
            width: 36, height: 4,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          // 标题 + 新建按钮
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              children: [
                Text('历史记录',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    )),
                const Spacer(),
                TextButton.icon(
                  onPressed: () {
                    widget.onNewSession();
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新建'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // 列表
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: CircularProgressIndicator(),
            )
          else if (_sessions.isEmpty)
            Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                children: [
                  Icon(Icons.history, size: 40,
                      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3)),
                  const SizedBox(height: 8),
                  Text('暂无对话记录',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      )),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.5,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: _sessions.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 20, endIndent: 20),
                itemBuilder: (_, i) {
                  final session = _sessions[i];
                  final isCurrent = session.id == widget.currentSessionId;
                  return ListTile(
                    selected: isCurrent,
                    selectedTileColor:
                        theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
                    leading: CircleAvatar(
                      radius: 18,
                      backgroundColor: isCurrent
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      child: Icon(
                        Icons.chat_bubble_outline,
                        size: 16,
                        color: isCurrent
                            ? theme.colorScheme.onPrimary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    title: Text(
                      session.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: isCurrent ? FontWeight.w600 : null,
                      ),
                    ),
                    subtitle: Text(
                      session.formattedDate,
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    trailing: IconButton(
                      icon: Icon(Icons.delete_outline, size: 18,
                          color: theme.colorScheme.error),
                      onPressed: () => _delete(session.id!),
                    ),
                    onTap: () => widget.onSelectSession(session.id!),
                  );
                },
              ),
            ),
          SizedBox(height: MediaQuery.of(context).padding.bottom + 8),
        ],
      ),
    );
  }
}
