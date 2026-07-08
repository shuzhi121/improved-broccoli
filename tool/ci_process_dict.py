import sqlite3, os, sys

SRC = 'assets/dictionaries/stardict.db'
DST = 'assets/dictionaries/ecdict.db'

# 删除已有的 mini 开发版词库
if os.path.exists(DST):
    os.remove(DST)
    print(f"已删除旧词库 {DST}")

src = sqlite3.connect(SRC)
cur = src.cursor()
cur.execute('SELECT word, phonetic, definition, translation, pos FROM stardict')

dst = sqlite3.connect(DST)
dst.execute(
    'CREATE TABLE dictionary ('
    'word TEXT PRIMARY KEY, phonetic TEXT DEFAULT "",'
    'definition TEXT DEFAULT "", translation TEXT DEFAULT "", pos TEXT DEFAULT ""'
    ')'
)

batch = []
for row in cur:
    w = (row[0] or '').strip().lower()
    if not w or len(w) > 128:
        continue
    batch.append((
        w, (row[1] or '').strip(),
        (row[2] or '').strip(),
        (row[3] or '').strip(),
        (row[4] or '').strip(),
    ))
    if len(batch) >= 50000:
        dst.executemany(
            'INSERT OR IGNORE INTO dictionary VALUES (?,?,?,?,?)', batch
        )
        dst.commit()
        batch = []

dst.executemany(
    'INSERT OR IGNORE INTO dictionary VALUES (?,?,?,?,?)', batch
)
dst.commit()

c = dst.cursor()
c.execute('SELECT COUNT(*) FROM dictionary')
count = c.fetchone()[0]
size_mb = os.path.getsize(DST) // 1024 // 1024
print(f"Done: {count} words, {size_mb} MB")

src.close()
dst.close()
os.remove(SRC)
