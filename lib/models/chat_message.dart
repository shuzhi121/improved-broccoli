/// 聊天消息模型
class ChatMessage {
  final int? id;
  final int sessionId;
  final String role; // 'user' | 'assistant' | 'system'
  final String content;
  final int createdAt;

  const ChatMessage({
    this.id,
    required this.sessionId,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'session_id': sessionId,
    'role': role,
    'content': content,
    'created_at': createdAt,
  };

  factory ChatMessage.fromMap(Map<String, dynamic> map) => ChatMessage(
    id: map['id'] as int?,
    sessionId: map['session_id'] as int,
    role: map['role'] as String,
    content: map['content'] as String,
    createdAt: map['created_at'] as int,
  );

  bool get isUser => role == 'user';
  bool get isAssistant => role == 'assistant';
}
