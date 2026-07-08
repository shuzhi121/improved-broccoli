"""
从 ECDICT 精简库提取前 N 个高频词
用法: python tool/build_dict.py [词条数] [输出路径]

默认生成 350000 词，覆盖 Collins + Oxford + BNC 高频
"""
import sqlite3, os, sys, gzip

COUNT = int(sys.argv[1]) if len(sys.argv) > 1 else 350000
OUTPUT = sys.argv[2] if len(sys.argv) > 2 else 'assets/dictionaries/ecdict.db'

# 检查是否有精简版的原始数据
RAW_DB = 'assets/dictionaries/ecdict_raw.db'
SRC_ZIP = 'ecdict-sqlite-28.zip'

if os.path.exists(RAW_DB):
    print(f'使用已有精简原始库: {RAW_DB}')
    SRC = RAW_DB
elif os.path.exists('assets/dictionaries/stardict.db'):
    SRC = 'assets/dictionaries/stardict.db'
    print(f'使用全量库: {SRC}')
else:
    # 尝试从 zip 解压
    import zipfile
    if os.path.exists(SRC_ZIP):
        print(f'从 {SRC_ZIP} 解压...')
        with zipfile.ZipFile(SRC_ZIP) as z:
            for name in z.namelist():
                if name.endswith('.db'):
                    z.extract(name, 'assets/dictionaries/')
                    extracted = os.path.join('assets/dictionaries', os.path.basename(name))
                    SRC = extracted
                    break
    else:
        print(f'错误：未找到词库源文件')
        print(f'请先下载并解压: https://github.com/skywind3000/ECDICT/releases/tag/1.0.28')
        print(f'或运行: python tool/compact_dict.py')
        exit(1)

print(f'连接源库: {SRC}')
src_size = os.path.getsize(SRC) / 1024 / 1024
print(f'源文件: {src_size:.0f} MB')

src = sqlite3.connect(SRC)
cur = src.cursor()

# 检查源表结构
tables = cur.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
table_name = tables[0][0]
print(f'源表: {table_name}')

# 检查可用字段
cols = [c[1] for c in cur.execute(f'PRAGMA table_info({table_name})').fetchall()]
print(f'字段: {cols}')

# 根据不同表结构构建查询
if 'stardict' in cols or table_name == 'stardict':
    # 原始 ECDICT 表：按频率排序
    query = f'''
        SELECT word, phonetic, definition, translation, pos
        FROM {table_name}
        WHERE word NOT LIKE '% %' AND word GLOB '[a-zA-Z]*'
        ORDER BY
            CASE WHEN collins IS NULL THEN 0 ELSE collins END DESC,
            CASE WHEN oxford = 1 THEN 1 ELSE 0 END DESC,
            CASE WHEN bnc IS NULL THEN 999999 ELSE bnc END ASC
        LIMIT {COUNT}
    '''
else:
    # 已精简的表，直接取
    query = f'SELECT word, phonetic, definition, translation, pos FROM {table_name} LIMIT {COUNT}'

print('执行查询...')
cur.execute(query)
rows = cur.fetchall()
print(f'查询到 {len(rows)} 条')

# 创建目标库
if os.path.exists(OUTPUT):
    os.remove(OUTPUT)

dst = sqlite3.connect(OUTPUT)
dst.execute('''CREATE TABLE dictionary (
    word TEXT PRIMARY KEY,
    phonetic TEXT DEFAULT '',
    definition TEXT DEFAULT '',
    translation TEXT DEFAULT '',
    pos TEXT DEFAULT ''
)''')

batch = []
inserted = 0
for row in rows:
    w = (row[0] or '').strip().lower()
    if not w or len(w) > 64:
        continue
    # 跳过含空格的短语
    if ' ' in w:
        continue
    # 跳过纯数字
    if w.isdigit():
        continue
    batch.append((
        w,
        (row[1] or '').strip(),
        (row[2] or '').strip(),
        (row[3] or '').strip(),
        (row[4] or '').strip(),
    ))
    if len(batch) >= 50000:
        dst.executemany('INSERT OR IGNORE INTO dictionary VALUES (?,?,?,?,?)', batch)
        dst.commit()
        inserted += len(batch)
        batch = []

if batch:
    dst.executemany('INSERT OR IGNORE INTO dictionary VALUES (?,?,?,?,?)', batch)
    dst.commit()
    inserted += len(batch)

# 统计
c = dst.cursor()
c.execute('SELECT COUNT(*) FROM dictionary')
final_count = c.fetchone()[0]
final_size = os.path.getsize(OUTPUT) / 1024 / 1024

src.close()
dst.close()

print(f'\n生成完成！')
print(f'  请求: {COUNT} 词')
print(f'  入库: {final_count} 词')
print(f'  文件: {OUTPUT} ({final_size:.1f} MB)')

# gzip 压缩
gzip_path = OUTPUT + '.gz'
with open(OUTPUT, 'rb') as fin:
    with gzip.open(gzip_path, 'wb', compresslevel=9) as fout:
        fout.write(fin.read())
gz_size = os.path.getsize(gzip_path) / 1024 / 1024
print(f'  gzip: {gzip_path} ({gz_size:.1f} MB)')
