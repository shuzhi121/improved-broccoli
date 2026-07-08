"""
一键过滤：从 812MB 全量 ECDICT 库中提取 top 5000 核心词
输出精简版 SQLite 词库 assets/dictionaries/ecdict_top5000.db（约 1-2MB）
"""
import sqlite3
import os

SRC = 'assets/dictionaries/stardict.db'
DST = 'assets/dictionaries/ecdict.db'

if not os.path.exists(SRC):
    print(f'源文件不存在: {SRC}')
    exit(1)

print(f'连接源库: {SRC}')
src = sqlite3.connect(SRC)
src.row_factory = sqlite3.Row
cur = src.cursor()

# 策略：collins >= 3 OR oxford = 1, 按 frq(词频)排序取前 5000
# 这样既包含所有 Oxford 3000 核心词，又用 Collins 和 BNC 排序填充到 5000
SQL = '''
    SELECT word, phonetic, definition, translation, pos, collins, oxford, bnc, frq
    FROM stardict
    WHERE collins >= 3 OR oxford = 1
    ORDER BY
        CASE WHEN collins IS NULL THEN 0 ELSE collins END DESC,
        CASE WHEN oxford = 1 THEN 1 ELSE 0 END DESC,
        CASE WHEN bnc IS NULL THEN 999999 ELSE bnc END ASC
    LIMIT 5000
'''

print('执行过滤查询（取 top 5000 词）...')
cur.execute(SQL)
rows = cur.fetchall()
print(f'查询到 {len(rows)} 条')

# ====== 创建目标数据库 ======
if os.path.exists(DST):
    os.remove(DST)

dst = sqlite3.connect(DST)
dst.execute('''
    CREATE TABLE IF NOT EXISTS dictionary (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        word TEXT NOT NULL,
        pos TEXT DEFAULT '',
        phonetic TEXT DEFAULT '',
        english_def TEXT DEFAULT '',
        chinese_def TEXT DEFAULT '',
        examples TEXT DEFAULT '[]'
    )
''')
dst.execute('CREATE INDEX IF NOT EXISTS idx_dict_word ON dictionary(word)')

# 批量插入（使用事务）
count = 0
batch = []
for row in rows:
    word = (row['word'] or '').strip().lower()
    if not word:
        continue
    # 跳过过长的词
    if len(word) > 64:
        continue
    # 跳过含空格的短语（我们只需要单个单词）
    if ' ' in word:
        continue

    # 标准化词性：ECDICT 使用 a/ad/n/v 等缩写
    pos = (row['pos'] or '').strip()
    pos_map = {
        'a': 'adj.', 'ad': 'adv.', 'n': 'n.', 'v': 'v.',
        'prep': 'prep.', 'pron': 'pron.', 'conj': 'conj.',
        'interj': 'interj.', 'art': 'art.', 'num': 'num.',
        'vi': 'v.', 'vt': 'v.', 'aux': 'v.', 'modal': 'v.',
    }
    if pos.lower() in pos_map:
        pos = pos_map[pos.lower()]
    elif pos and not pos.endswith('.'):
        pos = pos + '.'

    batch.append((
        word,
        pos,
        (row['phonetic'] or '').strip(),
        (row['definition'] or '').strip(),
        (row['translation'] or '').strip(),
        '[]',  # empty examples
    ))
    count += 1

print(f'准备插入 {count} 条...')
dst.executemany(
    'INSERT OR IGNORE INTO dictionary (word, pos, phonetic, english_def, chinese_def, examples) VALUES (?, ?, ?, ?, ?, ?)',
    batch
)
dst.commit()

# 验证
cur2 = dst.cursor()
cur2.execute('SELECT COUNT(*) FROM dictionary')
total = cur2.fetchone()[0]
print(f'最终入库: {total} 条')

# 显示样本
cur2.execute('SELECT word, pos, chinese_def FROM dictionary LIMIT 10')
print('\n样本:')
for r in cur2.fetchall():
    print(f'  {r[0]} ({r[1]}) - {r[2][:30] if r[2] else ""}')

dst.close()
src.close()

# 文件大小
size_mb = os.path.getsize(DST) / 1024 / 1024
print(f'\n输出文件: {DST} ({size_mb:.1f} MB)')
print('完成！')
