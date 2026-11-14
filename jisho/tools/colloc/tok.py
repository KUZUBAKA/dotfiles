#!/usr/bin/env python3
"""tok.py SOURCE PART PARTS OUT — one line per sentence: the keys of its content words, space separated."""
import sys, json, gzip, re
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from keys import key, hira
import fugashi, ipadic
src, part, parts, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
tagger = fugashi.GenericTagger(ipadic.MECAB_ARGS)
SPLIT = re.compile(r'[。！？!?\n]+')
SKIP_NOUN = {'非自立', '代名詞', '数', '接尾', '特殊', '接続詞的', '動詞非自立的', '引用文字列'}
def texts():
    if src.endswith('.parquet'):
        import pyarrow.parquet as pq
        f = pq.ParquetFile(src)
        for g in range(f.metadata.num_row_groups):
            if g % parts != part: continue
            for t in f.read_row_group(g, columns=['text'])['text'].to_pylist():
                yield t
    else:
        with gzip.open(src, 'rt', encoding='utf-8') as f:
            for n, line in enumerate(f):
                if n % parts != part: continue
                d = json.loads(line)
                if d.get('meta', {}).get('文字遣い種別', '新字新仮名') != '新字新仮名': continue
                yield d['text']
def keys_of(sentence):
    out = []
    for w in tagger(sentence):
        f = w.feature
        p1, p2 = f[0], f[1]
        if p1 == '名詞':
            if p2 in SKIP_NOUN or (p2 == '固有名詞' and f[2] == '人名'): continue
            inflects = False
        elif p1 in ('動詞', '形容詞'):
            if p2 != '自立': continue
            inflects = True
        elif p1 == '副詞':
            inflects = False
        else:
            continue
        if len(f) < 8 or f[7] == '*': continue
        k = key(hira(f[7]), w.surface, inflects)
        if k: out.append(k)
    return out
n = 0
with open(out + '.tmp', 'w', encoding='utf-8') as o:
    for text in texts():
        for s in SPLIT.split(text):
            if len(s) < 4 or len(s) > 400: continue
            ks = keys_of(s)
            if len(ks) >= 2:
                o.write(' '.join(ks)); o.write('\n')
        n += 1
        if n % 20000 == 0: print(src, part, n, file=sys.stderr, flush=True)
os.replace(out + '.tmp', out)
