# コロケーションのデータの作り方（記録）

`system/colloc.tsv.xz` は、ここにある3つのスクリプトで作りました。作り直す必要はありません
（`setup.sh` は出来上がった `colloc.tsv.xz` から `colloc.bin` を作るだけです）。どう数えたかを確かめたい人のための記録です。

1. `tok.py` … 文章を MeCab（辞書は IPAdic。Python の fugashi と ipadic を使う）で単語に分け、内容語
   （名詞・動詞・形容詞・副詞。助詞や助動詞、代名詞、数は除く）だけを1文1行で書き出す。
2. `keys.py` … 単語を表す「キー」の決め方。活用する言葉は漢字の語幹（渡っ・渡る・渡れ → 渡〜）、
   それ以外は表記そのまま。Karukan の中（`engine/colloc.rs` の `key`）と同じ規則。
3. `count.py` … キーの出た回数と、1つの文の中で「内容語2つ以内の近さ」に並んだキーの組の回数を数える。
   Mozc の辞書で同じ読みに別のキーがある言葉（同音異義語がある言葉）が片方に入っている組だけを残す。

```
python3 tok.py 文章.parquet 0 1 keys-0.txt          # 文章（parquet か jsonl.gz）→ キーの列
python3 count.py ../../system/lattice.tsv.xz colloc.tsv.xz keys-*.txt
```
