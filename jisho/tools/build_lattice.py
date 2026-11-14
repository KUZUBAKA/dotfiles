#!/usr/bin/env python3
"""build_lattice.py SRC.tsv.xz OUT.bin

Builds lattice.bin, the word lattice data of the patched Karukan, from
system/lattice.tsv.xz (Mozc's open-source dictionary: words with their
part-of-speech ids and costs, the connection costs between ids, the
part-of-speech names and the rules that say where a phrase ends).

SRC is one xz-compressed text file with sections:

    #ids N                 N lines "id<TAB>feature"
    #conn N                N*N lines, one cost each (row = left word's id)
    #segmenter             Mozc's segmenter.def rules: "LEFT RIGHT true|false"
    #boundary              Mozc's boundary.def rules: "PREFIX|SUFFIX PATTERN COST"
    #words                 "reading<TAB>lid<TAB>rid<TAB>cost<TAB>surface"

OUT (little endian):

    magic "KZLAT\x02\0\0", u32 n_ids, n_keys, n_entries, keys_len, surfaces_len, features_len
    conn        i16 * n_ids * n_ids     cost of left.rid -> right.lid
    prefix      u16 * n_ids             cost of starting the input with this id
    suffix      u16 * n_ids             cost of ending the input with this id
    boundary    bits  n_ids * n_ids     1 = a phrase ends between left.rid and right.lid
    feat_off    u32 * (n_ids + 1)       into features
    features    the part-of-speech names of the ids ("名詞,一般,*,*,*,*,*")
    key_off     u32 * (n_keys + 1)      into keys
    ent_start   u32 * (n_keys + 1)      first entry of each key
    entries     n_entries * (u16 lid, u16 rid, i16 cost, u16 surface_len, u32 surface_off)
    keys        the readings, sorted by their UTF-8 bytes
    surfaces    the spellings
"""
import lzma
import re
import struct
import sys

def main():
    src, out = sys.argv[1], sys.argv[2]
    ids = {}
    conn = []
    segmenter = []
    boundary = []
    words = []
    section = None
    with lzma.open(src, 'rt', encoding='utf-8') as f:
        for line in f:
            line = line.rstrip('\n')
            if line.startswith('#'):
                head = line[1:].split()
                if head and head[0] in ('ids', 'conn', 'segmenter', 'boundary', 'words'):
                    section = head[0]
                continue
            if not line:
                continue
            if section == 'ids':
                i, feature = line.split('\t')
                ids[int(i)] = feature
            elif section == 'conn':
                conn.append(int(line))
            elif section == 'segmenter':
                segmenter.append(line.split())
            elif section == 'boundary':
                boundary.append(line.split())
            elif section == 'words':
                r, lid, rid, cost, surface = line.split('\t')
                words.append((r.encode('utf-8'), int(lid), int(rid), int(cost), surface.encode('utf-8')))
    n = len(ids)
    if sorted(ids) != list(range(n)) or len(conn) != n * n:
        sys.exit(f'build_lattice: bad source ({n} ids, {len(conn)} connection costs)')
    features = [ids[i] for i in range(n)]

    # Where a phrase ends (Mozc's gen_segmenter_code.py): the first rule
    # whose two patterns match decides; BOS/EOS and no rule mean "ends".
    def matcher(pattern):
        if pattern == '*':
            return None
        rx = re.compile(pattern.replace('*', '[^,]+'))
        return [bool(rx.match(feature)) for feature in features]

    bits = bytearray((n * n + 7) // 8)
    decided = bytearray(n * n)
    for left, right, result in segmenter:
        value = result.lower() == 'true'
        lm, rm = matcher(left), matcher(right)
        rights = [j for j in range(n) if rm is None or rm[j]]
        for i in range(1, n):
            if lm is not None and not lm[i]:
                continue
            row = i * n
            for j in rights:
                if j == 0 or decided[row + j]:
                    continue
                decided[row + j] = 1
                if value:
                    bits[(row + j) >> 3] |= 1 << ((row + j) & 7)
    for i in range(n):
        row = i * n
        for j in range(n):
            if i == 0 or j == 0 or not decided[row + j]:
                bits[(row + j) >> 3] |= 1 << ((row + j) & 7)

    # What it costs to start or end the input with a word (boundary.def):
    # the first matching rule.
    def penalty_pattern(pattern):
        rx = pattern.replace('*', '[^,]+')
        if not pattern.endswith(','):
            rx += '(?:,|$)'
        return re.compile('^' + rx)

    prefix = [0] * n
    suffix = [0] * n
    rules = [(label, penalty_pattern(pattern), int(cost)) for label, pattern, cost in boundary]
    for i, feature in enumerate(features):
        for label, wanted in (('PREFIX', prefix), ('SUFFIX', suffix)):
            for rule_label, rx, cost in rules:
                if rule_label == label and rx.match(feature):
                    wanted[i] = min(cost, 65535)
                    break

    words.sort(key=lambda w: (w[0], w[3], w[4], w[1], w[2]))
    keys = []
    key_off = []
    ent_start = []
    entries = bytearray()
    surfaces = bytearray()
    surface_at = {}
    keys_blob = bytearray()
    last = None
    count = 0
    for reading, lid, rid, cost, surface in words:
        if reading != last:
            key_off.append(len(keys_blob))
            ent_start.append(count)
            keys_blob += reading
            keys.append(reading)
            last = reading
        at = surface_at.get(surface)
        if at is None:
            at = len(surfaces)
            surface_at[surface] = at
            surfaces += surface
        entries += struct.pack('<HHhHI', lid, rid, max(-32768, min(32767, cost)), len(surface), at)
        count += 1
    key_off.append(len(keys_blob))
    ent_start.append(count)

    feat_off = []
    feat_blob = bytearray()
    for feature in features:
        feat_off.append(len(feat_blob))
        feat_blob += feature.encode('utf-8')
    feat_off.append(len(feat_blob))

    with open(out, 'wb') as f:
        f.write(b'KZLAT\x02\x00\x00')
        f.write(struct.pack('<6I', n, len(keys), count, len(keys_blob), len(surfaces), len(feat_blob)))
        f.write(struct.pack(f'<{n * n}h', *[max(-32768, min(32767, c)) for c in conn]))
        f.write(struct.pack(f'<{n}H', *prefix))
        f.write(struct.pack(f'<{n}H', *suffix))
        f.write(bytes(bits))
        f.write(struct.pack(f'<{len(feat_off)}I', *feat_off))
        f.write(bytes(feat_blob))
        f.write(struct.pack(f'<{len(key_off)}I', *key_off))
        f.write(struct.pack(f'<{len(ent_start)}I', *ent_start))
        f.write(bytes(entries))
        f.write(bytes(keys_blob))
        f.write(bytes(surfaces))
    print(f'lattice.bin: {n} ids, {len(keys)} readings, {count} words')


if __name__ == '__main__':
    main()
