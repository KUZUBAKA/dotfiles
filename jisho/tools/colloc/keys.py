"""The key of a word for the collocation data — the same rule as the engine's (engine/colloc.rs `key`):
an inflecting word written with kanji and okurigana is its kanji stem (渡っ, 渡る, 渡れ → 渡〜),
any other word is its spelling."""
def is_hira(c): return 'ぁ' <= c <= 'ゖ'
def is_kata(c): return 'ァ' <= c <= 'ヺ' or c == 'ー'
def is_kanji(c): return '一' <= c <= '鿿' or c in '々〆' or '㐀' <= c <= '䶿'
def hira(text): return ''.join(chr(ord(c) - 0x60) if 'ァ' <= c <= 'ヶ' else c for c in text)
def stem(reading, surface):
    tail = 0
    while tail < len(reading) and tail < len(surface) and is_hira(surface[-1 - tail]) and surface[-1 - tail] == reading[-1 - tail]:
        tail += 1
    sr, ss = reading[:len(reading) - tail], surface[:len(surface) - tail]
    if tail == 0 or not sr or not ss or not all(is_kanji(c) for c in ss):
        return None
    return sr, ss
def key(reading, surface, inflects):
    """`reading` in hiragana. None when the word is not one the data keeps."""
    if not any(is_kanji(c) for c in surface):
        # Kana words: katakana of 2+ and hiragana nouns of 3+ characters.
        if all(is_kata(c) for c in surface):
            return surface if len(surface) >= 2 else None
        if not inflects and len(surface) >= 3 and all(is_hira(c) for c in surface):
            return surface
        return None
    if inflects:
        st = stem(reading, surface)
        if st:
            return f'{st[1]}〜'
    return surface
