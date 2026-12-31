"""Dựng assets/dict/zhvi.tsv.gz từ CVDICT (CC BY-SA 4.0), hanviet-pinyin-wordlist (MIT) và curated.txt."""
import re, csv, ast, gzip, sys, collections
src, out = sys.argv[1], sys.argv[2]
hv = {}
star = {}
for r in csv.DictReader(open(f'{src}/hanviet-pinyin-wordlist/hanviet.csv', encoding='utf8')):
    v = ast.literal_eval(r['hanviet'])
    if not v: continue
    if r['pinyin'] == '*': star[r['char']] = v[0]
    else: hv[(r['char'], r['pinyin'].lower())] = v[0]
anyhv = {}
for (c, p), v in hv.items(): anyhv.setdefault(c, v)
anyhv.update(star)

def read(c, p):
    p = p.lower().replace('u:', 'v')
    for q in (p, p.replace('v', 'u:'), p.replace('v', 'ü')):
        if (c, q) in hv: return hv[(c, q)]
    b = p[:-1]
    if c in star: return star[c]
    for t in '12345':
        if (c, b + t) in hv: return hv[(c, b + t)]
    return anyhv.get(c)

rows = []
t2s = {}
s1 = collections.defaultdict(collections.Counter)
corpus = collections.Counter()
for line in open(f'{src}/CVDICT/CVDICT.u8', encoding='utf8'):
    if line[0] == '#': continue
    m = re.match(r'(\S+) (\S+) \[([^\]]+)\] /(.*)/', line)
    if not m: continue
    t, s, py, g = m.groups()
    if not re.fullmatch(r'[\u3400-\u9fff]+', s): continue
    py = py.split()
    if len(py) != len(t) or len(s) != len(t): continue
    for a, b in zip(t, s):
        t2s.setdefault(a, collections.Counter())[b] += 1
    r = [read(a, p) for a, p in zip(t, py)]
    for b, x in zip(s, r):
        if x: s1[b][x] += 1
    gl = [x.strip() for x in g.split('/')]
    rows.append((s, ' '.join(r) if all(r) else None, py, gl))
    for x in gl:
        w = re.findall(r'\w+', x.lower())
        for n in (2, 3, 4):
            for i in range(len(w) - n + 1): corpus[' '.join(w[i:i + n])] += 1

SKIP = re.compile(r'(LT:|họ |biến thể|xem |cách viết|cũng (đọc|viết)|viết tắt|\(cũ\)|dạng |dùng (trong|để)|được dùng|phát âm|phiên âm|trợ từ|hậu tố|tiền tố|loại từ|lượng từ|bộ thủ|đơn vị|một phần tư|tên )', re.I)
def clean(gl):
    for x in gl:
        if SKIP.match(x): continue
        x = re.sub(r'\[[^\]]*\]', '', x)
        x = re.sub(r'\([^)]*\)', '', x)
        x = re.split(r'[;,:]', x)[0].strip(' ~.?!')
        x = re.sub(r'^(một cách|sự|việc) (?=\S)', '', x)
        if not x or re.search(r'[\u3400-\u9fff()]', x) or SKIP.match(x): continue
        if len(x.split()) <= 5 and len(x) <= 32: return x

# Tần suất và từ loại từ jieba (MIT), để tách từ đúng chỗ.
freq, pos = {}, {}
for l in open(f'{src}/jieba/jieba-0.42.1/jieba/dict.txt', encoding='utf8'):
    w, n, t = l.split()
    freq[w], pos[w] = int(n), t
TOTAL = sum(freq.values())

cur = {}
for l in open('curated.txt', encoding='utf8'):
    l = l.strip()
    if l and l[0] != '#':
        k, v = l.split('=', 1); cur[k] = v

NUM = set('零〇一二两三四五六七八九十百千万亿')
best = {}
for s, h, py, gl in rows:
    if s in cur or set(s) <= NUM: continue
    proper = py[0][:1].isupper()
    g = clean(gl)
    if proper: v = ' '.join(w.capitalize() for w in h.split()) if h else g
    elif len(s) == 1: v = g or h
    elif h and corpus[h] >= 2: v = h   # đã là từ Hán Việt quen dùng
    else: v = g or h
    if not v: continue
    rank = (proper, any(x.startswith(('biến thể', 'họ ')) for x in gl))
    if s not in best or rank < best[s][0]: best[s] = (rank, v)
# Địa danh hiếm dễ nuốt mất cụm từ thường: 青山, 山下...
best = {k: v for k, v in best.items() if k not in ('年前', '天前', '月前', '年后', '天后', '月后') and not (v[0][0] and len(k) == 2 and freq.get(k, 0) < 30)}

import math
def meta(k, curated):
    n = freq.get(k, 0)
    if curated: n = max(n, 200 if len(k) == 2 else 3000 if len(k) > 2 else 20)
    n = max(n, 12 if len(k) > 2 else 2)
    t = pos.get(k, 'x')
    if curated and len(k) == 2 and k[1] == '道' and re.search('nói|hỏi|hô|quát|đáp|than|biết', cur[k]): t = 'v'
    return f'{round(-10 * math.log(n / TOTAL))}\t{"v" if t == "vn" and curated else t[:2] if t in ("vn", "nr", "ns", "nt") else t[0]}'

with gzip.open(out, 'wt', encoding='utf8', compresslevel=9) as f:
    f.write('#T ' + ''.join(a + c.most_common(1)[0][0] for a, c in sorted(t2s.items()) if len(a) == 1 and c.most_common(1)[0][0] != a and sum(s1.get(a, {}).values()) <= c.most_common(1)[0][1]) + '\n')
    chars = {b: c.most_common(1)[0][0] for b, c in s1.items()}
    for c, v in anyhv.items(): chars.setdefault(c, v)
    f.write('#H ' + ' '.join(f'{b}{v}' for b, v in sorted(chars.items())) + '\n')
    for k, v in cur.items(): f.write(f'{k}\t{v}\t{meta(k, True)}\t1\n')
    for k, (_, v) in sorted(best.items()): f.write(f'{k}\t{v}\t{meta(k, False)}\n')
print(len(best), len(cur), len(chars), len(t2s))

if len(sys.argv) > 3:  # liệt kê các từ hay gặp chưa biên soạn, để soát tay
    for k in sorted((k for k in best if (len(k) == 1) == (sys.argv[3] == '1')), key=lambda k: -freq.get(k, 0))[:int(sys.argv[4])]:
        print(f'{k}={best[k][1]}', end=' | ')
