#!/usr/bin/env python3
"""count.py LATTICE.tsv.xz OUT.tsv.xz KEYS.txt... — the collocation counts: `system/colloc.tsv.xz` of the dictionary set.

Words are named by their keys (keys.py). A word "has a namesake" when the Mozc dictionary has another
word of a different key for the same reading (both no dearer than NAMESAKE_COST). Counted: how often
each word occurs, and how often two words stand within WINDOW content words of each other in a
sentence — kept for pairs with a namesake word on at least one side, seen MIN_PAIR times or more."""
import os, sys, lzma, collections, time
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from keys import key
WINDOW = 2
MIN_WORD = int(os.environ.get('MIN_WORD', 50))
MIN_PAIR = int(os.environ.get('MIN_PAIR', 20))
NAMESAKE_COST = 8000
SKIP_NOUN = {'非自立', '代名詞', '数', '接尾', '特殊', '接続詞的', '動詞非自立的', '引用文字列'}
lattice, out, files = sys.argv[1], sys.argv[2], sys.argv[3:]
# The key files were written with the stem's reading after 〜 (渡〜わた); the key is the stem alone.
def norm(k):
    i = k.find('〜')
    return k if i < 0 else k[:i + 1]
t0 = time.time()

# 1. The words with namesakes, from the lattice data (the Mozc dictionary).
ids = {}; by_reading = collections.defaultdict(set); section = None
with lzma.open(lattice, 'rt', encoding='utf-8') as f:
    for line in f:
        line = line.rstrip('\n')
        if line.startswith('#'):
            section = line.split()[0]; continue
        p = line.split('\t')
        if section == '#ids':
            ids[int(p[0])] = p[1].split(','); continue
        if section != '#words': continue
        reading, lid, rid, cost, surface = p[0], int(p[1]), int(p[2]), int(p[3]), p[4]
        if cost > NAMESAKE_COST: continue
        f0 = ids[lid]
        if f0[0] == '名詞':
            if f0[1] in SKIP_NOUN or (f0[1] == '固有名詞' and f0[2] == '人名'): continue
            inflects = False
        elif f0[0] in ('動詞', '形容詞'):
            if f0[1] != '自立': continue
            inflects = True
        elif f0[0] == '副詞':
            inflects = False
        else:
            continue
        k = key(reading, surface, inflects)
        if k and any('一' <= c <= '鿿' for c in surface):
            by_reading[reading].add(k)
namesakes = set()
for reading, ks in by_reading.items():
    if len(ks) > 1: namesakes |= ks
print(f'words with a namesake: {len(namesakes)} ({time.time()-t0:.0f}s)', file=sys.stderr, flush=True)

# 2. How often each word occurs.
count = collections.Counter()
for name in files:
    with open(name, encoding='utf-8') as f:
        for line in f:
            count.update(norm(k) for k in line.split())
tokens = sum(count.values())
vocab = sorted(k for k, c in count.items() if c >= MIN_WORD)
index = {k: i for i, k in enumerate(vocab)}
V = len(vocab)
has_namesake = np.array([k in namesakes for k in vocab] + [False])
print(f'tokens {tokens}, words kept {V}, with a namesake {int(has_namesake.sum())} ({time.time()-t0:.0f}s)', file=sys.stderr, flush=True)

# 3. Pairs: blocks of sentences as one array, -1 between sentences, V for a word not kept.
def pairs_of(block):
    a = np.array(block, dtype=np.int64)
    found = []
    for d in range(1, WINDOW + 1):
        x, y = a[:-d], a[d:]
        ok = (x >= 0) & (y >= 0)
        if d == 2: ok &= a[1:-1] >= 0
        instances[0] += int(ok.sum())
        ok &= (x < V) & (y < V) & (x != y)
        ok &= has_namesake[np.where(x >= 0, x, V)] | has_namesake[np.where(y >= 0, y, V)]
        x, y = x[ok], y[ok]
        found.append(np.minimum(x, y) * (V + 1) + np.maximum(x, y))
    codes, counts = np.unique(np.concatenate(found), return_counts=True)
    return codes, counts.astype(np.int64)
instances = [0]
parts = []; block = []
def flush():
    global block, parts
    if block:
        parts.append(pairs_of(block)); block = []
    if len(parts) >= 8:
        codes = np.concatenate([p[0] for p in parts]); counts = np.concatenate([p[1] for p in parts])
        order = np.argsort(codes, kind='stable'); codes, counts = codes[order], counts[order]
        first = np.flatnonzero(np.r_[True, codes[1:] != codes[:-1]])
        parts = [(codes[first], np.add.reduceat(counts, first))]
for name in files:
    with open(name, encoding='utf-8') as f:
        for line in f:
            block.extend(index.get(norm(k), V) for k in line.split()); block.append(-1)
            if len(block) >= 12_000_000: flush(); print(f'  {name} ... {time.time()-t0:.0f}s', file=sys.stderr, flush=True)
flush()
while len(parts) > 1: parts = parts + [(np.empty(0, np.int64), np.empty(0, np.int64))] * (8 - len(parts)); flush()
codes, counts = parts[0]
keep = counts >= MIN_PAIR
codes, counts = codes[keep], counts[keep]
print(f'pair instances {instances[0]}, pairs kept {len(codes)} ({time.time()-t0:.0f}s)', file=sys.stderr, flush=True)

# 4. Write: only the words that occur in a kept pair.
a, b = codes // (V + 1), codes % (V + 1)
used = np.zeros(V, dtype=bool); used[a] = True; used[b] = True
with lzma.open(out, 'wt', encoding='utf-8', preset=6) as o:
    o.write('# Collocation counts for karukan-kz (see README.md): words by key, then pairs.\n')
    o.write(f'#totals\t{tokens}\t{instances[0]}\n')
    o.write('#words\tkey\toccurrences\thas a namesake\n')
    new = {}
    for i in np.flatnonzero(used):
        new[i] = len(new)
        o.write(f'{vocab[i]}\t{count[vocab[i]]}\t{int(has_namesake[i])}\n')
    o.write('#pairs\tword\tword\ttimes together\n')
    for x, y, c in zip(a.tolist(), b.tolist(), counts.tolist()):
        o.write(f'{new[x]}\t{new[y]}\t{c}\n')
print(f'written {out}: {len(new)} words, {len(codes)} pairs ({time.time()-t0:.0f}s)', file=sys.stderr, flush=True)
