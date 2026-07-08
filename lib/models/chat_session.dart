/// 聊天会话模型
class ChatSession {
  final int? id;
  final String title;
  final int createdAt;
  final int updatedAt;

  const ChatSession({
    this.id,
    this.title = '新对话',
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'title': title,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };

  factory ChatSession.fromMap(Map<String, dynamic> map) => ChatSession(
    id: map['id'] as int?,
    title: (map['title'] as String?) ?? '新对话',
    createdAt: map['created_at'] as int,
    updatedAt: map['updated_at'] as int,
  );

  /// 格式化的创建时间（月/日 时:分）
  String get formattedDate {
    final dt = DateTime.fromMillisecondsSinceEpoch(createdAt);
    return '${dt.month}/${dt.day} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }
}
