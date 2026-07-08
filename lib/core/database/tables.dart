/// 数据库表名和 SQL 定义常量
/// 遵循方案大纲中的四张表设计
class TableNames {
  static const String dictionary = 'dictionary';
  static const String cacheEntries = 'cache_entries';
  static const String vocabulary = 'vocabulary';
  static const String reviewSchedule = 'review_schedule';
  static const String chatSessions = 'chat_sessions';
  static const String chatMessages = 'chat_messages';
}

class TableSQL {
  // ---- 词库表（WordNet 或 Stardict 兼容格式） ----
  // word: 单词（主键）
  // phonetic: 音标（如 /ˈɛksəmpəl/）
  // pos: 词性（n. / v. / adj. / adv. / prep. 等）
  // english_def: 英文释义
  // chinese_def: 中文释义
  // examples: 例句（JSON 数组字符串）
  static const String createDictionary = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.dictionary} (
      word TEXT NOT NULL,
      pos TEXT NOT NULL,
      phonetic TEXT DEFAULT '',
      english_def TEXT NOT NULL,
      chinese_def TEXT DEFAULT '',
      examples TEXT DEFAULT '[]',
      PRIMARY KEY (word, pos)
    )
  ''';

  // ---- API 缓存表（避免重复请求） ----
  // word: 查询的单词
  // raw_response: DeepSeek API 原始返回
  // source: 'api' | 'local'
  // created_at: 缓存时间戳（毫秒）
  static const String createCacheEntries = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.cacheEntries} (
      word TEXT PRIMARY KEY,
      raw_response TEXT NOT NULL,
      source TEXT NOT NULL DEFAULT 'api',
      created_at INTEGER NOT NULL
    )
  ''';

  // ---- 生词本表 ----
  // id: 自增主键
  // word: 单词（唯一）
  // phonetic: 音标快照
  // definition: 释义快照（JSON，包含英文和中文释义）
  // context_sentence: 保存时的上下文句子
  // source: 来源（'reader' / 'clipboard' / 'manual'）
  // created_at: 添加时间戳（毫秒）
  static const String createVocabulary = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.vocabulary} (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      word TEXT NOT NULL UNIQUE,
      phonetic TEXT DEFAULT '',
      definition TEXT DEFAULT '',
      context_sentence TEXT DEFAULT '',
      source TEXT DEFAULT 'manual',
      "group" TEXT DEFAULT '默认',
      created_at INTEGER NOT NULL
    )
  ''';

  // ---- 复习计划表（SM-2 算法） ----
  // word_id: 关联 vocabulary.id
  // easiness_factor: 轻松因子（SM-2，默认 2.5）
  // interval_days: 当前间隔天数
  // repetitions: 连续正确次数
  // next_review_date: 下次复习日期（毫秒时间戳）
  // last_review_date: 上次复习日期（毫秒时间戳）
  static const String createReviewSchedule = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.reviewSchedule} (
      word_id INTEGER PRIMARY KEY,
      easiness_factor REAL NOT NULL DEFAULT 2.5,
      interval_days INTEGER NOT NULL DEFAULT 0,
      repetitions INTEGER NOT NULL DEFAULT 0,
      next_review_date INTEGER NOT NULL DEFAULT 0,
      last_review_date INTEGER NOT NULL DEFAULT 0,
      FOREIGN KEY (word_id) REFERENCES ${TableNames.vocabulary} (id) ON DELETE CASCADE
    )
  ''';

  // ---- 辅助索引 ----
  static const String createIndexVocabularyWord = '''
    CREATE INDEX IF NOT EXISTS idx_vocabulary_word
    ON ${TableNames.vocabulary} (word)
  ''';

  static const String createIndexReviewDate = '''
    CREATE INDEX IF NOT EXISTS idx_review_next_date
    ON ${TableNames.reviewSchedule} (next_review_date)
  ''';

  static const String createIndexCacheTime = '''
    CREATE INDEX IF NOT EXISTS idx_cache_created
    ON ${TableNames.cacheEntries} (created_at)
  ''';

  // ---- 聊天会话表（AI 助手历史对话） ----
  // id: 自增主键
  // title: 会话标题（取第一条用户消息的前 30 字）
  // created_at: 创建时间戳（毫秒）
  // updated_at: 最后更新时间戳（毫秒）
  static const String createChatSessions = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.chatSessions} (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT DEFAULT '新对话',
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''';

  // ---- 聊天消息表 ----
  // id: 自增主键
  // session_id: 关联 chat_sessions.id
  // role: 'user' | 'assistant' | 'system'
  // content: 消息内容
  // created_at: 发送时间戳（毫秒）
  static const String createChatMessages = '''
    CREATE TABLE IF NOT EXISTS ${TableNames.chatMessages} (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL,
      role TEXT NOT NULL,
      content TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      FOREIGN KEY (session_id) REFERENCES ${TableNames.chatSessions} (id) ON DELETE CASCADE
    )
  ''';

  // ---- 聊天相关索引 ----
  static const String createIndexChatSessionTime = '''
    CREATE INDEX IF NOT EXISTS idx_chat_session_time
    ON ${TableNames.chatSessions} (updated_at DESC)
  ''';

  static const String createIndexChatMessageSession = '''
    CREATE INDEX IF NOT EXISTS idx_chat_message_session
    ON ${TableNames.chatMessages} (session_id, created_at ASC)
  ''';
}
