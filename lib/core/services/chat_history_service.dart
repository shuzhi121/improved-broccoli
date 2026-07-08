import '../database/database_helper.dart';
import '../database/tables.dart';
import '../../models/chat_session.dart';
import '../../models/chat_message.dart';

/// 聊天历史记录服务
/// 负责 AI 助手对话的本地持久化（sqflite）
class ChatHistoryService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  // ==================== 会话管理 ====================

  /// 创建新会话，返回会话 id
  Future<int> createSession({String title = '新对话'}) async {
    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;
    return await db.insert(TableNames.chatSessions, {
      'title': title,
      'created_at': now,
      'updated_at': now,
    });
  }

  /// 获取所有会话（按更新时间倒序）
  Future<List<ChatSession>> getAllSessions() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.chatSessions,
      orderBy: 'updated_at DESC',
    );
    return rows.map((r) => ChatSession.fromMap(r)).toList();
  }

  /// 获取会话详情
  Future<ChatSession?> getSession(int id) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.chatSessions,
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return ChatSession.fromMap(rows.first);
  }

  /// 更新会话标题（取第一条用户消息的前 30 字）
  Future<void> updateSessionTitle(int sessionId, String title) async {
    final db = await _dbHelper.database;
    await db.update(
      TableNames.chatSessions,
      {
        'title': title,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  /// 更新会话时间戳
  Future<void> touchSession(int sessionId) async {
    final db = await _dbHelper.database;
    await db.update(
      TableNames.chatSessions,
      {'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [sessionId],
    );
  }

  /// 删除会话及其所有消息（级联）
  Future<void> deleteSession(int id) async {
    final db = await _dbHelper.database;
    // 先删消息，再删会话
    await db.delete(
      TableNames.chatMessages,
      where: 'session_id = ?',
      whereArgs: [id],
    );
    await db.delete(
      TableNames.chatSessions,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== 消息管理 ====================

  /// 添加消息到指定会话
  Future<int> addMessage(int sessionId, String role, String content) async {
    final db = await _dbHelper.database;
    final now = DateTime.now().millisecondsSinceEpoch;

    final id = await db.insert(TableNames.chatMessages, {
      'session_id': sessionId,
      'role': role,
      'content': content,
      'created_at': now,
    });

    // 更新会话时间戳
    await touchSession(sessionId);

    return id;
  }

  /// 获取会话的所有消息（按时间正序）
  Future<List<ChatMessage>> getMessages(int sessionId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.chatMessages,
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'created_at ASC',
    );
    return rows.map((r) => ChatMessage.fromMap(r)).toList();
  }

  /// 获取最近一条用户消息（用于生成会话标题）
  Future<ChatMessage?> getFirstUserMessage(int sessionId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      TableNames.chatMessages,
      where: 'session_id = ? AND role = ?',
      whereArgs: [sessionId, 'user'],
      orderBy: 'created_at ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ChatMessage.fromMap(rows.first);
  }
}
