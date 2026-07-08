"""
精简全量 ECDICT 数据库：只保留需要的字段 + 压缩体积
从 stardict.db（~812MB）创建精简版 ecdict.db（预计 150-200MB）
"""
import sqlite3, os

SRC = 'assets/dictionaries/stardict.db'
DST = 'assets/dictionaries/ecdict.db'

if not os.path.exists(SRC):
    # 尝试从 zip 解压
    import zipfile
    zip_path = 'ecdict-sqlite-28.zip'
    if os.path.exists(zip_path):
        print(f'从 {zip_path} 解压...')
        with zipfile.ZipFile(zip_path) as z:
            for name in z.namelist():
                if name.endswith('.db'):
                    z.extract(name, 'assets/dictionaries/')
                    extracted = os.path.join('assets/dictionaries', os.path.basename(name))
                    if extracted != SRC:
                        os.rename(extracted, SRC)
                    break
    else:
        print(f'源文件不存在: {SRC}')
        exit(1)

print(f'连接全量词库: {SRC}')
src_size = os.path.getsize(SRC) / 1024 / 1024
print(f'文件大小: {src_size:.0f} MB')

src = sqlite3.connect(SRC)
src.row_factory = sqlite3.Row
cur = src.cursor()

# 检查总行数
cur.execute('SELECT COUNT(*) FROM stardict')
total = cur.fetchone()[0]
print(f'总词条: {total}')

if os.path.exists(DST):
    os.remove(DST)

dst = sqlite3.connect(DST)
dst.execute('''
    CREATE TABLE dictionary (
        word TEXT NOT NULL,
        phonetic TEXT DEFAULT '',
        definition TEXT DEFAULT '',
        translation TEXT DEFAULT '',
        pos TEXT DEFAULT '',
        PRIMARY KEY (word)
    )
''')
dst.execute('CREATE INDEX idx_word ON dictionary(word)')

BATCH = 50000
offset = 0
inserted = 0

while True:
    cur.execute(
        'SELECT word, phonetic, definition, translation, pos FROM stardict LIMIT ? OFFSET ?',
        (BATCH, offset)
    )
    rows = cur.fetchall()
    if not rows:
        break

    batch_data = []
    for r in rows:
        word = (r['word'] or '').strip().lower()
        if not word or len(word) > 128:
            continue
        batch_data.append((
            word,
            (r['phonetic'] or '').strip(),
            (r['definition'] or '').strip(),
            (r['translation'] or '').strip(),
            (r['pos'] or '').strip(),
        ))

    dst.executemany(
        'INSERT OR IGNORE INTO dictionary (word, phonetic, definition, translation, pos) VALUES (?, ?, ?, ?, ?)',
        batch_data
    )
    dst.commit()

    offset += BATCH
    inserted += len(batch_data)
    print(f'  进度: {inserted}/{total} ({100 * offset // total}%)')

# 最终统计
cu = dst.cursor()
cu.execute('SELECT COUNT(*) FROM dictionary')
final_count = cu.fetchone()[0]
final_size = os.path.getsize(DST) / 1024 / 1024

src.close()
dst.close()

print(f'\n✅ 完成！')
print(f'   总行数: {final_count}')
print(f'   文件大小: {final_size:.0f} MB')
print(f'   压缩比: {100 * final_size / src_size:.0f}%')
