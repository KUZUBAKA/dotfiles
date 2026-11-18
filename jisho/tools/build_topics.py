#!/usr/bin/env python3
"""Find the works a user writes about and list those works' words under their plain readings.

Usage: build_topics.py JISHO_DIR OUT_TXT [--own FILE]... [--learning FILE] [--topic NAME]... [--min N]

  JISHO_DIR   this package (user_dicts/*.txt and system/*.tsv[.xz] are read)
  OUT_TXT     the dictionary to write (Mozc format: reading<TAB>word<TAB>固有名詞<TAB>work)
  --own       a dictionary the user wrote by hand (reading<TAB>word<TAB>...)
  --learning  the user's learning.tsv
  --topic     a work to include whatever the user's files say (the name as in the 4th column, before ／)
  --min       how many of a work's words the user's files must hold for the work to count (default 3)

A work counts when at least --min different words of it are in the user's own dictionary or were
picked by the user (the learning record) — words that are not everyday words (system/freq.tsv.xz).
For every word of such a work (names, techniques, terms: the 4th column of the package's
dictionaries says which work a word belongs to), every plain reading the package knows for it is
written out: from system/additions.tsv.xz, system/top.tsv and the dictionaries themselves.
The ＠ entries of 05-characters.txt only say which words belong to a work; their readings are the
character's, not the word's.
"""
import argparse
import collections
import glob
import lzma
import os
import sys


def open_text(path):
    return lzma.open(path, 'rt', encoding='utf-8') if path.endswith('.xz') else open(path, encoding='utf-8')


def rows(path):
    with open_text(path) as f:
        for line in f:
            if line.startswith('#') or not line.strip():
                continue
            yield line.rstrip('\n').split('\t')


def is_word(text):
    """Worth listing: two characters or more, with a kanji or a katakana in it."""
    return len(text) >= 2 and any('一' <= c <= '鿿' or 'ァ' <= c <= 'ヺ' or c == '々' for c in text)


def is_kana(text):
    return bool(text) and all('ぁ' <= c <= 'ゖ' or c == 'ー' for c in text)


def main():
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument('jisho'); ap.add_argument('out')
    ap.add_argument('--own', action='append', default=[])
    ap.add_argument('--learning', default='')
    ap.add_argument('--topic', action='append', default=[])
    ap.add_argument('--min', type=int, default=3)
    a = ap.parse_args()

    # Which words belong to which work, and the plain readings the dictionaries give.
    works = collections.defaultdict(set)
    readings = collections.defaultdict(set)
    for path in sorted(glob.glob(os.path.join(a.jisho, 'user_dicts', '*.txt'))):
        name = os.path.basename(path)
        if name.startswith(('00-', '01-')):
            continue
        for row in rows(path):
            if len(row) < 4 or '／' not in row[3]:
                continue
            reading, word, work = row[0], row[1], row[3].split('／')[0]
            if not is_word(word):
                continue
            works[work].add(word)
            if is_kana(reading):
                readings[word].add(reading)

    everyday = set()
    freq = os.path.join(a.jisho, 'system', 'freq.tsv.xz')
    if os.path.exists(freq):
        for row in rows(freq):
            if len(row) >= 2 and not row[0].startswith('〈'):
                everyday.add(row[1])

    # The user's words.
    mine = set()
    for path in a.own:
        if os.path.exists(path):
            mine.update(row[1] for row in rows(path) if len(row) >= 2 and is_word(row[1]))
    if a.learning and os.path.exists(a.learning):
        for row in rows(a.learning):
            if len(row) >= 2 and is_word(row[1]) and row[1] not in everyday:
                mine.add(row[1])

    counted = {work: len(words & mine) for work, words in works.items()}
    chosen = sorted(work for work, n in counted.items() if n >= a.min)
    for topic in a.topic:
        if topic in works:
            if topic not in chosen:
                chosen.append(topic)
        else:
            print(f'build_topics: no work is called {topic!r}', file=sys.stderr)
    wanted = set()
    for work in chosen:
        wanted |= works[work]

    # Every plain reading the package has for those words.
    # (Of the additions, the ones collected from where the works are written about: the general
    # dictionaries know other readings of the same kanji — ひさひと for 悠仁 — which are other words.)
    if wanted:
        for path in (os.path.join(a.jisho, 'system', 'additions.tsv.xz'), os.path.join(a.jisho, 'system', 'top.tsv')):
            if os.path.exists(path):
                additions = path.endswith('additions.tsv.xz')
                for row in rows(path):
                    if additions and (len(row) < 4 or row[3] not in ('nico', 'jawiki', 'neologd')):
                        continue
                    if len(row) >= 2 and row[1] in wanted and is_kana(row[0]):
                        readings[row[1]].add(row[0])

    work_of = {}
    for work in chosen:
        for word in works[work]:
            work_of.setdefault(word, work)
    # A reading that is also the reading of a part of the word (あおい → 東堂葵 beside あおい → 葵;
    # かも → 加茂憲紀 beside かも → 加茂) is a shortcut to the full name, not the word's reading:
    # such a pair stays where it was (the ＠ lookups), out of everyday conversion.
    by_reading = collections.defaultdict(set)
    for word in wanted:
        for reading in readings.get(word, ()):
            by_reading[reading].add(word)
    # So is a reading that is the beginning or the end of a longer reading of the same word
    # (ゆうじ → 虎杖悠仁 beside いたどりゆうじ → 虎杖悠仁).
    def shortcut(reading, word):
        return (any(other != word and other in word for other in by_reading[reading])
                or any(longer != reading and (longer.startswith(reading) or longer.endswith(reading))
                       for longer in readings.get(word, ())))
    lines = sorted((reading, word, work_of[word]) for word in wanted for reading in readings.get(word, ())
                   if not shortcut(reading, word))
    with open(a.out, 'w', encoding='utf-8') as out:
        out.write('# karukan-kz 辞書: あなたが書いている作品の言葉（setup.sh が自動で作ります。手で書き換えても、次の setup.sh で作り直されます）\n')
        out.write('# あなたの辞書と学習記録に、その作品の言葉が ' + str(a.min) + ' つ以上あった作品: ' + ('、'.join(chosen) or 'なし') + '\n')
        out.write('# 形式: 読み<TAB>表記<TAB>品詞<TAB>作品\n')
        for reading, word, work in lines:
            out.write(f'{reading}\t{word}\t固有名詞\t{work}\n')
    for work in chosen:
        print(f'{work}\t{counted.get(work, 0)}')
    print(f'words\t{len(lines)}', file=sys.stderr)


if __name__ == '__main__':
    main()
