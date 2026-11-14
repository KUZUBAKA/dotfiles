#!/usr/bin/env python3
"""build_colloc.py SRC.tsv.xz OUT.bin — the collocation data Karukan (karukan-kz patch, revision 11) reads.

SRC lists words (key, occurrences, whether another word is read the same) and pairs of words with the
number of times they stood near each other in real text. OUT is the same, laid out for lookup:

  magic "KZCOL\\x01\\0\\0", u64 tokens, u64 pair_instances, u32 n_keys, n_pairs, keys_len, fewest
  key_off  u32 * (n_keys + 1)
  count    u32 * n_keys     occurrences; top bit set: has a namesake
  pairs    u64 * n_pairs    (a << 32 | b), a < b key indices, sorted
  pair_ct  u32 * n_pairs
  keys     UTF-8, sorted by their bytes

fewest: pairs seen fewer times than this are not listed (the smallest count in SRC).
"""
import lzma, struct, sys
from array import array

def main(src, out):
    words, pairs, totals, section = [], [], None, None
    with lzma.open(src, 'rt', encoding='utf-8') as f:
        for line in f:
            line = line.rstrip('\n')
            if line.startswith('#'):
                head = line.split('\t')
                section = head[0]
                if section == '#totals':
                    totals = (int(head[1]), int(head[2]))
                continue
            p = line.split('\t')
            if section == '#words':
                words.append((p[0].encode('utf-8'), int(p[1]), p[2] == '1'))
            elif section == '#pairs':
                pairs.append((int(p[0]), int(p[1]), int(p[2])))
    if totals is None or not words:
        sys.exit(f'{src}: not a collocation source')
    order = sorted(range(len(words)), key=lambda i: words[i][0])
    new = [0] * len(words)
    for rank, i in enumerate(order):
        new[i] = rank
    key_off, counts, keys = array('I', [0]), array('I'), bytearray()
    for i in order:
        key, count, namesake = words[i]
        keys += key
        key_off.append(len(keys))
        counts.append(min(count, 0x7FFFFFFF) | (0x80000000 if namesake else 0))
    coded = []
    for a, b, count in pairs:
        a, b = new[a], new[b]
        if a > b:
            a, b = b, a
        coded.append((a << 32 | b, min(count, 0xFFFFFFFF)))
    coded.sort()
    fewest = min((n for _, n in coded), default=1)
    codes, cts = array('Q', (c for c, _ in coded)), array('I', (n for _, n in coded))
    if sys.byteorder != 'little':
        for part in (key_off, counts, codes, cts):
            part.byteswap()
    with open(out, 'wb') as o:
        o.write(b'KZCOL\x01\0\0')
        o.write(struct.pack('<QQIIII', totals[0], totals[1], len(order), len(coded), len(keys), fewest))
        for part in (key_off, counts, codes, cts):
            o.write(part.tobytes())
        o.write(bytes(keys))
    print(f'colloc.bin: {len(order)} words, {len(coded)} pairs (seen {fewest} times or more)')

if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
