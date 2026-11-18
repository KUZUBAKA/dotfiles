#!/usr/bin/env bash
# karukan-kz-install.sh — Karukan にパッチを当てて入れ直すスクリプト
#
# 使い方:
#   bash karukan-kz-install.sh            最新の Karukan にパッチを当てて入れる（2回目以降はアップデート）
#   bash karukan-kz-install.sh --tested   動作確認済みの版にパッチを当てて入れる
#   bash karukan-kz-install.sh --restore  パッチ無しの AUR 版 karukan-git に戻す
#
# パッチの中身:
#   1. 変換中に文字を打つと、選んでいる候補を確定して次の入力を始める
#      （~/.config/karukan-im/config.toml の [conversion] commit_on_input = false で元に戻せる）
#   2. 無変換キーを押すと、ひらがな → カタカナ → 英単語 → ひらがな と切り替わる（第12版から。57・79 を参照）
#   3. 読みがぴったり合う辞書の候補を、続きを予測した候補より前に並べる
#      （大きな辞書を入れても、短い読みの変換が予測候補に乗っ取られない）
#   4. ウィンドウごとに辞書を読み直さず、1つの辞書を全ウィンドウで共有する
#      （メモリの節約と、新しいウィンドウで最初の1文字目が固まるのを防ぐ）
#   5. 大きなシステム辞書を読み込めるよう、読み込みの上限を引き上げる
#   6. Space の候補に、AI の文の中の1語だけを辞書の別の書き方に入れかえた候補を足す
#      （何々の旅に → 何々の度に、できていない → 出来ていない）
#   7. 学習した候補のうち、今の読みより長い昔の読み（るる → ルルはその）は AI と辞書の後ろに並べる
#   8. 打った読みとぴったり同じ読みの候補だけを出す（あ → あわせて は出ない）。設定 prediction
#   9. ひらがなで打った読みに英字だけの候補を出さない（かい → KAI は出ない）。設定 alphabet_candidates
#  10. ＠ で始まる読み（＠こいし）は、辞書のキャラクター一覧だけを出す
#  11. 学習した変換を、AI が文脈を見て使うかどうか決める（18 の後ろの さい は 再 ではなく 歳）。
#      ライブ変換でも、文の中の単語にも学習を使う。数字の後ろは助数詞の辞書（〈数〉さい → 歳）を優先。
#      自分で選んでいない変換（ライブ変換のまま Enter）は学習しない。
#  12. AI が「ありそうにない」と見る候補（後ハイ、で着ていない など）を出さない。
#      AI がひらがなのままにした単語（わたしは）も、学習した表記（私は）で出す。
#  13. 学習は「候補から自分で選んだもの」だけを使う（最後に選んだものが先）。昔の版が勝手に
#      覚えた「わたし → わたし」のような行が、選んだ「私」より先に出ることはなくなる。
#  14. 文を単語ごとに辞書と照らして別の表記の文を作り、AI に全部の点数をつけさせて、
#      AI の最初の答えよりはっきり自然なものがあればそれを先頭にする。
#  15. 初期設定を strategy = "main"、chunk_chars = 60 に変更（ベンチマークで正解率が上がったため）。
#  16. 単語の使われやすさ（Mozc の辞書のコスト。辞書セットの setup.sh がシステム辞書に書きこむ）を使う。
#      1語だけの変換でよく使う言葉を先にする（ぼく → 僕、わたし → 私）。助詞・助動詞（から、ます）や
#      こそあど言葉（どこ）は、かなのまま。設定 word_prior
#  17. AI がひらがなのままにした言葉を、かなと同じくらいよく使う漢字で出す（いろんな単語 → 色んな単語）。
#      かなのほうを選べば、その言葉は次からかなのまま。
#  18. 漢字が4〜6字つづく熟語（返還制度）を2つの言葉に分けて、同じ読みのほかの組み合わせ（変換精度）も出す。
#      AI がほとんど差をつけなかったときは、ずっとよく使うほうを先頭にする。
#  19. AI が辞書に無い漢字の組み合わせを作ったとき（螺旋岩）、辞書にある言葉（螺旋丸）を先にする。
#  20. AI が英語で答えたとき（あっぷでーと → Update）は、カタカナ（アップデート）を出す。
#  21. 候補から選ぶと、文ごとではなく単語として覚える（色んな単語 を選ぶと、いろんな人 も 色んな人 になる）。
#  22. アプリが「カーソルの左の文章」を教えてくれないとき（ターミナルなど）、直前に確定した文章を文脈に使う。
#  23. 記号を絵文字より先に出す（はーと → ♡ ♥ ❤）。
#  24. 上の 16〜22 はライブ変換でも同じ。
#  25. 本家の高速化（#153）の上に作り直した。点数づけも同じ方式（KV キャッシュの共有）で速くした。
#  26. 読みを、AI とは別の場所でも単語に区切る（くろきちょう: 黒き蝶 のほかに 黒木町、黒基調、黒貴重）。
#      辞書の単語を並べた「ラティス」から安い区切り方を取り出し、AI に点数をつけさせて候補に入れる。
#      長い文は文節ごと・となり合う2文節ごとに区切り直す（ここではきものをぬぐ → ここで履物を脱ぐ）。
#  27. 学習記録からペルソナを自動で作る（設定 auto_persona）。候補から選んだ言葉を「前に書かれた文章」
#      として AI に見せ、上位の答えを比べ直す（出来る・色んな を選んだ人は たぶん → 多分 になりやすい）。
#  28. kanji_preference とペルソナを、ライブ変換でも使う。
#  29. 点数づけを速くした（文の出だしが同じ候補は、その部分を計算し直さない）。長い文ほど候補を減らす。
#  30. 動詞・形容詞の活用した形（話せ、書い、高かっ）を辞書から引いて、同じ読みのほかの動詞も出す
#      （そのことは話せない → 離せない・放せない、手紙を書いた → 描いた・欠いた）。
#  31. 別の区切り方の候補を選ぶと、その中の単語を覚える（ここで履物を脱ぐ を選ぶと はきもの → 履物）。
#  --- 第10版 ---
#  32. 単語のラティス（lattice.bin。辞書セットの setup.sh が作る）を AI と組み合わせて使う。
#      ラティスは Mozc の辞書のデータ（単語・品詞・使われやすさ・品詞どうしのつながりやすさ）から作る。
#      候補は「AI の答え ＋ ラティスの安い文」で、順番は「AI の点数 − ラティスの値段 ＋ 学習」で決める。
#      AI が言葉になっていない文を気に入っても先頭にならない（漢字と打ちたいのに → 漢字倒置帯の2 が出ない）。
#      ライブ変換も同じ順番づけを使うので、打っている途中の表示と Space の先頭がそろう。
#      AI のモデルを読み込み中・休み中でも、ラティスだけで変換が出る。設定 lattice = false で元に戻せる。
#  33. 変換中に ← → で文を文節に分け、文節ごとに候補を選び直せる（Windows の IME と同じ操作）。
#      → で最初の文節、← で最後の文節へ。Space/↓ と Shift+Space/↑ でその文節の候補、
#      Shift+← Shift+→ で文節を1文字短く・長く、Ctrl+1〜9 で番号の候補、無変換でかなの種類、
#      Enter で全部確定、Esc/Backspace で読みに戻る、Ctrl+Backspace でその文節の学習を消す。
#  34. 学習を単語ごとにした。選んだ言葉を単語として覚え、ほかの文でも使う（文ごとには覚えない）。
#      動詞・形容詞は活用した形もまとめて覚える（過ぎる を選べば 過ぎた・過ぎて も。かなを選べば全部かな）。
#      「どの言葉の後ろで選んだか」も覚える（英単語や数字の後ろも含む）。一番新しく選んだものが先頭。
#  35. 学習記録を全部のウィンドウで1つにした。今までは入力欄ごとに別々の写しを持っていて、あるウィンドウで
#      覚えたことが他のウィンドウに伝わらず、保存のときに古い写しで上書きされて消えることがあった。
#      保存は別名で書いてから入れかえる（書いている途中で止まっても元のファイルが壊れない）。
#      件数の初期値を 10000 → 100000 に増やした（決まった上限は無い。設定 max_entries）。
#  36. かなを漢字にする範囲を品詞で決める（設定 kanji_preference の説明を参照）。
#      わたし → 私、なに → 何 のような「漢字が普通」の言葉は設定が 0 でも漢字。助詞・補助動詞・形式名詞と
#      古い書き方（無い、有難う、何処）は自分で選んだときだけ漢字。
#  37. AI への点数づけを1回の計算にまとめ、前の計算を使い回す（左の文脈が長くても遅くならない）。
#      そのぶん AI に見せる「直前に書いた文章」を 10文字 → 40文字に増やした（設定 context_chars）。
#      直前の文章には、日本語だけでなく英単語や数字も入る。
#  38. 同じ読みの普段使いの言葉（感じ／漢字、機会／機械）は、1回選んだだけでは他方を押しのけない。
#      文がはっきり他方を求めているとき（いい感じ）は AI の判断を通す。両方を選んだことがある読みは、
#      文ごとに AI が決める。名前や珍しい書き方、かな↔漢字の好みは、今までどおり強く覚える。
#  39. kanji_preference を入れている人には、複合動詞の後ろ半分（食べ過ぎる、読み始める、書き直す、
#      言い出す、話し合う など18種類）も漢字にする。「〜てみる」「〜てください」などは漢字にしない。
#  40. ユーザー辞書の言葉は、どの辞書も知らない読み（ふーたお）のとき AI のカタカナの当て推量より優先する
#      （ふーたおがすき → 胡桃が好き）。辞書が知っている読み（うらやましかった）では AI の判断のまま。
#  41. ラティスの中で、動詞の漢字（跳ね、掛け）をかな（はね、かけ）より損にしない（最大1000）。
#  42. 候補に「ラティスの区切り方 + AI が選んだ言葉」を足した。AI は話題に合う言葉（漢字）を選ぶのが得意で、
#      ラティスは長い読みの区切り方が得意（かんじとうちたいのに → 漢字倒置帯の2 ではなく 漢字と打ちたいのに）。
#  43. かな1〜2文字を数字にする変換（に → 2、さん → 3）を損にした（+3000）。AI が迷ったときの「のに → の2」を防ぐ。
#  44. ライブ変換でも、ユーザー辞書の言葉が入った文を必ず候補に入れる（げんしんをあそぶ → 原神を遊ぶ）。
#
# 第11版（2026-11-14）で足したもの:
#  45. コロケーション（言葉の組み合わせ）のデータ colloc.bin を読む。実際の文章で「どの言葉がどの言葉の近くに
#      何回出たか」を数えたもので、同じ読みの言葉（同音異義語）をまわりの言葉で見分ける
#      （あついほん → 厚い本、あついおちゃ → 熱いお茶、ねこをかう → 猫を飼う、ほんをかう → 本を買う）。
#  46. まわりの言葉には、カーソルの前にすでに書いてある言葉も入る（「猫を」と確定してから「かう」と打っても 飼う）。
#  47. 一番上の候補の言葉に、まわりの言葉ともっと相性の良い同じ読みの言葉があれば、その文も AI に採点させる。
#      名前や、ユーザーが自分で選んだ書き方は置き換えない。
#  48. AI がかなのまま残した動詞・形容詞は、まわりの言葉がはっきり1つの漢字を指していて、AI もその漢字を
#      嫌っていないときだけ漢字にする（ネクタイを しめる → 締める。鼻をかむ はかなのまま）。
#  49. データの表に無い組（出た回数が少なくて載せなかった組）は「一度も出なかった」ではなく「載せる回数に
#      届かなかった」として扱う。めずらしい言葉どうしが表に無いことを理由に、その言葉を下げない。
#  50. 同じ言葉の書き方違い（観にいく／観に行く）は1つの言葉として扱い、相性で比べない。
#  51. データが何も言えない言葉（データに無い言葉、数えなかった種類の言葉）は、まわりの言葉がはっきり別の言葉を
#      指しているときだけ下げる。
#  52. かなを漢字に書き換えるとき（17 と 36 の仕組み）、まわりの言葉が嫌う漢字にはしない。その漢字に認めて
#      いた条件（AI の点数がかなよりどこまで低くてよいか）は、まわりの言葉が嫌っていない同じ読みの漢字に
#      引き継ぐ（絵を かく → 書く ではなく 描く）。
#  53. まわりの言葉は「すぐ隣の内容語だけ」と「内容語2つ以内」の、言い分がはっきりしているほうで見る。
#      文の終わり（。！？）はまたがない（橋を渡る。の後の はし は 橋 に引っぱられない）。
#  54. データに無い複合語（感謝状）は、まわりの言葉としては頭の部分（感謝）として数える。
#  55. 文節ごとの変換（33）では、その文節の後ろにある言葉もまわりの言葉に入れる（[あつい]本を… → 厚い が先）。
#  56. 設定 [conversion] collocation（初期値 3.0）で重みを変えられる。0 で使わない。
#
# 第12版（2026-11-16）で足したもの・直したもの:
#  57. 無変換キーの切り替えを ひらがな → カタカナ → 英単語 → ひらがな の3つにした。英単語は、辞書がその読みに
#      持っている英字の言葉（あっぷる → Apple）。無い読みは ひらがな と カタカナ の2つを行き来する。
#      ライブ変換で漢字が出ているときの1回目は ひらがな。文節ごとの変換でも同じ。半角カタカナは切り替えから外した
#      （候補の一覧には今までどおり出る）。
#  58. Ctrl+Shift+V で詳細表示を切り替える機能をやめた。端末の貼り付けと同じキーで、貼り付けができなかった。
#      詳細表示は設定 [display] verbose = true で出す。
#  59. 自分で登録した辞書（user_dicts の中で名前が 00- で始まるファイル。setup.sh が置く 00-KDE-IME.txt）の言葉を、
#      「その読みで一度選んだ言葉」と同じ重みにした。ライブ変換でも文の中でも先に出る（とうじ → 甚爾）。
#      今までは Space の一覧でだけ先頭に出て、ライブ変換には出なかった。設定 [conversion] own_dictionary で名前を変えられる。
#  60. 自分の言葉（登録した言葉、候補から選んだ名前やめずらしい言葉）は、AI がその漢字を知らなくて低い点を付けても
#      負けない。AI の点数は「その言葉のまわりの文」についてだけ聞く。
#  61. 学習の直し: Space の一覧の1番目をそのまま Enter で取ったとき、それがライブ変換で画面に出ていた文と違うなら
#      「選んだ」として覚える。今までは「1番目をそのまま取った」扱いで何も覚えず、ライブ変換が変わらなかった。
#  62. よく使う漢字の言葉（私、何 など）が、文によってかなになるのを直した。
#      ・かなの続きを別の言葉に切ってしまって漢字が見つからない場合（なにがしたいの を なにがし・たい・の と切る）にも、
#        かなの中の言葉を探して漢字にする。
#      ・いちばんよく使う漢字の言葉は、AI がかなを好んでいても漢字にする幅を広げた（4 + kanji_preference）。
#      かなで書きたい言葉は、候補から一度かなを選べば、その後はかなのままになる。
#  63. 何も書いていない所（文の頭）で、助詞から始まる変換を下げた（はちじにあう → は知事に会う ではなく 八時に会う）。
#  64. 文節の区切りを細かくした。辞書が1つの言葉として持っている組（は＋いらん、会議の＋資料、美しい＋花、
#      もっと＋時間）を文節に切るときは分ける。助詞の後・副詞の後に言葉が来たらそこで切る。
#  65. 意味の無い切り方の候補（いらん → い欄、い卵 のように、1文字の言葉と別の言葉をくっつけたもの）を一覧に出さない。
#      自分の言葉が入っているだけの遠い候補（ちゅうがくせい → 厨学生）も出さない。
#  66. 読みと合わない候補を出さない。公式の辞書には なに → な〜ん、なァに、何あに のような、かなが読みと違う
#      言葉が入っている。打った読みの候補ではないので、一覧にも変換にも使わない（自分の辞書に書いたものは出す）。
#      かなに飾りを付けただけの言葉（トモダチ☆★）、英字に記号を挟んだ言葉（da・ka・ra）も出さない。
#  67. 60文字を超える長い入力で、ライブ変換の区切り（60文字ごと）が単語の途中に落ちていたのを直した
#      （…えいがをみるこ｜とにしました → 観る子とにしました になっていた）。区切りを文節の切れ目に合わせる。
#  68. 登録しただけの短い言葉（じょう → 乗）は、ほかの言葉の後ろに付く所（矩形状 の 状）や数の中（十八 の 八）では
#      特別扱いしない。まわりの言葉がはっきり別の言葉を指す所（情が移る、薪を割る）でも譲る。
#      候補から一度選べば、そこでも出るようになる。
#
# 第13版（2026-11-18）で足したもの・直したもの:
#  69. 学習の根本の直し。選んだ言葉の加点を「同じ場所（同じ読みの範囲）にある、同じ種類の言葉どうしの並べ替え」だけに
#      使うようにした。その切り方が文として良いかどうかは、学習を抜いた点（AI・ラティス・言葉の組み合わせ）で決める。
#      今までは選んだ言葉 1 つごとに無条件で加点していたので、りょう → 量、ち → 血、てん → 転 のような短い選択が
#      たまるほど、文を短い言葉に切った変換が勝っていた（ちりょうして → ち量して、なにしてん → 何し転）。
#      言葉の種類 = 助詞・助動詞／ほかの言葉に付く言葉（〜てる、こと）／接尾・接頭／動詞／形容詞／名詞／そのほか。
#      名詞として選んだ 手 は、助詞の て の書き方にはならない。動詞の かく は、選んだ名詞の 各 にはならない。
#  70. ラティスの探索を学習で汚さない。選んだ言葉は「同じ場所・同じ種類でいちばん安い言葉」と同じ値段で探す
#      （今までは 1 回選ぶごとに大きく割り引いていて、短い選択をつないだ文で候補が埋まり、
#      りょういきていえん → 領域展延 が候補から消えていた）。
#  71. 候補の文に、選んだ書き方を当てはめた文も作って比べる（AI の文が 領域庭園 なら 領域展延 も比べる）。
#      最後に選んだ書き方がいちばん先。前に選んだ書き方はその次。
#  72. 記号・絵文字を選んだことも覚える（はーと → ♥）。今までは記号を「言葉ではない」として捨てていて、
#      何回選んでも学習記録に入らなかった。覚えた記号はライブ変換でも文の中でも出る（だいすきはーと → 大好き♥）。
#  73. 区切り直しを覚える。出ていた変換が別の切り方をしていた所で言葉を選ぶと（お前な西に来たの → お前何しに来たの）、
#      「前の言葉 + その読み」ごとに覚えて（学習記録の 〈切:お前〉なに）、同じ並びが来たら同じ切り方にする。
#      文の頭は 〈切:^〉。その場所で選んだ言葉（〈前:…〉）も、切り方が違っても効く。
#  74. かなを、動詞・形容詞の漢字の代わりに選んだとき（かれ ← 枯れ）は、その動詞の漢字を断ったことだけを覚える。
#      今までは かれ → かれ も覚えていて、代名詞の 彼 までかなになっていた。前からある記録も、同じ種類の言葉にだけ効かせる。
#  75. あなたが書いている作品の言葉。setup.sh が、あなたの辞書と学習記録から作品を見つけて（その作品の言葉が 3 つ以上）、
#      その作品の名前・用語を普通の読みで 01-topics.txt に書く。名前が 01- で始まる辞書の言葉は、AI が見たことの無い
#      名前でも「よく使う普通の言葉」と同じ重さで並ぶ（じょうご → 漏瑚 が 上戸 より先。ゆき は 雪 が先で 由基 は次）。
#      設定 [conversion] topic_dictionary で名前を変えられる。
#  76. 直前に書いた言葉を覚える（ディスクには保存しない。Fcitx5 を再起動するまで、最後の 256 語）。
#      確定した文の中の名詞（漢字・カタカナ）は、次に同じ読みが来たとき、同じ種類の言葉の中で少しだけ先になる
#      （講演 と書いた後の こうえん は 講演）。候補から選んだ言葉のほうが強い。
#  77. ライブ変換の直し。
#      ・前に何も無い 1 文字のかなは変換しない（な → 名、は → 葉 と一瞬出るのをやめた。Space では変換できる）。
#      ・文の頭の助詞を下げる決まりを、かなのままの入力（な）には掛けない。
#      ・かなの続きの中の漢字の言葉は、よく漢字で書く言葉（何、私）を先に探す。1 文字の言葉は探さない。
#        文の頭が助詞・助動詞になる入れ替え（な西に）は出さない。入れ替えた文はラティスの値段も入れて比べる。
#      ・短い入力では、ラティスの文を 5 つまで比べる（今までは 2 つ）。
#      ・公式の辞書が「かなのままの言葉」として持っている語（なにしてんの、にし）を単語として使わない。
#        その語が、中の言葉（何・し・てん・の）を隠していた。
#      なにしに → 何しに、なにしてんの → 何してんの。
#  78. Space の候補に、2〜4 番目の文のかなを漢字にした文も足す（選べなかった お前何しに来たの が出る）。
#      動詞の 1 文字（何しに の し）を「意味の無い切り方」として捨てていたのを直した。
#  79. 無変換の英単語を、正しい大文字・小文字で出す。辞書の英字の書き方（全部大文字の言葉は Capital・小文字の形も）を
#      AI に聞いて、前の文に合うものを選ぶ。4 文字以上で全部大文字の書き方は後ろに回す
#      （でぃすこーど → Discord。AI、PC のような略語はそのまま）。
#  80. 選んだ言葉が辞書（ラティス）の普通の言葉のときは、まわりの言葉の判定を受ける
#      （あめ → 飴 を選んだ後でも、明日は雨が降る）。
set -euo pipefail

readonly KZ_VERSION="bc3247c"
readonly PATCH_SHA256="7b1746a3b95baff0e6afe6d5859fe43ecc71fb172b6794826f9bc91779abbede"
readonly WORK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/karukan-kz"

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m==> 注意:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m==> エラー:\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
}

mode=latest
case "${1:-}" in
    "") ;;
    --tested) mode=tested ;;
    --restore) mode=restore ;;
    -h|--help) usage; exit 0 ;;
    *) usage; die "知らないオプションです: $1" ;;
esac

(( EUID != 0 )) || die "root（sudo）では実行しないでください。普段のユーザーのまま実行してください。"
for cmd in pacman makepkg git sha256sum b2sum; do
    command -v "$cmd" >/dev/null || die "$cmd が見つかりません。sudo pacman -S --needed base-devel git で入れてください。"
done

if [[ $mode == restore ]]; then
    command -v paru >/dev/null || die "paru が見つかりません。"
    say "パッチ無しの AUR 版 karukan-git に戻します。途中で karukan-kz-git を削除するか聞かれたら y を押してください。"
    paru -S karukan-git
    exit 0
fi

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

say "パッチを書き出しています（$WORK_DIR）"
cat > karukan-kz.patch <<'PATCH_EOF'
From 249081c4822d88fe17fc7a10bba912a624864d91 Mon Sep 17 00:00:00 2001
From: karukan-patch <noreply@example.invalid>
Date: Sat, 7 Nov 2026 23:12:11 +0900
Subject: [PATCH] =?UTF-8?q?karukan-kz:=20commit=5Fon=5Finput,=20=E7=84=A1?=
 =?UTF-8?q?=E5=A4=89=E6=8F=9B=20kana=20switching,=20shared=20dictionaries,?=
 =?UTF-8?q?=20larger=20dict=20limits,=20word=20swaps,=20exact-only=20and?=
 =?UTF-8?q?=20no-Latin=20options,=20=EF=BC=A0=20character=20lookups,=20lea?=
 =?UTF-8?q?rning=20judged=20in=20context=20(model=20scores),=20counters=20?=
 =?UTF-8?q?after=20numbers,=20chosen-only=20learning,=20word=20frequency,?=
 =?UTF-8?q?=20common=20kanji=20spellings,=20compounds,=20a=20word=20lattic?=
 =?UTF-8?q?e=20ranked=20with=20the=20model,=20phrase-by-phrase=20conversio?=
 =?UTF-8?q?n,=20word-level=20learning=20shared=20by=20all=20windows,=20col?=
 =?UTF-8?q?location=20data=20for=20words=20read=20alike,=20main=20strategy?=
 =?UTF-8?q?=20and=2060-char=20chunks=20by=20default?=
MIME-Version: 1.0
Content-Type: text/plain; charset=UTF-8
Content-Transfer-Encoding: 8bit

Revision 13, on upstream bc3247c:

- what the learning record may do, from the ground up: a pick says how
  a word is written where a word of that kind stands, never that the
  word is wherever its kana turn up. The bonus for a picked word counts
  only among sentences cut into the same words of the same kinds (a
  family, `weigh`): a family stands among the others where its best
  sentence stands without the record. It used to be added per word,
  unconditionally — with a few dozen short picks on record (りょう → 量,
  ち → 血, てん → 転) any reading cut into picks won (ちりょうして →
  ち量して, 27 nats of bonus).
- the kind of a word (`Lattice::kind`): particle/auxiliary, a word that
  leans on another, suffix/prefix, verb, adjective, noun, other. The
  noun picked for て (手) is not how the particle is written; 各 picked
  for かく is not the verb.
- the lattice is searched at the words' own prices: no discount for a
  pick (the picks crowded out everything else — りょういきていえん lost
  領域展延, a registered word, to 量い気展延). The user's spellings are
  put into the candidate sentences instead (`learned_variants`), and a
  sentence with a word of their own is asked about with another word
  in its place (`without_own_words`).
- the model's opinion of a spelling is no evidence for a word the user
  registered, a name of what they write about, a picked word the
  lattice data does not have, or the latest pick for a reading
  (`is_spoken_for`); the latest pick counts 8, older ones 5. A picked
  word of the lattice data is still judged by the words around (飴
  picked, 明日は雨が降る).
- symbols and emoji picked for a reading are learned as words (はーと →
  ♥: `is_learnable_word`, `Origin::Learned` nodes without letters).
  They were dropped as "not a word" and never reached the record.
- a pick against another cut of the kana is recorded with the word
  before it (`record_recut`: 〈切:お前〉なに → 何, `^` at the start of a
  sentence) and counts across families in that place; the word is
  searched 3000 cheaper so the sentence is found again. What was picked
  right after a word (〈前:…〉) counts across families too.
- kana picked over a verb or an adjective in kanji only turns the stem
  down (かれ over 枯れ no longer keeps 彼 in kana); stems apply to
  inflecting words only, the latest stem first.
- topic dictionaries (`[conversion] topic_dictionary`, "01-"): the
  names and terms of what the user writes about, written out by the
  dictionary set from the user's own dictionary and learning record.
  Such a word is priced as an everyday word of middling frequency and
  spoken for (じょうご → 漏瑚 ahead of 上戸; ゆき stays 雪).
- words written a moment ago (`recent`): the nouns of committed text,
  the last 256, kept in memory for the process; +3 among the spellings
  of their kind over the same stretch.
- live conversion: one kana with nothing before it stays as typed; the
  leading-particle mark-down is not applied to kana left as typed (な
  was 名); up to five lattice sentences for short readings; kanji twins
  inside a stretch of kana are taken widest margin first, not of one
  kana, never to a sentence that begins with a particle or an
  auxiliary (な西に), and weighed with the lattice's price; kana
  entries of the system dictionary (なにしてんの, にし) are no words of
  the lattice. なにしに → 何しに, なにしてんの → 何してんの.
- Space lists the kanji twins of the sentences behind the leader too
  (お前何しに来たの could not be picked), and a verb's one kana is no
  "splinter".
- 無変換's English word is the spelling the model thinks likeliest
  among the dictionaries' (all-capital spellings of four letters or
  more also as Capitalized and lowercase, and 4 nats behind): Discord,
  not DISCODE.

Revision 12:

- the user's own dictionary: the files of user_dicts/ whose name starts
  with `[conversion] own_dictionary` ("00-") are the words registered by
  hand. Such a word is weighed as one picked for its reading
  (`Node::own`, `mark_own`): it leads in live conversion and inside a
  sentence, not only at the top of Space's list. One never picked gives
  way where the words around are plainly for another (蜂に刺された).
- a word that is the user's own — registered, or picked and not an
  everyday word among everyday namesakes — is spoken for against any
  other spelling of its stretch (`vouch_for_user_words`): the model's
  27 nats against a name it never read do not count, its opinion of the
  sentence around the word does.
- a pick is compared with what was on screen before Space (the live
  conversion's text): taking the list's first candidate with Enter is a
  choice when live conversion showed something else. It used to teach
  nothing, and live conversion never changed.
- usual kanji spellings (私, 何) no longer fall back to kana after some
  sentences: the kana twins of nouns are also looked for inside a
  stretch of kana the path cut otherwise (なにがし・たい・の; before a
  particle, a pronoun before any word: 何それ), and the margin of the
  commonest spellings is 4 + kanji_preference.
- a sentence that begins with a particle where nothing stands before it
  is marked down by 4 nats (はちじにあう: 八時に会う, not は知事に会う).
- a chunk of live conversion that reached the length cap ends on the
  last phrase before it, not in the middle of a word (`word_cut`):
  …映画を観るこ｜とにしました was converted as 観る子とにしました.
- a registered word never picked does not take the place of a suffix,
  a counter or a number inside the reading (矩形状, not 矩形乗).
- phrases: compound entries of the lattice data (は+いらん, 会議の+資料,
  美しい+花) are taken apart when a conversion is cut into phrases
  (`Lattice::apart`), and a phrase ends after a particle or an adverb
  before a word that stands on its own.
- lists: no sentence that cuts a word in two (い・欄 for いらん), the
  gap measured without the learning bonus, respellings within 10 nats
  (16 for the candidates of one phrase); no dictionary entry whose kana
  do not spell the reading (な〜ん, なァに, 何あに for なに: `misspells`).
- 無変換 cycles ひらがな → カタカナ → the English word (the
  dictionaries' word in Latin letters for the reading) → ひらがな, for
  the composition and for a phrase.
- Ctrl+Shift+V no longer toggles the verbose aux line (it is the
  terminal's paste and passes through); `[display] verbose` remains.

Revision 11:

- collocation data (colloc.bin, built by the dictionary set: for words
  that share their reading with another, how often each stood within two
  content words of every other word in 550 million words of text) tells
  words read alike apart by the words around them. For each stretch the
  candidates write as different words in kanji, a sentence is marked
  down by `[conversion] collocation` (3.0) times how much less the words
  around say for its word than for the best-supported one (differences
  under half a nat and stretches where nothing is supported do not
  count; names and spellings the user picked are not judged). The words
  around are those of the sentence and those already in the text before
  the caret (猫を|かう → 飼う).
- only what is certain counts against a word: a pair the table does not
  list was seen fewer times than the table's threshold, not never, so a
  word is marked down by the most that can be said for it against the
  least that is said for the best-supported one. Two spellings whose
  kanji are the same or part of the other's (観にいく, 観に行く) are one
  word and share their support.
- a word the data cannot speak about (one it does not have, one of a
  kind it does not count: 頃, 事) gives way only where the words around
  are plainly for another (2 nats)
- a kanji twin (revision 10) the words around speak against does not
  take the kana's place; its margin goes to the twins of the same word
  they do not speak against (絵を かく → 描く, not 書く)
- the words near a word are the content words next to it or those
  within two of it, whichever says more for it, in the same sentence
  (the text before the caret counts from its last 。！？); a compound
  noun the data does not have is near other words as the longest word
  it begins with (感謝状: 感謝)
- a phrase of a conversion taken apart is ranked with the phrases after
  it as neighbours too (`rank_between`): [あつい]本を… lists 厚い first
- the first answers are also offered with a word replaced by a namesake
  the words around go with far better, so the model is asked about it
- a verb or adjective left in kana is taken for the kanji the words
  around clearly call for, where the model does not prefer the kana
  (ネクタイを|しめる → 締める; 鼻をかむ stays)
- without colloc.bin, or with collocation = 0, revision 10 unchanged

Revision 10:

- a word lattice (lattice.bin, built by the dictionary set from the Mozc
  open-source dictionary: words with parts of speech and costs, the
  connection matrix, the phrase boundary table) ranks conversions with
  the model: model score − lattice weight · (cost − cheapest) / 500 +
  what the user picked. The candidates are the model's answers, the
  lattice's cheapest sentences and the leader's words respelled. Live
  conversion ranks the same way, so what is shown while typing is what
  Space puts first; without the model (loading, resting) the lattice
  converts alone. `[conversion] lattice = false`, or no lattice.bin,
  gives the revision 9 pipeline unchanged.
- a verb's kanji is not dearer in the lattice than its kana (the kana
  entry stands for every verb read that way), by at most 1000
- the lattice's cheapest sentence with the model's words over the same
  kana is a candidate too (漢字と打ちたいのに: the model's 漢字, the
  lattice's cut), a digit for one or two kana costs 3000 more (のに →
  の2), and a sentence with a word of the user's dictionaries is among
  those the lattice names while typing
- phrase-by-phrase conversion: ← → during conversion take the sentence
  apart into phrases; Space/↓ and Shift+Space/↑ change the focused
  phrase, Shift+← → resize it, Ctrl+1–9 pick by number, 無変換 switches
  its kana, Ctrl+Backspace forgets what was learned for it. The focused
  phrase is highlighted in the preedit (new FFI calls
  karukan_engine_get_preedit_highlight_start/_end).
- learning is by word: a picked word is remembered for its reading, for
  the word it followed (Latin words and numbers too) and, an inflecting
  word, for all its forms (過ぎる once: 過ぎた, 過ぎて); picking the kana
  turns the kanji down in every form. An everyday word with an everyday
  namesake (漢字 / 感じ) holds by less than a name or a spelling, and
  between words the user picked for one reading the model decides.
- one learning record per file for the whole process (each input context
  had a private copy that overwrote the others on save); saved by
  rename; default max_entries 100000 (there is no hard limit)
- kana to kanji by part of speech: words common in kanji lead unasked
  (わたし → 私, なに → 何); kanji_preference covers the other words that
  stand on their own and the second half of compound verbs (食べ過ぎる,
  読み始める), never particles, auxiliaries after て, formal nouns, the
  polite auxiliaries or kanji no longer written (無い, 何処)
- a word of the user's dictionaries stands for kana no dictionary knows:
  the model's made-up katakana is no verdict against it (ふーたお: 胡桃)
- scoring is one decode over a token trie on a kept session: the tokens
  of the prompt are computed once per left context, so context_chars is
  40 by default (was 10)
- the `inspect` request of karukan-imserver shows the lattice's
  sentences, the price of a sentence and the ranking with its parts

Revision 9: the reading cut into words at other places, conjugated forms
from the system dictionary, the user's chosen words as a persona.
Revision 8: word-frequency prior, function words left in kana, common
kanji spellings, compounds, katakana for English answers, the engine's
own record of committed text as left context.

Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>
Claude-Session: https://claude.ai/code/session_01QBa6wktjmCU1vbnc5GNtCs
---
 CLAUDE.md                                     |    2 +-
 docs/configuration.md                         |    4 +-
 docs/persona.md                               |    2 +-
 karukan-engine/src/colloc.rs                  |  330 +++
 karukan-engine/src/dict.rs                    |    6 +-
 karukan-engine/src/kanji/backend.rs           |   25 +
 karukan-engine/src/kanji/llamacpp.rs          |  554 +++++
 karukan-engine/src/lattice.rs                 |  616 ++++++
 karukan-engine/src/learning.rs                |  821 +++++++-
 karukan-engine/src/lib.rs                     |    4 +
 karukan-im/core/config/default.toml           |  111 +-
 karukan-im/core/src/config/settings.rs        |  118 +-
 karukan-im/core/src/core/candidate.rs         |    5 +
 karukan-im/core/src/core/engine/chunk/mod.rs  |   93 +-
 karukan-im/core/src/core/engine/colloc.rs     |  779 +++++++
 karukan-im/core/src/core/engine/conversion.rs |  752 ++++++-
 karukan-im/core/src/core/engine/display.rs    |   25 +-
 karukan-im/core/src/core/engine/init.rs       |  273 ++-
 karukan-im/core/src/core/engine/input.rs      |   10 +-
 karukan-im/core/src/core/engine/inspect.rs    |  103 +
 karukan-im/core/src/core/engine/lattice.rs    | 1449 +++++++++++++
 karukan-im/core/src/core/engine/mod.rs        |   79 +-
 karukan-im/core/src/core/engine/mode.rs       |  165 +-
 karukan-im/core/src/core/engine/model.rs      |   15 +
 karukan-im/core/src/core/engine/phrase.rs     |  680 ++++++
 karukan-im/core/src/core/engine/prefer.rs     | 1800 ++++++++++++++++
 karukan-im/core/src/core/engine/rank.rs       | 1820 +++++++++++++++++
 karukan-im/core/src/core/engine/ranked.rs     |  476 +++++
 karukan-im/core/src/core/engine/recent.rs     |  136 ++
 karukan-im/core/src/core/engine/recut.rs      |  380 ++++
 karukan-im/core/src/core/engine/swap.rs       |  361 ++++
 .../src/core/engine/tests/candidate_window.rs |    4 +-
 .../core/src/core/engine/tests/chunks.rs      |   35 +
 .../core/src/core/engine/tests/colloc.rs      |  558 +++++
 .../src/core/engine/tests/commit_on_input.rs  |  173 ++
 .../core/src/core/engine/tests/conversion.rs  |   16 +-
 .../core/src/core/engine/tests/exact_only.rs  |  194 ++
 .../core/src/core/engine/tests/lattice.rs     |  407 ++++
 .../core/src/core/engine/tests/learning.rs    |   40 +
 karukan-im/core/src/core/engine/tests/mod.rs  |   17 +-
 .../core/src/core/engine/tests/muhenkan.rs    |  179 ++
 .../core/src/core/engine/tests/overload.rs    |    4 +-
 karukan-im/core/src/core/engine/tests/own.rs  |  359 ++++
 .../core/src/core/engine/tests/persona.rs     |   20 +-
 .../core/src/core/engine/tests/phrase.rs      |  314 +++
 .../core/src/core/engine/tests/predictive.rs  |   44 +-
 .../core/src/core/engine/tests/prefer.rs      | 1391 +++++++++++++
 karukan-im/core/src/core/engine/tests/rank.rs |  675 ++++++
 .../core/src/core/engine/tests/record.rs      |  332 +++
 .../core/src/core/engine/tests/rewriter.rs    |    4 +-
 .../src/core/engine/tests/shared_dicts.rs     |   75 +
 .../src/core/engine/tests/source_filter.rs    |   40 +-
 .../src/core/engine/tests/user_dict_order.rs  |   78 +
 .../core/src/core/engine/tests/width.rs       |    8 +-
 .../core/src/core/engine/tests/word_swap.rs   |   61 +
 karukan-im/core/src/core/engine/types.rs      |   71 +-
 karukan-im/core/src/core/keycode.rs           |    2 +
 karukan-im/core/src/server/mod.rs             |    8 +
 .../fcitx5/fcitx5-addon/src/karukan.cpp       |   21 +-
 karukan-im/fcitx5/include/karukan.h           |    8 +
 karukan-im/fcitx5/src/ffi/mod.rs              |   23 +
 karukan-im/fcitx5/src/ffi/query.rs            |   18 +
 karukan-im/fcitx5/src/ffi/tests.rs            |    2 +-
 63 files changed, 16919 insertions(+), 256 deletions(-)
 create mode 100644 karukan-engine/src/colloc.rs
 create mode 100644 karukan-engine/src/lattice.rs
 create mode 100644 karukan-im/core/src/core/engine/colloc.rs
 create mode 100644 karukan-im/core/src/core/engine/inspect.rs
 create mode 100644 karukan-im/core/src/core/engine/lattice.rs
 create mode 100644 karukan-im/core/src/core/engine/phrase.rs
 create mode 100644 karukan-im/core/src/core/engine/prefer.rs
 create mode 100644 karukan-im/core/src/core/engine/rank.rs
 create mode 100644 karukan-im/core/src/core/engine/ranked.rs
 create mode 100644 karukan-im/core/src/core/engine/recent.rs
 create mode 100644 karukan-im/core/src/core/engine/recut.rs
 create mode 100644 karukan-im/core/src/core/engine/swap.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/colloc.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/commit_on_input.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/exact_only.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/lattice.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/muhenkan.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/own.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/phrase.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/prefer.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/rank.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/record.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/shared_dicts.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/user_dict_order.rs
 create mode 100644 karukan-im/core/src/core/engine/tests/word_swap.rs

diff --git a/CLAUDE.md b/CLAUDE.md
index 4055599..2e1fe6b 100644
--- a/CLAUDE.md
+++ b/CLAUDE.md
@@ -202,7 +202,7 @@ The engine-internal `InputMode::Alphabet` (entered via Shift+letter on Linux/fci
 - Live conversion (auto-suggest) splits the composing buffer into internal chunks of at most `chunk_chars` reading chars (default 30). Splitting bounds each model call and freezes settled text: once a boundary is behind the caret that chunk's reading and lctx no longer change, so it stays a cache hit and its display stops flickering. Chunks are internal — the user sees one continuous preedit
 - Chunk boundaries (`group_chunks`) open at the length cap, at a manual break (Ctrl+J → `insert_chunk_break`; boundaries live in `chunk_breaks` as reading positions, shift with edits via `edit_with_chunk_breaks`, and are cleared when the composition ends), and around non-Japanese chars (`is_japanese`: hiragana, katakana incl. `ー`, and kanji are Japanese; the middle dot `・` is special-cased as non-Japanese). A chunk containing Japanese keeps marks up to `chunk_symbols` (default 1) so 「おい、お前だよ」 keeps converting as one unit instead of freezing a premature 「老、」; digits up to `chunk_digits` (default 0, so digits stay out of the model — it hallucinates on digit runs, dropping or duplicating figures), filled greedily like the symbol budget, so the digits that fit ride along and the rest open the next chunk; and alphabet chars up to `chunk_alphabets` (default 0, so latin text stays passthrough and the unfired romaji tail — the `d` in 「わせだd」 — never reaches the model as part of the reading). A chunk with no Japanese is exempt from both caps and never reaches the model
 - `chunked_auto_suggest` re-chunks the whole buffer from scratch on every keystroke and re-runs every chunk through `run_kana_kanji_conversion`, which caches results in an LRU keyed by the computation itself — (katakana reading, lctx, model role, beam width) rather than by the requesting strategy, so strategies sharing a computation share its entry (`ParallelBeam` is exactly a main-greedy plus a light-beam entry, and its halves are the same ones `MainModelOnly` / `LightModelBeam` compute). Unchanged chunks are cache hits and only chunks whose reading or left context changed reach the model (a middle edit therefore reconverts the chunks to its right with their updated lctx). Each chunk's left context (lctx) is the editor surrounding text plus the converted text of the preceding chunks, truncated to `context_chars`. A whitespace-only lctx is noise, not context — a terminal or code editor reports the indentation before the caret, and a lone Shift+Space chunk is blank — so it is dropped to empty at both doors (`set_surrounding_context` for the editor side, `lctx_for` for the combined result), which keeps it out of the model, out of the cache key, and off the verbose `lctx:` line
-- The aux line is quiet by default — mode, state, reading, candidate source, page. Both states show the same reading field, the caret's chunk with a `used/max` fill counter (「わせだd 3/30」, `0/30` right after a manual break, making the cut visible): the conversion line calls the composing line's own `aux_reading` (`conversion_reading`), so Space adds the conversion's fields instead of replacing what typing reported, and the chunk is split from the buffer on demand rather than read off `self.chunks` — typing inside a filtered view suppresses the suggestion, which clears the grid. A view that passes its own text (a predictive entry's 「query → reading」) keeps it and only takes the counter. The mode indicator leads the conversion line too (`[A][変換:🤖]`), since a candidate window is open for keystrokes (typing refines, Shift+letter switches to direct input) and nothing else would say which mode is in force. Ctrl+Shift+V (`toggle_verbose`, `[display] verbose` to start that way) adds the debug details, re-rendering the current state's line on the spot: the chunk is swapped for the beam span, labelled 🎯 and counted against `beam_chars` (`🎯 うえ 2/8`), plus inference timing, the model that ran, and the lctx handed to it (`conversion_chunk_reading`; the learning/dictionary views and a selected predictive candidate keep the plain reading, since neither is beamed as a span). `[display] candidate_window = "conversion"` withholds the whole composing window, candidates and aux line both since the aux is drawn in it, so the first window is the one Space opens: applied once at the tail of `process_key` (`hide_candidate_window`), which also empties `shown_suggestions` so Ctrl+digit has nothing to select; the emoji picker is exempt. User-facing doc: `docs/chunking.md`, `docs/configuration.md`
+- The aux line is quiet by default — mode, state, reading, candidate source, page. Both states show the same reading field, the caret's chunk with a `used/max` fill counter (「わせだd 3/30」, `0/30` right after a manual break, making the cut visible): the conversion line calls the composing line's own `aux_reading` (`conversion_reading`), so Space adds the conversion's fields instead of replacing what typing reported, and the chunk is split from the buffer on demand rather than read off `self.chunks` — typing inside a filtered view suppresses the suggestion, which clears the grid. A view that passes its own text (a predictive entry's 「query → reading」) keeps it and only takes the counter. The mode indicator leads the conversion line too (`[A][変換:🤖]`), since a candidate window is open for keystrokes (typing refines, Shift+letter switches to direct input) and nothing else would say which mode is in force. `[display] verbose` adds the debug details (there is no shortcut for it: Ctrl+Shift+V is the terminal's paste and passes through): the chunk is swapped for the beam span, labelled 🎯 and counted against `beam_chars` (`🎯 うえ 2/8`), plus inference timing, the model that ran, and the lctx handed to it (`conversion_chunk_reading`; the learning/dictionary views and a selected predictive candidate keep the plain reading, since neither is beamed as a span). `[display] candidate_window = "conversion"` withholds the whole composing window, candidates and aux line both since the aux is drawn in it, so the first window is the one Space opens: applied once at the tail of `process_key` (`hide_candidate_window`), which also empties `shown_suggestions` so Ctrl+digit has nothing to select; the emoji picker is exempt. User-facing doc: `docs/chunking.md`, `docs/configuration.md`
 - Dictionary lookup during composing/conversion is exact match plus predictive (prefix-extending) matches: readings that start with the typed reading surface as extra candidates (2+ typed chars required; up to 3 in the composing suggestion list, uncapped in the paged conversion list), ranked by `score + 500·ln(50·remaining_chars)` — dictionary scores are -500·log(p) costs, so longer completions are demoted on the same scale. Predictive candidates carry their full reading so committing records under the right key. While a romaji tail is unresolved, prediction is narrowed to the kana that tail can become (わせ + `d` keeps わせだ… and drops わせり…; a tail that cannot become kana suppresses prediction)
 - Conversion persona: `[conversion] persona` in config.toml (free keywords, e.g. 「プログラミング」) is prepended to every model lctx as `{persona} {ctx}` inside `run_kana_kanji_conversion` in model.rs (one space, so the persona never fuses with the context into a single word) — the single model entry point, so live chunks and Space conversion both carry it and it participates in the conversion cache key. It is normalized once in `with_config` (NFKC, trimmed, last 25 chars — `PERSONA_CHARS`), so `config.persona` is exactly what the model receives and what the verbose aux shows: it is debug information like the lctx, so the quiet line omits it and verbose mode appends it to the mode indicator (`⚡[あ]P:プログラミング`) while the `lctx:` field stays the chunk context without it. Measured end to end on the shipped models: 「プログラミング」 pulls loanwords toward properly cased English at top-1 (くろーど → Claude, らすと → Rust), an English `programming` toward lowercase spelling (claude, last) — which is why the shipped example is the Japanese one. User-facing doc: `docs/persona.md`. The config key is `persona` because "profile" is reserved for planned per-user profile switching (separate model/learning cache/user dicts/persona per profile)
 - Single-kanji conversion is a rewriter (`SingleKanjiRewriter`, in `default_chain` after the symbol/number/emoji lookups and before the width/case variants): the whole reading as one kanji (たか → 高, 嵩, 鷹, …), exact match against the file's readings, so its rows are ordinary `CandidateSource::Rewriter` candidates near the tail of the mixed list and of the Ctrl+R view (behind the kana pair, ahead of the half-width katakana), with no source, cycle stop, or mode handling of their own. The data is `karukan-engine/data/single_kanji.yml`, one entry per kanji (`char`, `readings: [..]`, optional `description`): bootstrapped once by `scripts/single_kanji_porter.py` and hand-maintained since (the porter refuses to overwrite it), so there is no per-reading rank — for one reading the entries higher in the file come out first, and a kanji listed twice is merged. The note (`高の異体字`) is attached in `settle_candidates` (`single_kanji_description`), the funnel every list passes through — mixed, composing suggestions, source views — so the same kanji carries it from any source even though the dedup drops the rewriter row. Single kanji the user has committed before, under any reading, move up in order of use (`rank_by_use`, scores summed per surface by `LearningCache::surface_scores`), so 高 committed as こう heads the たか list; the ranking stays inside the single-kanji rows — `SingleKanjiRewriter` declares itself a catalog (`Rewriter::is_catalog`) and `RewriterChain::rewrite_ranked` ranks only such rewriters' rows — so ﾀｶ and the symbols keep the chain's order. Not ported: the noun-prefix insertion that needs segments and POS. User-facing doc: `docs/single-kanji.md`
diff --git a/docs/configuration.md b/docs/configuration.md
index fa52ec1..72175eb 100644
--- a/docs/configuration.md
+++ b/docs/configuration.md
@@ -116,12 +116,12 @@ candidate_window = "always"     # "conversion" にすると Space で変換を
 
 ```toml
 [display]
-verbose = false                 # 補助テキストに詳細を出す（Ctrl+Shift+V で切替）
+verbose = false                 # 補助テキストに詳細を出す
 ```
 
 補助テキストには既定では、変換に必要な情報だけが表示されます。入力モード、入力の状態、編集中の Chunk の読みと文字数カウンタ、選択中の候補がどこから来たか、候補のページ番号です。入力中と変換中で同じ形式です（[Chunking](chunking.md) 参照）。
 
-開発や設定の調整で内部の動きを確認したいときは、`Ctrl+Shift+V` で詳細表示に切り替えます。押した時点で表示が変わります（起動時から有効にするには `[display] verbose = true`）。詳細表示では次の情報が加わります。
+開発や設定の調整で内部の動きを確認したいときは、`[display] verbose = true` で詳細表示にします（`Ctrl+Shift+V` での切り替えは、端末の貼り付けと同じキーなのでやめました）。詳細表示では次の情報が加わります。
 
 | 項目 | 例 | 読み方 |
 |------|-----|--------|
diff --git a/docs/persona.md b/docs/persona.md
index 8cafb0b..00f2363 100644
--- a/docs/persona.md
+++ b/docs/persona.md
@@ -22,4 +22,4 @@ persona = "プログラミング"
 
 ## 設定したペルソナの確認
 
-`Ctrl+Shift+V` の詳細表示（[設定](configuration.md#詳細表示verbose) 参照）で、補助テキストのモード表示にモデルへ渡している値が付きます（例: `⚡[あ]P:プログラミング`）。通常の表示には出ません。
+`[display] verbose = true` の詳細表示（[設定](configuration.md#詳細表示verbose) 参照）で、補助テキストのモード表示にモデルへ渡している値が付きます（例: `⚡[あ]P:プログラミング`）。通常の表示には出ません。
diff --git a/karukan-engine/src/colloc.rs b/karukan-engine/src/colloc.rs
new file mode 100644
index 0000000..882cf3b
--- /dev/null
+++ b/karukan-engine/src/colloc.rs
@@ -0,0 +1,330 @@
+//! Collocation data: how often two words stand near each other in real
+//! text, against how often they would by chance.
+//!
+//! The neural model picks between words that are read alike by the
+//! sentence as a whole, and is often right; but 熱い本 for あついほん
+//! reads well enough to it. That 厚い goes with 本, 箸 with 食べる and 橋
+//! with 渡る is plain counting: this data has, for words that share their
+//! reading with another word, the number of times each stood within two
+//! content words of every other word in a few hundred million words of
+//! text (built into `colloc.bin` by the dictionary set's
+//! `tools/build_colloc.py`).
+//!
+//! A word is named by its key (see the IME's `rank` module): a noun by its
+//! spelling, an inflecting word by its kanji stem (渡っ, 渡る, 渡れ:
+//! 渡〜).
+//!
+//! File layout (little endian):
+//!
+//! ```text
+//! magic "KZCOL\x01\0\0", u64 tokens, u64 pair_instances, u32 n_keys, n_pairs, keys_len, fewest
+//! key_off  u32 * (n_keys + 1)
+//! count    u32 * n_keys     occurrences; top bit set: has a namesake
+//! pairs    u64 * n_pairs    (a << 32 | b), a < b key indices, sorted
+//! pair_ct  u32 * n_pairs
+//! keys     UTF-8, sorted by their bytes
+//! ```
+//!
+//! `fewest`: pairs seen fewer times than this are not in the table (0 or
+//! 1: every pair seen is).
+
+use std::path::Path;
+
+use anyhow::{Context, Result, bail};
+
+const MAGIC: &[u8; 8] = b"KZCOL\x01\0\0";
+const NAMESAKE: u32 = 1 << 31;
+/// Added to the count seen and the count expected by chance: with little
+/// text about two words, nothing is said about them.
+const SMOOTHING: f64 = 1.0;
+/// The most a pair says for or against itself.
+const MAX_FOR: f32 = 6.0;
+const MAX_AGAINST: f32 = -4.0;
+
+/// The loaded collocation data.
+pub struct CollocData {
+    tokens: u64,
+    pair_instances: u64,
+    /// Pairs seen fewer times than this are not in the table.
+    fewest: u32,
+    key_off: Vec<u32>,
+    counts: Vec<u32>,
+    pairs: Vec<u64>,
+    pair_counts: Vec<u32>,
+    keys: Vec<u8>,
+}
+
+impl CollocData {
+    /// Read a `colloc.bin`.
+    pub fn load(path: impl AsRef<Path>) -> Result<Self> {
+        let path = path.as_ref();
+        let bytes = std::fs::read(path).with_context(|| format!("reading {}", path.display()))?;
+        Self::from_bytes(&bytes).with_context(|| format!("parsing {}", path.display()))
+    }
+
+    /// Parse the bytes of a `colloc.bin`.
+    pub fn from_bytes(bytes: &[u8]) -> Result<Self> {
+        if bytes.len() < 40 || &bytes[..8] != MAGIC {
+            bail!("not a collocation file of this version");
+        }
+        let u64_at = |at: usize| u64::from_le_bytes(bytes[at..at + 8].try_into().unwrap());
+        let u32_at = |at: usize| u32::from_le_bytes(bytes[at..at + 4].try_into().unwrap());
+        let (tokens, pair_instances) = (u64_at(8), u64_at(16));
+        let (n_keys, n_pairs, keys_len, fewest) = (
+            u32_at(24) as usize,
+            u32_at(28) as usize,
+            u32_at(32) as usize,
+            u32_at(36),
+        );
+        let mut at: usize = 40;
+        let mut take = |len: usize| -> Result<&[u8]> {
+            let end = at
+                .checked_add(len)
+                .filter(|end| *end <= bytes.len())
+                .context("truncated collocation file")?;
+            let part = &bytes[at..end];
+            at = end;
+            Ok(part)
+        };
+        let u32s = |part: &[u8]| -> Vec<u32> {
+            part.chunks_exact(4)
+                .map(|c| u32::from_le_bytes(c.try_into().unwrap()))
+                .collect()
+        };
+        let key_off = u32s(take((n_keys + 1) * 4)?);
+        let counts = u32s(take(n_keys * 4)?);
+        let pairs: Vec<u64> = take(n_pairs * 8)?
+            .chunks_exact(8)
+            .map(|c| u64::from_le_bytes(c.try_into().unwrap()))
+            .collect();
+        let pair_counts = u32s(take(n_pairs * 4)?);
+        let keys = take(keys_len)?.to_vec();
+        if key_off.last().copied().unwrap_or(0) as usize != keys.len()
+            || key_off.windows(2).any(|w| w[0] > w[1])
+            || pairs.windows(2).any(|w| w[0] >= w[1])
+        {
+            bail!("inconsistent collocation file");
+        }
+        Ok(Self {
+            tokens,
+            pair_instances,
+            fewest,
+            key_off,
+            counts,
+            pairs,
+            pair_counts,
+            keys,
+        })
+    }
+
+    /// Data from tables, for tests: `(key, occurrences, has a namesake)`
+    /// and `(key, key, times seen together)`. Every pair seen is taken
+    /// to be listed (see `leaving_out_under`).
+    pub fn from_tables(
+        tokens: u64,
+        pair_instances: u64,
+        words: &[(&str, u32, bool)],
+        together: &[(&str, &str, u32)],
+    ) -> Self {
+        let mut words: Vec<(&str, u32, bool)> = words.to_vec();
+        words.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()));
+        let mut key_off = vec![0u32];
+        let mut keys = Vec::new();
+        let mut counts = Vec::new();
+        for (key, count, namesake) in &words {
+            keys.extend_from_slice(key.as_bytes());
+            key_off.push(keys.len() as u32);
+            counts.push(*count | if *namesake { NAMESAKE } else { 0 });
+        }
+        let mut data = Self {
+            tokens,
+            pair_instances,
+            fewest: 1,
+            key_off,
+            counts,
+            pairs: Vec::new(),
+            pair_counts: Vec::new(),
+            keys,
+        };
+        let mut pairs: Vec<(u64, u32)> = together
+            .iter()
+            .map(|(a, b, count)| {
+                let (a, b) = (data.id(a).unwrap(), data.id(b).unwrap());
+                (Self::pair(a, b), *count)
+            })
+            .collect();
+        pairs.sort();
+        data.pairs = pairs.iter().map(|p| p.0).collect();
+        data.pair_counts = pairs.iter().map(|p| p.1).collect();
+        data
+    }
+
+    /// The same data as a table that lists only pairs seen `fewest` times
+    /// or more, for tests.
+    pub fn leaving_out_under(mut self, fewest: u32) -> Self {
+        self.fewest = fewest;
+        self
+    }
+
+    fn key(&self, id: usize) -> &[u8] {
+        &self.keys[self.key_off[id] as usize..self.key_off[id + 1] as usize]
+    }
+
+    fn pair(a: u32, b: u32) -> u64 {
+        let (a, b) = if a < b { (a, b) } else { (b, a) };
+        (a as u64) << 32 | b as u64
+    }
+
+    /// The number of words the data knows.
+    pub fn len(&self) -> usize {
+        self.counts.len()
+    }
+
+    /// Whether the data is empty.
+    pub fn is_empty(&self) -> bool {
+        self.counts.is_empty()
+    }
+
+    /// The index of a word, by its key.
+    pub fn id(&self, key: &str) -> Option<u32> {
+        let (mut lo, mut hi) = (0, self.len());
+        while lo < hi {
+            let mid = (lo + hi) / 2;
+            match self.key(mid).cmp(key.as_bytes()) {
+                std::cmp::Ordering::Less => lo = mid + 1,
+                std::cmp::Ordering::Greater => hi = mid,
+                std::cmp::Ordering::Equal => return Some(mid as u32),
+            }
+        }
+        None
+    }
+
+    /// Whether a word shares its reading with another word: only for
+    /// those were the pairs counted.
+    pub fn has_namesake(&self, id: u32) -> bool {
+        self.counts[id as usize] & NAMESAKE != 0
+    }
+
+    /// How many times two words were seen together; `None` for a pair
+    /// that is not in the table.
+    pub fn together(&self, a: u32, b: u32) -> Option<u32> {
+        self.pairs
+            .binary_search(&Self::pair(a, b))
+            .ok()
+            .map(|at| self.pair_counts[at])
+    }
+
+    /// What the text says about two words standing near each other: the
+    /// logarithm of how many times more often than by chance they do
+    /// (negative: less often) — at the least and at the most. (0, 0) for
+    /// the same word twice and where the data did not count (neither
+    /// word has a namesake).
+    ///
+    /// The two differ for a pair that is not in the table: it was seen
+    /// fewer than `fewest` times, anything from never to `fewest - 1`
+    /// times. Of two frequent words that says they avoid each other; of
+    /// two rare ones it says nothing, and they may well belong together.
+    pub fn affinity(&self, a: u32, b: u32) -> (f32, f32) {
+        if a == b || !(self.has_namesake(a) || self.has_namesake(b)) || self.tokens == 0 {
+            return (0.0, 0.0);
+        }
+        let count = |id: u32| (self.counts[id as usize] & !NAMESAKE) as f64;
+        let tokens = self.tokens as f64;
+        let by_chance = 2.0 * self.pair_instances as f64 * count(a) * count(b) / (tokens * tokens);
+        let of = |seen: f64| {
+            (((seen + SMOOTHING) / (by_chance + SMOOTHING)).ln() as f32).clamp(MAX_AGAINST, MAX_FOR)
+        };
+        match self.together(a, b) {
+            Some(seen) => (of(seen as f64), of(seen as f64)),
+            None => (of(0.0), of(self.fewest.saturating_sub(1) as f64)),
+        }
+    }
+}
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn data() -> CollocData {
+        CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[
+                ("厚〜", 500, true),
+                ("熱〜", 800, true),
+                ("本", 5000, true),
+                ("茶", 300, false),
+                ("机", 400, false),
+            ],
+            &[("厚〜", "本", 60), ("熱〜", "茶", 40)],
+        )
+    }
+
+    #[test]
+    fn words_seen_together_have_an_affinity_and_strangers_none() {
+        let data = data();
+        let id = |key: &str| data.id(key).unwrap();
+        assert_eq!(data.together(id("本"), id("厚〜")), Some(60));
+        // 厚い and 本: 10 pairs by chance, 60 seen.
+        let thick = data.affinity(id("厚〜"), id("本"));
+        assert!((thick.0 - (61.0f32 / 11.0).ln()).abs() < 1e-4, "{thick:?}");
+        assert_eq!(thick.0, thick.1);
+        // 熱い and 本: 16 by chance, none seen.
+        let hot = data.affinity(id("熱〜"), id("本"));
+        assert!((hot.0 - (1.0f32 / 17.0).ln()).abs() < 1e-4, "{hot:?}");
+        assert_eq!(hot.0, hot.1);
+        // Neither word has a namesake: nothing was counted, nothing said.
+        assert_eq!(data.affinity(id("茶"), id("机")), (0.0, 0.0));
+        assert_eq!(data.affinity(id("本"), id("本")), (0.0, 0.0));
+        assert!(data.id("紙").is_none());
+    }
+
+    #[test]
+    fn a_pair_left_out_of_the_table_was_seen_less_than_the_fewest_listed() {
+        let id = |key: &str| data().id(key).unwrap();
+        let (hot, book, tea) = (id("熱〜"), id("本"), id("茶"));
+        // 16 by chance and not listed. With pairs under 30 left out, it
+        // was seen anything from never to 29 times: from far less than
+        // chance to nearly twice as often.
+        let (least, most) = data().leaving_out_under(30).affinity(hot, book);
+        assert!((least - (1.0f32 / 17.0).ln()).abs() < 1e-4, "{least}");
+        assert!((most - (30.0f32 / 17.0).ln()).abs() < 1e-4, "{most}");
+        // With pairs under 10 left out, 9 times at most: less than chance
+        // either way.
+        let data = data().leaving_out_under(10);
+        let (_, most) = data.affinity(hot, book);
+        assert!((most - (10.0f32 / 17.0).ln()).abs() < 1e-4, "{most}");
+        // A listed pair is what it is.
+        let hot_tea = data.affinity(hot, tea);
+        assert!(hot_tea.0 > 3.0 && hot_tea.0 == hot_tea.1, "{hot_tea:?}");
+    }
+
+    #[test]
+    fn the_file_layout_round_trips() {
+        let data = data();
+        let mut bytes = Vec::new();
+        bytes.extend_from_slice(MAGIC);
+        bytes.extend_from_slice(&data.tokens.to_le_bytes());
+        bytes.extend_from_slice(&data.pair_instances.to_le_bytes());
+        for n in [data.len(), data.pairs.len(), data.keys.len(), 30] {
+            bytes.extend_from_slice(&(n as u32).to_le_bytes());
+        }
+        for v in data.key_off.iter().chain(&data.counts) {
+            bytes.extend_from_slice(&v.to_le_bytes());
+        }
+        for v in &data.pairs {
+            bytes.extend_from_slice(&v.to_le_bytes());
+        }
+        for v in &data.pair_counts {
+            bytes.extend_from_slice(&v.to_le_bytes());
+        }
+        bytes.extend_from_slice(&data.keys);
+        let read = CollocData::from_bytes(&bytes).unwrap();
+        let id = |key: &str| read.id(key).unwrap();
+        assert_eq!(read.together(id("熱〜"), id("茶")), Some(40));
+        assert_eq!(read.fewest, 30);
+        assert!(read.has_namesake(id("本")) && !read.has_namesake(id("茶")));
+        assert!(CollocData::from_bytes(&bytes[..bytes.len() - 1]).is_err());
+        assert!(CollocData::from_bytes(b"KZLAT").is_err());
+    }
+}
diff --git a/karukan-engine/src/dict.rs b/karukan-engine/src/dict.rs
index ed6a857..25c2a94 100644
--- a/karukan-engine/src/dict.rs
+++ b/karukan-engine/src/dict.rs
@@ -212,7 +212,9 @@ impl Dictionary {
         // Trie
         r.read_exact(&mut buf4)?;
         let trie_len = u32::from_le_bytes(buf4) as usize;
-        const MAX_TRIE_LEN: usize = 100 * 1024 * 1024; // 100 MB
+        // Sanity caps against a corrupt header, sized for a system dictionary
+        // extended with large vocabularies (Wikipedia, NEologd, ...).
+        const MAX_TRIE_LEN: usize = 1024 * 1024 * 1024; // 1 GiB
         if trie_len > MAX_TRIE_LEN {
             return Err(DictError::Format(format!(
                 "trie_len too large: {} (max {})",
@@ -225,7 +227,7 @@ impl Dictionary {
         // Entries
         r.read_exact(&mut buf4)?;
         let num_entries = u32::from_le_bytes(buf4) as usize;
-        const MAX_ENTRIES: usize = 10_000_000;
+        const MAX_ENTRIES: usize = 50_000_000;
         if num_entries > MAX_ENTRIES {
             return Err(DictError::Format(format!(
                 "num_entries too large: {} (max {})",
diff --git a/karukan-engine/src/kanji/backend.rs b/karukan-engine/src/kanji/backend.rs
index b2c58c5..2c69345 100644
--- a/karukan-engine/src/kanji/backend.rs
+++ b/karukan-engine/src/kanji/backend.rs
@@ -168,6 +168,31 @@ impl KanaKanjiConverter {
         Ok(candidates)
     }
 
+    /// Log-probability of each of `surfaces` as the conversion of `reading`
+    /// after `context` — how plausible the model itself finds a spelling it
+    /// did not necessarily propose. Higher is likelier; comparable between
+    /// surfaces of the same reading and context.
+    pub fn score(&self, reading: &str, context: &str, surfaces: &[&str]) -> Result<Vec<f32>> {
+        let katakana = hiragana_to_katakana(reading);
+        let prompt = build_jinen_prompt(&katakana, context);
+        let prompt_tokens = self.model.tokenize(&prompt)?;
+        let mut continuations = Vec::with_capacity(surfaces.len());
+        for surface in surfaces {
+            // Tokenized together with the prompt, as the model saw it in
+            // training; a tokenizer that merges across the boundary falls
+            // back to the surface alone.
+            let full = self
+                .model
+                .tokenize(&format!("{prompt}{}", normalize_nfkc(surface)))?;
+            continuations.push(match full.strip_prefix(prompt_tokens.as_slice()) {
+                Some(rest) => rest.to_vec(),
+                None => self.model.tokenize(&normalize_nfkc(surface))?,
+            });
+        }
+        self.model
+            .score_continuations(&prompt_tokens, &continuations)
+    }
+
     /// Get a human-readable model name for display
     pub fn model_display_name(&self) -> &str {
         &self.display_name
diff --git a/karukan-engine/src/kanji/llamacpp.rs b/karukan-engine/src/kanji/llamacpp.rs
index 2837ccf..45b87c8 100644
--- a/karukan-engine/src/kanji/llamacpp.rs
+++ b/karukan-engine/src/kanji/llamacpp.rs
@@ -123,6 +123,38 @@ struct GreedySession {
 // moving a context between threads when calls are serialized.
 unsafe impl Send for GreedySession {}
 
+/// How many continuations and how many KV cells the scoring session is
+/// built for. A call that needs more is scored on a context of its own.
+const SCORE_SESSION_SEQS: usize = 112;
+const SCORE_SESSION_CELLS: u32 = 1024;
+
+/// KV state the scoring path carries between calls
+/// ([`LlamaCppModel::score_continuations`]): a persistent context whose
+/// sequence 0 holds the last prompt. While a reading is typed the prompt
+/// grows at its tail and its left context stays, so the next call only
+/// decodes the tokens past the common prefix — with a long left context
+/// that is most of the prompt saved on every keystroke.
+struct ScoreSession {
+    /// Borrows the model next to it in [`LoadedModel`], like the greedy
+    /// session's context.
+    ctx: LlamaContext<'static>,
+    /// The prompt cached in sequence 0 at positions `0..prompt.len()`.
+    prompt: Vec<LlamaToken>,
+    n_threads: u32,
+}
+
+// SAFETY: as for `GreedySession` — only touched behind its mutex.
+unsafe impl Send for ScoreSession {}
+
+/// A token of the trie the continuations of one scoring call are laid out
+/// as: its depth below the prompt and the continuations that pass through
+/// it.
+struct TrieNode {
+    token: LlamaToken,
+    depth: usize,
+    sequences: Vec<i32>,
+}
+
 /// Whether a conversion given `deadline` has run out of time. Asked between
 /// decode calls — a call in progress cannot be interrupted, so a conversion
 /// overruns its deadline by at most one of them.
@@ -198,6 +230,8 @@ struct LoadedModel {
     /// one per field. Declared before `model` so it drops first — its
     /// context borrows the model next to it.
     greedy_session: Mutex<Option<GreedySession>>,
+    /// Persistent context for scoring, shared and ordered the same way.
+    score_session: Mutex<Option<ScoreSession>>,
     /// Never replaced after construction: `greedy_session` borrows it, and
     /// the `Arc` this struct lives in keeps its address stable.
     model: LlamaModel,
@@ -329,6 +363,7 @@ impl LlamaCppModel {
 
         Ok(LoadedModel {
             greedy_session: Mutex::new(None),
+            score_session: Mutex::new(None),
             model,
             tokenizer,
             special_token_ids,
@@ -1199,6 +1234,395 @@ impl LlamaCppModel {
         Ok(generated)
     }
 
+    /// Log-probability the model gives each of `continuations` (plus the
+    /// end-of-output token) as the text following `prompt`: forced decoding.
+    /// Higher is likelier; values are comparable between continuations of
+    /// one prompt.
+    ///
+    /// Everything is evaluated in one decode call. What a call costs is
+    /// mostly fixed — it streams every weight of the model through memory
+    /// whether it carries one token or twenty — so the prompt and all the
+    /// continuations go into a single batch: the prompt's tokens belong to
+    /// every sequence, and the continuations are laid out as a trie, each
+    /// token of it evaluated once and belonging to every continuation that
+    /// begins with the tokens up to it (the candidates of one reading are
+    /// mostly one sentence with a word respelled, so they share most of
+    /// their tokens). Within a batch a token attends to the earlier
+    /// positions of its own sequence, which is exactly its path in the
+    /// trie.
+    ///
+    /// The call runs on a persistent context when it fits it
+    /// ([`ScoreSession`]): the prompt of the previous call stays cached,
+    /// and only what the new prompt adds behind their common prefix is
+    /// decoded with the trie.
+    pub fn score_continuations(
+        &self,
+        prompt: &[LlamaToken],
+        continuations: &[Vec<LlamaToken>],
+    ) -> Result<Vec<f32>> {
+        if prompt.is_empty() || continuations.is_empty() {
+            return Ok(vec![f32::NEG_INFINITY; continuations.len()]);
+        }
+        // The trie: per node its token, its depth, and the continuations
+        // that pass through it.
+        let mut nodes: Vec<TrieNode> = Vec::new();
+        let mut children: HashMap<(usize, i32), usize> = HashMap::new();
+        for (k, continuation) in continuations.iter().enumerate() {
+            // usize::MAX stands for the root (the prompt).
+            let mut parent = usize::MAX;
+            for (depth, &token) in continuation.iter().enumerate() {
+                let next = nodes.len();
+                let at = *children.entry((parent, token.0)).or_insert(next);
+                if at == next {
+                    nodes.push(TrieNode {
+                        token,
+                        depth,
+                        sequences: Vec::new(),
+                    });
+                }
+                nodes[at].sequences.push(k as i32);
+                parent = at;
+            }
+        }
+        // On the session when the call fits it: the prompt's cached prefix
+        // is not decoded again. A session that fails is dropped — its
+        // cache is in an unknown state — and the call is scored afresh.
+        if continuations.len() < SCORE_SESSION_SEQS
+            && prompt.len() + nodes.len() + BATCH_HEADROOM <= SCORE_SESSION_CELLS as usize
+        {
+            let mut guard = self
+                .shared
+                .score_session
+                .lock()
+                .unwrap_or_else(|e| e.into_inner());
+            if guard
+                .as_ref()
+                .is_some_and(|session| session.n_threads != self.n_threads)
+            {
+                *guard = None;
+            }
+            if guard.is_none() {
+                *guard = self.new_score_session().ok();
+            }
+            if let Some(session) = guard.as_mut() {
+                match self.score_on_session(session, prompt, continuations, &nodes) {
+                    Ok(scores) => return Ok(scores),
+                    Err(_) => *guard = None,
+                }
+            }
+        }
+        self.score_afresh(prompt, continuations, &nodes)
+    }
+
+    fn new_score_session(&self) -> Result<ScoreSession> {
+        let params = self
+            .context_params_with_n_ctx(SCORE_SESSION_CELLS)
+            .with_kv_unified(true)
+            .with_n_seq_max(SCORE_SESSION_SEQS as u32)
+            .with_n_batch(SCORE_SESSION_CELLS)
+            .with_n_ubatch(SCORE_SESSION_CELLS);
+        let ctx = self.new_context(params)?;
+        // SAFETY: as in `new_greedy_session` — the session is stored only
+        // in the `LoadedModel` whose model the context borrows, in a field
+        // declared before it.
+        let ctx: LlamaContext<'static> = unsafe { std::mem::transmute(ctx) };
+        Ok(ScoreSession {
+            ctx,
+            prompt: Vec::new(),
+            n_threads: self.n_threads,
+        })
+    }
+
+    /// The log-probability of every continuation from the logits of one
+    /// decoded batch: `first_row` is the batch row of the prompt's last
+    /// token, the trie's nodes follow in order from `node_row`.
+    fn scores_from_rows(
+        &self,
+        ctx: &LlamaContext<'_>,
+        continuations: &[Vec<LlamaToken>],
+        nodes: &[TrieNode],
+        first_row: usize,
+        node_row: usize,
+    ) -> Vec<f32> {
+        let vocab_size = self.shared.model.n_vocab() as usize;
+        let eos = self.shared.model.vocab().eos();
+        // The log-sum-exp over the vocabulary is the costly part, so each
+        // row is normalised once, however many continuations ask about it.
+        let normalised = |row: usize| -> (&[f32], f32) {
+            let logits = ctx.get_logits_ith(row as i32);
+            let logits = &logits[..vocab_size.min(logits.len())];
+            let max = logits.iter().cloned().fold(f32::NEG_INFINITY, f32::max);
+            let lse = logits.iter().map(|&x| (x - max).exp()).sum::<f32>().ln() + max;
+            (logits, lse)
+        };
+        let pick = |(logits, lse): (&[f32], f32), target: LlamaToken| -> f32 {
+            logits
+                .get(target.0 as usize)
+                .map_or(f32::NEG_INFINITY, |&t| t - lse)
+        };
+        // The prompt's last position predicts each continuation's first
+        // token; a trie node's row predicts the token after it on a path
+        // (the end of output after the last).
+        let first = normalised(first_row);
+        let mut scores: Vec<f32> = continuations
+            .iter()
+            .map(|c| pick(first, c.first().copied().unwrap_or(eos)))
+            .collect();
+        for (at, node) in nodes.iter().enumerate() {
+            let row = normalised(node_row + at);
+            for &k in &node.sequences {
+                let k = k as usize;
+                let target = continuations[k].get(node.depth + 1).copied().unwrap_or(eos);
+                scores[k] += pick(row, target);
+            }
+        }
+        scores
+    }
+
+    /// Score on the persistent session: sequence 0 keeps the prompt, the
+    /// continuations use sequences 1.. for the length of the call.
+    fn score_on_session(
+        &self,
+        session: &mut ScoreSession,
+        prompt: &[LlamaToken],
+        continuations: &[Vec<LlamaToken>],
+        nodes: &[TrieNode],
+    ) -> Result<Vec<f32>> {
+        let n = prompt.len();
+        let n_seq = continuations.len();
+        let common = common_prefix_len(&session.prompt, prompt);
+        // The last prompt token is decoded again in any case: its logits
+        // are needed and a context keeps only the last batch's.
+        let start = common.min(n - 1);
+        // Invalid until the call has gone through.
+        session.prompt.clear();
+        session
+            .ctx
+            .clear_kv_cache_seq(Some(0), Some(start as u32), None)
+            .map_err(inference_err)?;
+        for k in 1..=n_seq {
+            session
+                .ctx
+                .clear_kv_cache_seq(Some(k as u32), None, None)
+                .map_err(inference_err)?;
+            if start > 0 {
+                session
+                    .ctx
+                    .copy_kv_cache_seq(0, k as i32, Some(0), Some(start as u32))
+                    .map_err(inference_err)?;
+            }
+        }
+        let mut batch = LlamaBatch::new(
+            n - start + nodes.len() + BATCH_HEADROOM,
+            (n_seq + 1).try_into().unwrap_or(i32::MAX),
+        );
+        let everyone: Vec<i32> = (0..=n_seq as i32).collect();
+        for (i, &token) in prompt.iter().enumerate().skip(start) {
+            batch
+                .add(token, i as i32, &everyone, i + 1 == n)
+                .map_err(inference_err)?;
+        }
+        for node in nodes {
+            let sequences: Vec<i32> = node.sequences.iter().map(|k| k + 1).collect();
+            batch
+                .add(node.token, (n + node.depth) as i32, &sequences, true)
+                .map_err(inference_err)?;
+        }
+        session.ctx.decode(&mut batch).map_err(inference_err)?;
+        let scores =
+            self.scores_from_rows(&session.ctx, continuations, nodes, n - 1 - start, n - start);
+        // The continuations go; the prompt stays in sequence 0.
+        for k in 1..=n_seq {
+            session
+                .ctx
+                .clear_kv_cache_seq(Some(k as u32), None, None)
+                .map_err(inference_err)?;
+        }
+        session.prompt = prompt.to_vec();
+        Ok(scores)
+    }
+
+    /// Score on a context of its own: prompt and trie in one batch.
+    fn score_afresh(
+        &self,
+        prompt: &[LlamaToken],
+        continuations: &[Vec<LlamaToken>],
+        nodes: &[TrieNode],
+    ) -> Result<Vec<f32>> {
+        let n_seq = continuations.len();
+        let rows = prompt.len() + nodes.len();
+        // One batch, never split (a split batch would decode a token before
+        // the tokens it attends to), in one unified KV buffer: a token
+        // shared by several sequences is then one cell tagged with all of
+        // them.
+        let batch_cap = rows + BATCH_HEADROOM;
+        let n_ctx = (batch_cap as u32).max(self.n_ctx);
+        let mut ctx = self.new_context(
+            self.context_params_with_n_ctx(n_ctx)
+                .with_kv_unified(true)
+                .with_n_seq_max(n_seq.try_into().unwrap_or(u32::MAX))
+                .with_n_batch(batch_cap as u32)
+                .with_n_ubatch(batch_cap as u32),
+        )?;
+        let mut batch = LlamaBatch::new(batch_cap, n_seq.try_into().unwrap_or(i32::MAX));
+        let everyone: Vec<i32> = (0..n_seq as i32).collect();
+        for (i, &token) in prompt.iter().enumerate() {
+            // Only the prompt's last position predicts something asked
+            // about: every continuation's first token.
+            batch
+                .add(token, i as i32, &everyone, i + 1 == prompt.len())
+                .map_err(inference_err)?;
+        }
+        for node in nodes {
+            batch
+                .add(
+                    node.token,
+                    (prompt.len() + node.depth) as i32,
+                    &node.sequences,
+                    true,
+                )
+                .map_err(inference_err)?;
+        }
+        ctx.decode(&mut batch).map_err(inference_err)?;
+        Ok(self.scores_from_rows(&ctx, continuations, nodes, prompt.len() - 1, prompt.len()))
+    }
+
+    /// Log-probability the model gives each of `continuations` (plus the
+    /// end-of-output token) as the text following `prompt`: forced decoding.
+    /// The prompt is evaluated once and its KV cache shared by every
+    /// continuation, and so are the tokens a continuation begins with when
+    /// the first continuation begins with them too: put the sentence the
+    /// others are variations of first. Higher is likelier; values are
+    /// comparable between continuations of one prompt.
+    #[cfg(test)]
+    pub(crate) fn score_continuations_stepwise(
+        &self,
+        prompt: &[LlamaToken],
+        continuations: &[Vec<LlamaToken>],
+    ) -> Result<Vec<f32>> {
+        if prompt.is_empty() || continuations.is_empty() {
+            return Ok(vec![f32::NEG_INFINITY; continuations.len()]);
+        }
+        let n_seq = continuations.len() + 1;
+        let total: usize = continuations.iter().map(Vec::len).sum();
+        // One row per sequence is reserved, and neither decode may be split
+        // (a split batch couples the sequences).
+        let batch_cap = prompt.len().max(total).max(n_seq) + BATCH_HEADROOM;
+        let n_ctx = ((prompt.len() + total + BATCH_HEADROOM) as u32).max(self.n_ctx);
+        // One unified KV buffer (as in the beam search): sharing the prompt
+        // with a continuation then only tags the prompt's cells, where
+        // separate streams would copy the whole K/V buffer every time.
+        let mut ctx = self.new_context(
+            self.context_params_with_n_ctx(n_ctx)
+                .with_kv_unified(true)
+                .with_n_seq_max(n_seq.try_into().unwrap_or(u32::MAX))
+                .with_n_batch(batch_cap as u32)
+                .with_n_ubatch(batch_cap as u32),
+        )?;
+        let vocab_size = self.shared.model.n_vocab() as usize;
+        let eos = self.shared.model.vocab().eos();
+        let log_prob = |logits: &[f32], target: LlamaToken| -> f32 {
+            let logits = &logits[..vocab_size.min(logits.len())];
+            let Some(&t) = logits.get(target.0 as usize) else {
+                return f32::NEG_INFINITY;
+            };
+            let max = logits.iter().cloned().fold(f32::NEG_INFINITY, f32::max);
+            let lse = logits.iter().map(|&x| (x - max).exp()).sum::<f32>().ln() + max;
+            t - lse
+        };
+
+        // The prompt, once, in sequence 0: its last position predicts every
+        // continuation's first token.
+        let mut batch = LlamaBatch::new(batch_cap, 1);
+        self.add_input_tokens(&mut batch, prompt)?;
+        ctx.decode(&mut batch).map_err(inference_err)?;
+        let mut scores: Vec<f32> = {
+            let logits = ctx.get_logits_ith(prompt.len() as i32 - 1);
+            continuations
+                .iter()
+                .map(|c| log_prob(logits, c.first().copied().unwrap_or(eos)))
+                .collect()
+        };
+        if total == 0 {
+            return Ok(scores);
+        }
+
+        // The first continuation — the sentence the others are variations
+        // of — in sequence 1 on top of the shared prompt.
+        let reference = &continuations[0];
+        batch.clear();
+        if !reference.is_empty() {
+            ctx.copy_kv_cache_seq(0, 1, None, None)
+                .map_err(inference_err)?;
+            for (j, &token) in reference.iter().enumerate() {
+                batch
+                    .add(token, (prompt.len() + j) as i32, &[1], true)
+                    .map_err(inference_err)?;
+            }
+            ctx.decode(&mut batch).map_err(inference_err)?;
+        }
+        // What the reference's row `j` says about a token following its
+        // first `j + 1` tokens.
+        let mut shared_prefix: Vec<f32> = Vec::with_capacity(reference.len());
+        for (j, _) in reference.iter().enumerate() {
+            let target = reference.get(j + 1).copied().unwrap_or(eos);
+            let step = log_prob(ctx.get_logits_ith(j as i32), target);
+            scores[0] += step;
+            shared_prefix.push(step);
+        }
+
+        // Every other continuation starts like the reference for a while
+        // (one word of a sentence respelled): those tokens are not decoded
+        // again. Their cells are shared with the reference's sequence, their
+        // log-probabilities are the reference's, and the reference's row
+        // before the first different token predicts that token.
+        let mut tails: Vec<(usize, usize)> = Vec::new();
+        for (k, continuation) in continuations.iter().enumerate().skip(1) {
+            let same = continuation
+                .iter()
+                .zip(reference)
+                .take_while(|(a, b)| a == b)
+                .count();
+            if same > 0 {
+                // Predictions of tokens 1..same, then of the token at `same`
+                // (the end of output when there is none).
+                scores[k] += shared_prefix[..same - 1].iter().sum::<f32>();
+                let next = continuation.get(same).copied().unwrap_or(eos);
+                scores[k] += log_prob(ctx.get_logits_ith(same as i32 - 1), next);
+            }
+            if same < continuation.len() {
+                tails.push((k, same));
+            }
+        }
+        if tails.is_empty() {
+            return Ok(scores);
+        }
+        batch.clear();
+        let mut rows: Vec<(usize, LlamaToken)> = Vec::new();
+        for &(k, same) in &tails {
+            let continuation = &continuations[k];
+            let seq = (k + 1) as i32;
+            ctx.copy_kv_cache_seq(0, seq, None, None)
+                .map_err(inference_err)?;
+            if same > 0 {
+                let from = prompt.len() as u32;
+                ctx.copy_kv_cache_seq(1, seq, Some(from), Some(from + same as u32))
+                    .map_err(inference_err)?;
+            }
+            for (j, &token) in continuation.iter().enumerate().skip(same) {
+                batch
+                    .add(token, (prompt.len() + j) as i32, &[seq], true)
+                    .map_err(inference_err)?;
+                rows.push((k, continuation.get(j + 1).copied().unwrap_or(eos)));
+            }
+        }
+        ctx.decode(&mut batch).map_err(inference_err)?;
+        for (row, (k, target)) in rows.into_iter().enumerate() {
+            scores[k] += log_prob(ctx.get_logits_ith(row as i32), target);
+        }
+        Ok(scores)
+    }
+
     /// Get the EOS token ID from the model
     pub fn eos_token_id(&self) -> LlamaToken {
         self.shared.model.vocab().eos()
@@ -1344,6 +1768,136 @@ mod beam_search_tests {
         model.tokenize(&prompt).expect("tokenize failed")
     }
 
+    /// Scoring everything in one decode call over a token trie must give
+    /// the numbers of scoring step by step (prompt, reference, tails): if
+    /// a shared token attended to the wrong cells, or a row were read for
+    /// the wrong continuation, the two would differ by whole units, not by
+    /// the hundredths that batched kernels round differently.
+    #[test]
+    fn scoring_in_one_call_matches_scoring_step_by_step() {
+        let Some(model) = load_model() else {
+            eprintln!("model unavailable, skipping");
+            return;
+        };
+        let cases: [(&str, &str, &[&str]); 5] = [
+            ("カンジ", "", &["漢字", "感じ", "幹事", "かんじ", "カンジ"]),
+            (
+                "カンジニゼンゼンナラナイノ",
+                "変換が",
+                &[
+                    "感じに全然ならないの",
+                    "漢字に全然ならないの",
+                    "感じにぜんぜんならないの",
+                    "漢字に全然鳴らないの",
+                ],
+            ),
+            ("キョウハイイテンキデスネ", "", &["今日はいい天気ですね"]),
+            (
+                "ムノウスギル",
+                "あまりにも",
+                &[
+                    "無能すぎる",
+                    "無能過ぎる",
+                    "無脳すぎる",
+                    "むのうすぎる",
+                    "無能過ぎる",
+                ],
+            ),
+            ("サイ", "18", &["歳", "才", "再", ""]),
+        ];
+        for (katakana, context, surfaces) in cases {
+            let prompt = build_jinen_prompt(katakana, context);
+            let prompt_tokens = model.tokenize(&prompt).expect("tokenize failed");
+            let continuations: Vec<Vec<LlamaToken>> = surfaces
+                .iter()
+                .map(|surface| {
+                    let full = model.tokenize(&format!("{prompt}{surface}")).unwrap();
+                    full.strip_prefix(prompt_tokens.as_slice())
+                        .map(<[LlamaToken]>::to_vec)
+                        .unwrap_or_else(|| model.tokenize(surface).unwrap())
+                })
+                .collect();
+            let at_once = model
+                .score_continuations(&prompt_tokens, &continuations)
+                .expect("score failed");
+            let stepwise = model
+                .score_continuations_stepwise(&prompt_tokens, &continuations)
+                .expect("score failed");
+            assert_eq!(at_once.len(), surfaces.len());
+            for ((surface, a), b) in surfaces.iter().zip(&at_once).zip(&stepwise) {
+                assert!(
+                    (a - b).abs() < 0.25,
+                    "{katakana} → {surface}: {a} at once, {b} step by step"
+                );
+            }
+            // The same continuation twice scores the same.
+            if surfaces.len() == 5 && surfaces[1] == surfaces[4] {
+                assert!((at_once[1] - at_once[4]).abs() < 1e-4);
+            }
+        }
+    }
+
+    /// The scoring session keeps the prompt between calls: whatever the
+    /// previous call was — a shorter reading, a longer one, another
+    /// context, more continuations than the session holds — a call must
+    /// score as it would on a fresh context.
+    #[test]
+    fn the_scoring_session_scores_as_a_fresh_context_does() {
+        let Some(model) = load_model() else {
+            eprintln!("model unavailable, skipping");
+            return;
+        };
+        let many: Vec<String> = (0..130).map(|n| format!("漢字{n}")).collect();
+        let many: Vec<&str> = many.iter().map(String::as_str).collect();
+        // Typing かんじにならない after a context, then other contexts,
+        // a backspace, and a call too large for the session.
+        let calls: Vec<(&str, &str, Vec<&str>)> = vec![
+            ("カ", "変換が", vec!["か", "蚊", "可"]),
+            ("カン", "変換が", vec!["缶", "感", "かん"]),
+            ("カンジ", "変換が", vec!["漢字", "感じ", "幹事"]),
+            ("カンジニ", "変換が", vec!["漢字に", "感じに"]),
+            (
+                "カンジニナラナイ",
+                "変換が",
+                vec!["漢字にならない", "感じにならない", "漢字に鳴らない"],
+            ),
+            ("カンジニナラ", "変換が", vec!["漢字になら", "感じになら"]),
+            ("カンジ", "", vec!["漢字", "感じ"]),
+            ("カンジ", "いい", vec!["漢字", "感じ"]),
+            ("カンジ", "変換が", many),
+            ("カンジ", "変換が", vec!["漢字", "感じ", "幹事"]),
+            ("サイ", "18", vec!["歳", "才", ""]),
+        ];
+        for (katakana, context, surfaces) in calls {
+            let prompt = build_jinen_prompt(katakana, context);
+            let prompt_tokens = model.tokenize(&prompt).expect("tokenize failed");
+            let continuations: Vec<Vec<LlamaToken>> = surfaces
+                .iter()
+                .map(|surface| {
+                    let full = model.tokenize(&format!("{prompt}{surface}")).unwrap();
+                    full.strip_prefix(prompt_tokens.as_slice())
+                        .map(<[LlamaToken]>::to_vec)
+                        .unwrap_or_else(|| model.tokenize(surface).unwrap())
+                })
+                .collect();
+            let session = model
+                .score_continuations(&prompt_tokens, &continuations)
+                .expect("score failed");
+            let fresh = model
+                .score_continuations_stepwise(&prompt_tokens, &continuations)
+                .expect("score failed");
+            for ((surface, a), b) in surfaces.iter().zip(&session).zip(&fresh) {
+                // Rounding differences add up over the tokens of a far-
+                // fetched continuation (a score of -46): a hundredth of
+                // the score on top of the quarter nat.
+                assert!(
+                    (a - b).abs() < 0.25 + 0.01 * b.abs(),
+                    "{context}|{katakana} → {surface}: {a} on the session, {b} afresh"
+                );
+            }
+        }
+    }
+
     /// The KV-cache-reusing beam search must pick the same candidates as the
     /// reference that re-prefills a fresh context for every beam at every step.
     /// This is the guard that makes the optimization a pure speedup: if the
diff --git a/karukan-engine/src/lattice.rs b/karukan-engine/src/lattice.rs
new file mode 100644
index 0000000..2c20046
--- /dev/null
+++ b/karukan-engine/src/lattice.rs
@@ -0,0 +1,616 @@
+//! Word lattice data: words with a part-of-speech id on either side and a
+//! cost, and the cost of putting one id after another.
+//!
+//! This is the data of a classical kana-kanji converter (Mozc's
+//! open-source dictionary, built into `lattice.bin` by the dictionary
+//! set's `tools/build_lattice.py`). The neural model reads a sentence as a
+//! whole and usually knows best, but it has no notion of what is a word:
+//! it can write かんじとうちたいのに as 漢字倒置帯の2. The lattice knows
+//! words and which kinds of word follow which, and nothing else — the two
+//! are used together (see the IME's `lattice` module).
+//!
+//! File layout (little endian), see `tools/build_lattice.py`:
+//!
+//! ```text
+//! magic "KZLAT\x02\0\0", u32 n_ids, n_keys, n_entries, keys_len, surfaces_len, features_len
+//! conn      i16 * n_ids * n_ids   cost of left.rid -> right.lid
+//! prefix    u16 * n_ids           cost of starting the input with this id
+//! suffix    u16 * n_ids           cost of ending the input with this id
+//! boundary  bits n_ids * n_ids    1 = a phrase ends between left.rid and right.lid
+//! feat_off  u32 * (n_ids + 1)
+//! features  part-of-speech names ("名詞,一般,*,*,*,*,*")
+//! key_off   u32 * (n_keys + 1)
+//! ent_start u32 * (n_keys + 1)
+//! entries   n_entries * (u16 lid, u16 rid, i16 cost, u16 surface_len, u32 surface_off)
+//! keys      readings, sorted by their UTF-8 bytes
+//! surfaces  spellings
+//! ```
+
+use std::path::Path;
+
+use anyhow::{Context, Result, bail};
+
+const MAGIC: &[u8; 8] = b"KZLAT\x02\0\0";
+const ENTRY_BYTES: usize = 12;
+
+/// What kind of word an id is, as bit flags.
+pub mod pos {
+    /// 助詞・助動詞: never starts a phrase, written in kana.
+    pub const FUNCTION: u16 = 1 << 0;
+    /// 非自立・接尾 verbs and adjectives, 非自立 nouns (こと, すぎる):
+    /// kana or kanji is a matter of the writer's style.
+    pub const BOUND: u16 = 1 << 1;
+    /// 名詞,接尾
+    pub const SUFFIX: u16 = 1 << 2;
+    /// 接頭詞
+    pub const PREFIX: u16 = 1 << 3;
+    /// 動詞・形容詞・助動詞
+    pub const INFLECTS: u16 = 1 << 4;
+    /// 名詞,数
+    pub const NUMBER: u16 = 1 << 5;
+    /// 記号
+    pub const SYMBOL: u16 = 1 << 6;
+    /// 名詞,固有名詞
+    pub const PROPER: u16 = 1 << 7;
+    /// A word that stands on its own: none of the above kinds of
+    /// dependent word.
+    pub const CONTENT: u16 = 1 << 8;
+    /// 名詞 of any kind
+    pub const NOUN: u16 = 1 << 10;
+    /// フィラー・感動詞・その他
+    pub const FILLER: u16 = 1 << 11;
+    /// 動詞 (自立)
+    pub const VERB: u16 = 1 << 12;
+    /// 形容詞 (自立)
+    pub const ADJECTIVE: u16 = 1 << 13;
+}
+
+/// The flags of a part-of-speech name.
+pub fn flags_of(feature: &str) -> u16 {
+    let mut p: Vec<&str> = feature.split(',').collect();
+    p.resize(7, "*");
+    let mut f = 0;
+    if matches!(p[0], "助詞" | "助動詞") {
+        f |= pos::FUNCTION;
+    }
+    let dependent = matches!(p[1], "非自立" | "接尾");
+    if (matches!(p[0], "動詞" | "形容詞") && dependent) || (p[0] == "名詞" && p[1] == "非自立")
+    {
+        f |= pos::BOUND;
+    }
+    if p[0] == "名詞" && p[1] == "接尾" {
+        f |= pos::SUFFIX;
+    }
+    if p[0] == "接頭詞" {
+        f |= pos::PREFIX;
+    }
+    if matches!(p[0], "動詞" | "形容詞" | "助動詞") {
+        f |= pos::INFLECTS;
+    }
+    if p[0] == "動詞" && !dependent {
+        f |= pos::VERB;
+    }
+    if p[0] == "形容詞" && !dependent {
+        f |= pos::ADJECTIVE;
+    }
+    if p[0] == "名詞" {
+        f |= pos::NOUN;
+        if p[1] == "数" {
+            f |= pos::NUMBER;
+        }
+        if p[1] == "固有名詞" {
+            f |= pos::PROPER;
+        }
+    }
+    if p[0] == "記号" {
+        f |= pos::SYMBOL;
+    }
+    if matches!(p[0], "フィラー" | "感動詞" | "その他") {
+        f |= pos::FILLER;
+    }
+    if f & (pos::FUNCTION | pos::BOUND | pos::SUFFIX | pos::PREFIX | pos::SYMBOL) == 0
+        && p[0] != "BOS/EOS"
+    {
+        f |= pos::CONTENT;
+    }
+    f
+}
+
+/// Ids the converter gives to words the data does not hold.
+#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
+pub struct SpecialIds {
+    /// 名詞,一般
+    pub noun: u16,
+    /// 名詞,固有名詞,一般
+    pub proper: u16,
+    /// 名詞,数,アラビア数字
+    pub number: u16,
+    /// 記号,一般
+    pub symbol: u16,
+    /// 記号,アルファベット
+    pub alphabet: u16,
+    /// 名詞,サ変接続
+    pub sahen: u16,
+    /// 名詞,接尾,助数詞 (falls back to `noun` when the data has none)
+    pub counter: u16,
+}
+
+/// A word of the lattice data.
+#[derive(Debug, Clone, Copy, PartialEq, Eq)]
+pub struct LatticeWord<'a> {
+    pub lid: u16,
+    pub rid: u16,
+    pub cost: i16,
+    pub surface: &'a str,
+}
+
+/// The lattice data, loaded into memory.
+pub struct LatticeData {
+    n: usize,
+    conn: Vec<i16>,
+    flags: Vec<u16>,
+    prefix: Vec<u16>,
+    suffix: Vec<u16>,
+    boundary: Vec<u8>,
+    features: Vec<String>,
+    key_off: Vec<u32>,
+    ent_start: Vec<u32>,
+    entries: Vec<u8>,
+    keys: Vec<u8>,
+    surfaces: Vec<u8>,
+    special: SpecialIds,
+}
+
+impl std::fmt::Debug for LatticeData {
+    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
+        f.debug_struct("LatticeData")
+            .field("ids", &self.n)
+            .field("readings", &(self.key_off.len().saturating_sub(1)))
+            .field("words", &(self.entries.len() / ENTRY_BYTES))
+            .finish()
+    }
+}
+
+fn u32s(bytes: &[u8]) -> Vec<u32> {
+    bytes
+        .chunks_exact(4)
+        .map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]))
+        .collect()
+}
+
+fn u16s(bytes: &[u8]) -> Vec<u16> {
+    bytes
+        .chunks_exact(2)
+        .map(|b| u16::from_le_bytes([b[0], b[1]]))
+        .collect()
+}
+
+impl LatticeData {
+    /// Load `lattice.bin`.
+    pub fn load(path: impl AsRef<Path>) -> Result<Self> {
+        let path = path.as_ref();
+        let bytes = std::fs::read(path).with_context(|| format!("reading {}", path.display()))?;
+        Self::from_bytes(&bytes).with_context(|| format!("parsing {}", path.display()))
+    }
+
+    /// Parse the bytes of a `lattice.bin`.
+    pub fn from_bytes(bytes: &[u8]) -> Result<Self> {
+        if bytes.len() < 32 || &bytes[..8] != MAGIC {
+            bail!("not a lattice file of this version");
+        }
+        let head = u32s(&bytes[8..32]);
+        let (n, n_keys, n_entries) = (head[0] as usize, head[1] as usize, head[2] as usize);
+        let (keys_len, surfaces_len, features_len) =
+            (head[3] as usize, head[4] as usize, head[5] as usize);
+        let mut at: usize = 32;
+        let mut take = |len: usize| -> Result<&[u8]> {
+            let end = at
+                .checked_add(len)
+                .filter(|end| *end <= bytes.len())
+                .context("lattice file is cut short")?;
+            let part = &bytes[at..end];
+            at = end;
+            Ok(part)
+        };
+        let conn: Vec<i16> = take(n * n * 2)?
+            .chunks_exact(2)
+            .map(|b| i16::from_le_bytes([b[0], b[1]]))
+            .collect();
+        let prefix = u16s(take(n * 2)?);
+        let suffix = u16s(take(n * 2)?);
+        let boundary = take((n * n).div_ceil(8))?.to_vec();
+        let feat_off = u32s(take((n + 1) * 4)?);
+        let feat_blob = take(features_len)?;
+        let mut features = Vec::with_capacity(n);
+        for pair in feat_off.windows(2) {
+            let part = feat_blob
+                .get(pair[0] as usize..pair[1] as usize)
+                .context("bad feature offsets")?;
+            features.push(std::str::from_utf8(part)?.to_string());
+        }
+        let key_off = u32s(take((n_keys + 1) * 4)?);
+        let ent_start = u32s(take((n_keys + 1) * 4)?);
+        let entries = take(n_entries * ENTRY_BYTES)?.to_vec();
+        let keys = take(keys_len)?.to_vec();
+        let surfaces = take(surfaces_len)?.to_vec();
+        if key_off.last().copied() != Some(keys_len as u32)
+            || ent_start.last().copied() != Some(n_entries as u32)
+        {
+            bail!("lattice file index does not match its tables");
+        }
+        std::str::from_utf8(&keys).context("readings are not UTF-8")?;
+        std::str::from_utf8(&surfaces).context("spellings are not UTF-8")?;
+        Ok(Self::assemble(Parts {
+            conn,
+            prefix,
+            suffix,
+            boundary,
+            features,
+            key_off,
+            ent_start,
+            entries,
+            keys,
+            surfaces,
+        }))
+    }
+
+    fn assemble(parts: Parts) -> Self {
+        let n = parts.features.len();
+        let flags: Vec<u16> = parts.features.iter().map(|f| flags_of(f)).collect();
+        let find = |name: &str| -> u16 {
+            parts.features.iter().position(|f| f == name).unwrap_or(0) as u16
+        };
+        let special = SpecialIds {
+            noun: find("名詞,一般,*,*,*,*,*"),
+            proper: find("名詞,固有名詞,一般,*,*,*,*"),
+            number: find("名詞,数,アラビア数字,*,*,*,*"),
+            symbol: find("記号,一般,*,*,*,*,*"),
+            alphabet: find("記号,アルファベット,*,*,*,*,*"),
+            sahen: find("名詞,サ変接続,*,*,*,*,*"),
+            counter: match find("名詞,接尾,助数詞,*,*,*,*") {
+                0 => find("名詞,一般,*,*,*,*,*"),
+                id => id,
+            },
+        };
+        Self {
+            n,
+            conn: parts.conn,
+            flags,
+            prefix: parts.prefix,
+            suffix: parts.suffix,
+            boundary: parts.boundary,
+            features: parts.features,
+            key_off: parts.key_off,
+            ent_start: parts.ent_start,
+            entries: parts.entries,
+            keys: parts.keys,
+            surfaces: parts.surfaces,
+            special,
+        }
+    }
+
+    /// A small lattice for tests: part-of-speech names (id 0 must be
+    /// `BOS/EOS`), the connection cost of every pair, where a phrase ends,
+    /// and words `(reading, lid, rid, cost, surface)`.
+    pub fn from_tables(
+        features: &[&str],
+        connection: impl Fn(u16, u16) -> i16,
+        is_boundary: impl Fn(u16, u16) -> bool,
+        words: &[(&str, u16, u16, i16, &str)],
+    ) -> Self {
+        let n = features.len();
+        let mut conn = vec![0i16; n * n];
+        let mut boundary = vec![0u8; (n * n).div_ceil(8)];
+        for rid in 0..n {
+            for lid in 0..n {
+                conn[rid * n + lid] = connection(rid as u16, lid as u16);
+                if rid == 0 || lid == 0 || is_boundary(rid as u16, lid as u16) {
+                    boundary[(rid * n + lid) >> 3] |= 1 << ((rid * n + lid) & 7);
+                }
+            }
+        }
+        let mut sorted: Vec<&(&str, u16, u16, i16, &str)> = words.iter().collect();
+        sorted.sort_by(|a, b| a.0.as_bytes().cmp(b.0.as_bytes()).then(a.3.cmp(&b.3)));
+        let mut key_off = Vec::new();
+        let mut ent_start = Vec::new();
+        let mut entries = Vec::new();
+        let mut keys = Vec::new();
+        let mut surfaces = Vec::new();
+        let mut last: Option<&str> = None;
+        for (count, (reading, lid, rid, cost, surface)) in sorted.iter().enumerate() {
+            if last != Some(*reading) {
+                key_off.push(keys.len() as u32);
+                ent_start.push(count as u32);
+                keys.extend_from_slice(reading.as_bytes());
+                last = Some(*reading);
+            }
+            entries.extend_from_slice(&lid.to_le_bytes());
+            entries.extend_from_slice(&rid.to_le_bytes());
+            entries.extend_from_slice(&cost.to_le_bytes());
+            entries.extend_from_slice(&(surface.len() as u16).to_le_bytes());
+            entries.extend_from_slice(&(surfaces.len() as u32).to_le_bytes());
+            surfaces.extend_from_slice(surface.as_bytes());
+        }
+        key_off.push(keys.len() as u32);
+        ent_start.push(sorted.len() as u32);
+        Self::assemble(Parts {
+            conn,
+            prefix: vec![0; n],
+            suffix: vec![0; n],
+            boundary,
+            features: features.iter().map(|f| f.to_string()).collect(),
+            key_off,
+            ent_start,
+            entries,
+            keys,
+            surfaces,
+        })
+    }
+
+    /// How many ids there are.
+    pub fn ids(&self) -> usize {
+        self.n
+    }
+
+    /// The ids for words the data does not hold.
+    pub fn special(&self) -> SpecialIds {
+        self.special
+    }
+
+    /// The cost of a word with left id `lid` following one with right id
+    /// `rid` (0 is the beginning and the end of the input).
+    #[inline]
+    pub fn connection(&self, rid: u16, lid: u16) -> i32 {
+        self.conn
+            .get(rid as usize * self.n + lid as usize)
+            .copied()
+            .unwrap_or(0) as i32
+    }
+
+    /// Whether a phrase (文節) ends between a word with right id `rid` and
+    /// a following word with left id `lid`.
+    #[inline]
+    pub fn is_boundary(&self, rid: u16, lid: u16) -> bool {
+        let at = rid as usize * self.n + lid as usize;
+        self.boundary
+            .get(at >> 3)
+            .is_none_or(|byte| byte & (1 << (at & 7)) != 0)
+    }
+
+    /// The kind of word an id is (see [`pos`]).
+    #[inline]
+    pub fn flags(&self, id: u16) -> u16 {
+        self.flags.get(id as usize).copied().unwrap_or(0)
+    }
+
+    /// The part-of-speech name of an id.
+    pub fn feature(&self, id: u16) -> &str {
+        self.features.get(id as usize).map_or("", String::as_str)
+    }
+
+    /// The cost of starting the input with a word of left id `lid`.
+    pub fn prefix_penalty(&self, lid: u16) -> i32 {
+        self.prefix.get(lid as usize).copied().unwrap_or(0) as i32
+    }
+
+    /// The cost of ending the input with a word of right id `rid`.
+    pub fn suffix_penalty(&self, rid: u16) -> i32 {
+        self.suffix.get(rid as usize).copied().unwrap_or(0) as i32
+    }
+
+    fn key(&self, at: usize) -> &[u8] {
+        &self.keys[self.key_off[at] as usize..self.key_off[at + 1] as usize]
+    }
+
+    fn entry(&self, at: usize) -> LatticeWord<'_> {
+        let e = &self.entries[at * ENTRY_BYTES..(at + 1) * ENTRY_BYTES];
+        let len = u16::from_le_bytes([e[6], e[7]]) as usize;
+        let off = u32::from_le_bytes([e[8], e[9], e[10], e[11]]) as usize;
+        LatticeWord {
+            lid: u16::from_le_bytes([e[0], e[1]]),
+            rid: u16::from_le_bytes([e[2], e[3]]),
+            cost: i16::from_le_bytes([e[4], e[5]]),
+            // Checked as a whole at load time; entries point at whole
+            // spellings.
+            surface: std::str::from_utf8(self.surfaces.get(off..off + len).unwrap_or(&[]))
+                .unwrap_or(""),
+        }
+    }
+
+    /// The words that read exactly `reading`, cheapest first.
+    pub fn lookup(&self, reading: &str) -> impl Iterator<Item = LatticeWord<'_>> {
+        let keys = self.key_off.len().saturating_sub(1);
+        let wanted = reading.as_bytes();
+        let (mut lo, mut hi) = (0usize, keys);
+        while lo < hi {
+            let mid = (lo + hi) / 2;
+            if self.key(mid) < wanted {
+                lo = mid + 1;
+            } else {
+                hi = mid;
+            }
+        }
+        let range = if lo < keys && self.key(lo) == wanted {
+            self.ent_start[lo] as usize..self.ent_start[lo + 1] as usize
+        } else {
+            0..0
+        };
+        range.map(|at| self.entry(at))
+    }
+
+    /// Every word whose reading is a prefix of `input`, as
+    /// `(reading length in bytes, word)`, shortest reading first.
+    pub fn common_prefix(&self, input: &str, mut each: impl FnMut(usize, LatticeWord<'_>)) {
+        let keys = self.key_off.len().saturating_sub(1);
+        let bytes = input.as_bytes();
+        // The keys that start with input[..len] are a run of the sorted
+        // list that only narrows as len grows.
+        let (mut lo, mut hi) = (0usize, keys);
+        let mut len = 0;
+        for ch in input.chars() {
+            len += ch.len_utf8();
+            let wanted = &bytes[..len];
+            // First key >= wanted.
+            let (mut a, mut b) = (lo, hi);
+            while a < b {
+                let mid = (a + b) / 2;
+                if self.key(mid) < wanted {
+                    a = mid + 1;
+                } else {
+                    b = mid;
+                }
+            }
+            lo = a;
+            // First key that does not start with wanted.
+            let (mut a, mut b) = (lo, hi);
+            while a < b {
+                let mid = (a + b) / 2;
+                if self.key(mid).starts_with(wanted) {
+                    a = mid + 1;
+                } else {
+                    b = mid;
+                }
+            }
+            hi = a;
+            if lo >= hi {
+                return;
+            }
+            if self.key(lo) == wanted {
+                for at in self.ent_start[lo] as usize..self.ent_start[lo + 1] as usize {
+                    each(len, self.entry(at));
+                }
+            }
+        }
+    }
+}
+
+struct Parts {
+    conn: Vec<i16>,
+    prefix: Vec<u16>,
+    suffix: Vec<u16>,
+    boundary: Vec<u8>,
+    features: Vec<String>,
+    key_off: Vec<u32>,
+    ent_start: Vec<u32>,
+    entries: Vec<u8>,
+    keys: Vec<u8>,
+    surfaces: Vec<u8>,
+}
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn tiny() -> LatticeData {
+        LatticeData::from_tables(
+            &[
+                "BOS/EOS,*,*,*,*,*,*",
+                "名詞,一般,*,*,*,*,*",
+                "助詞,格助詞,一般,*,*,*,が",
+                "動詞,非自立,*,*,一段,基本形,すぎる",
+            ],
+            |rid, lid| (rid * 10 + lid) as i16,
+            |rid, lid| !(rid == 1 && lid == 2),
+            &[
+                ("かんじ", 1, 1, 3000, "漢字"),
+                ("かんじ", 1, 1, 2000, "感じ"),
+                ("かん", 1, 1, 2500, "缶"),
+                ("が", 2, 2, 0, "が"),
+                ("すぎる", 3, 3, 1, "過ぎる"),
+            ],
+        )
+    }
+
+    #[test]
+    fn exact_lookup_is_cheapest_first() {
+        let data = tiny();
+        let found: Vec<&str> = data.lookup("かんじ").map(|w| w.surface).collect();
+        assert_eq!(found, ["感じ", "漢字"]);
+        assert_eq!(data.lookup("かんじが").count(), 0);
+        assert_eq!(data.lookup("").count(), 0);
+    }
+
+    #[test]
+    fn common_prefix_finds_every_word_the_input_starts_with() {
+        let data = tiny();
+        let mut found: Vec<(usize, String)> = Vec::new();
+        data.common_prefix("かんじがすぎる", |len, word| {
+            found.push((len, word.surface.to_string()));
+        });
+        assert_eq!(
+            found,
+            [
+                (6, "缶".to_string()),
+                (9, "感じ".to_string()),
+                (9, "漢字".to_string())
+            ]
+        );
+        let mut none = 0;
+        data.common_prefix("んじ", |_, _| none += 1);
+        assert_eq!(none, 0);
+    }
+
+    #[test]
+    fn connection_boundary_and_flags() {
+        let data = tiny();
+        assert_eq!(data.connection(1, 2), 12);
+        assert!(!data.is_boundary(1, 2));
+        assert!(data.is_boundary(2, 1));
+        assert!(data.is_boundary(0, 1), "the edges always are");
+        assert_eq!(data.flags(1) & pos::CONTENT, pos::CONTENT);
+        assert_eq!(data.flags(2) & pos::FUNCTION, pos::FUNCTION);
+        assert_eq!(data.flags(3) & pos::BOUND, pos::BOUND);
+        assert_eq!(data.flags(3) & pos::CONTENT, 0);
+        assert_eq!(data.special().noun, 1);
+    }
+
+    #[test]
+    fn a_file_round_trips() {
+        // The same layout the Python builder writes.
+        let data = tiny();
+        let mut bytes = Vec::new();
+        bytes.extend_from_slice(MAGIC);
+        let feat: Vec<u8> = data.features.iter().flat_map(|f| f.bytes()).collect();
+        for value in [
+            data.n,
+            data.key_off.len() - 1,
+            data.entries.len() / ENTRY_BYTES,
+            data.keys.len(),
+            data.surfaces.len(),
+            feat.len(),
+        ] {
+            bytes.extend_from_slice(&(value as u32).to_le_bytes());
+        }
+        for c in &data.conn {
+            bytes.extend_from_slice(&c.to_le_bytes());
+        }
+        for p in data.prefix.iter().chain(&data.suffix) {
+            bytes.extend_from_slice(&p.to_le_bytes());
+        }
+        bytes.extend_from_slice(&data.boundary);
+        let mut off = 0u32;
+        for f in &data.features {
+            bytes.extend_from_slice(&off.to_le_bytes());
+            off += f.len() as u32;
+        }
+        bytes.extend_from_slice(&off.to_le_bytes());
+        bytes.extend_from_slice(&feat);
+        for v in data.key_off.iter().chain(&data.ent_start) {
+            bytes.extend_from_slice(&v.to_le_bytes());
+        }
+        bytes.extend_from_slice(&data.entries);
+        bytes.extend_from_slice(&data.keys);
+        bytes.extend_from_slice(&data.surfaces);
+        let loaded = LatticeData::from_bytes(&bytes).unwrap();
+        assert_eq!(
+            loaded
+                .lookup("すぎる")
+                .map(|w| w.surface)
+                .collect::<Vec<_>>(),
+            ["過ぎる"]
+        );
+        assert_eq!(loaded.connection(3, 1), 31);
+        assert!(LatticeData::from_bytes(&bytes[..bytes.len() - 1]).is_err());
+        assert!(LatticeData::from_bytes(b"nope").is_err());
+    }
+}
diff --git a/karukan-engine/src/learning.rs b/karukan-engine/src/learning.rs
index d65be71..07774a4 100644
--- a/karukan-engine/src/learning.rs
+++ b/karukan-engine/src/learning.rs
@@ -4,9 +4,10 @@
 //! boosts those candidates on subsequent conversions. Persisted as a
 //! simple TSV file (`reading\tsurface\tfrequency\tlast_access`).
 
-use std::collections::{HashMap, HashSet};
+use std::collections::{BTreeMap, HashMap, HashSet};
 use std::io::{BufRead, Write};
-use std::path::Path;
+use std::path::{Path, PathBuf};
+use std::sync::{Arc, Mutex, MutexGuard, Weak};
 use std::time::{SystemTime, UNIX_EPOCH};
 
 /// A single learned conversion entry.
@@ -18,6 +19,40 @@ pub struct LearningEntry {
     pub frequency: u32,
     /// Last selection time as Unix timestamp (seconds)
     pub last_access: u64,
+    /// Whether the user picked this surface from the candidates
+    /// ([`LearningCache::record_chosen`]), as opposed to an entry written
+    /// by a commit nobody chose (older files hold many: わたし → わたし).
+    pub chosen: bool,
+}
+
+/// Fifth column of a row whose surface the user picked.
+const CHOSEN_MARK: &str = "chosen";
+
+/// Readings that are not what the user typed start with 〈. What was
+/// picked right after a word is kept under `〈前:WORD〉reading`
+/// (`record_after`), how an inflecting word is written under
+/// `〈幹〉stem-reading` with the kanji of the stem as the surface, or
+/// `×` and those kanji when the kana is wanted (`record_stem`).
+const AFTER_MARK: &str = "〈前:";
+/// A word picked where the conversion shown had cut the kana into other
+/// words is kept under `〈切:WORD〉reading` too (`record_recut`): `WORD`
+/// is the word before it, `^` at the start of a sentence.
+const RECUT_MARK: &str = "〈切:";
+const STEM_MARK: &str = "〈幹〉";
+const AGAINST: char = '×';
+
+fn after_key(prev: &str, reading: &str) -> String {
+    format!("{AFTER_MARK}{}〉{reading}", prev.replace('〉', ""))
+}
+
+fn recut_key(prev: &str, reading: &str) -> String {
+    let prev = if prev.is_empty() { "^" } else { prev };
+    format!("{RECUT_MARK}{}〉{reading}", prev.replace('〉', ""))
+}
+
+fn file_stamp(path: &Path) -> Option<(SystemTime, u64)> {
+    let meta = std::fs::metadata(path).ok()?;
+    Some((meta.modified().ok()?, meta.len()))
 }
 
 /// Size limits for a [`LearningCache`].
@@ -38,7 +73,7 @@ pub struct LearningConfig {
 
 impl LearningConfig {
     /// Default for [`max_entries`](Self::max_entries).
-    pub const DEFAULT_MAX_ENTRIES: usize = 10_000;
+    pub const DEFAULT_MAX_ENTRIES: usize = 100_000;
     /// Default for [`max_surface_chars`](Self::max_surface_chars).
     pub const DEFAULT_MAX_SURFACE_CHARS: usize = 50;
 }
@@ -52,26 +87,38 @@ impl Default for LearningConfig {
     }
 }
 
-/// In-memory cache of user learning data.
+/// The learning data itself: what [`LearningCache`] is a handle to.
 ///
 /// Keyed by reading (hiragana). Each reading maps to a list of surface
-/// entries with frequency and recency metadata.
+/// entries with frequency and recency metadata. Sorted, so that the
+/// readings starting with a prefix are a range, not a scan: the cache may
+/// hold hundreds of thousands of entries.
 #[derive(Debug)]
-pub struct LearningCache {
-    entries: HashMap<String, Vec<LearningEntry>>,
+struct Store {
+    entries: BTreeMap<String, Vec<LearningEntry>>,
     max_entries: usize,
     max_surface_chars: usize,
     dirty: bool,
+    /// Counts every change, so a reader can tell when to look again.
+    revision: u64,
+    /// The file as it was when last read or written (see
+    /// [`LearningCache::load`]).
+    stamp: Option<(SystemTime, u64)>,
+    /// The time of the latest record (see `record`).
+    clock: u64,
 }
 
-impl LearningCache {
+impl Store {
     /// Create an empty cache with the given limits.
     pub fn new(config: LearningConfig) -> Self {
         Self {
-            entries: HashMap::new(),
+            entries: BTreeMap::new(),
             max_entries: config.max_entries,
             max_surface_chars: config.max_surface_chars,
             dirty: false,
+            revision: 0,
+            stamp: None,
+            clock: 0,
         }
     }
 
@@ -83,7 +130,10 @@ impl LearningCache {
         if surface.chars().count() > self.max_surface_chars {
             return;
         }
-        let now = now_unix();
+        // Strictly later than every earlier record, so that "the latest
+        // pick" is defined even for two picks within one second.
+        let now = now_unix().max(self.clock + 1);
+        self.clock = now;
         let entries = self.entries.entry(reading.to_string()).or_default();
 
         if let Some(entry) = entries.iter_mut().find(|e| e.surface == surface) {
@@ -94,9 +144,264 @@ impl LearningCache {
                 surface: surface.to_string(),
                 frequency: 1,
                 last_access: now,
+                chosen: false,
             });
         }
         self.dirty = true;
+        self.revision += 1;
+    }
+
+    /// Record a surface the user picked from the candidates. It is marked
+    /// as chosen, which is what [`preferred`](Self::preferred) goes by.
+    pub fn record_chosen(&mut self, reading: &str, surface: &str) {
+        self.record(reading, surface);
+        if let Some(entry) = self
+            .entries
+            .get_mut(reading)
+            .and_then(|entries| entries.iter_mut().find(|e| e.surface == surface))
+        {
+            entry.chosen = true;
+        }
+    }
+
+    /// The surfaces the user picked themselves for exactly `reading`, the
+    /// latest pick first.
+    pub fn chosen(&self, reading: &str) -> Vec<String> {
+        let Some(entries) = self.entries.get(reading) else {
+            return Vec::new();
+        };
+        let mut chosen: Vec<&LearningEntry> = entries.iter().filter(|e| e.chosen).collect();
+        chosen.sort_by_key(|e| std::cmp::Reverse(e.last_access));
+        chosen.into_iter().map(|e| e.surface.clone()).collect()
+    }
+
+    /// What the user prefers for exactly `reading`, best first: the
+    /// surfaces they picked themselves, the latest pick leading (the last
+    /// choice wins, however often another was used before), then entries
+    /// of unknown origin by score. Of those, one that merely repeats the
+    /// reading is left out: it is what a commit of unconverted kana wrote,
+    /// and it would keep the kana ahead of every real choice.
+    pub fn preferred(&self, reading: &str) -> Vec<(String, f64)> {
+        let now = now_unix();
+        let Some(entries) = self.entries.get(reading) else {
+            return Vec::new();
+        };
+        let mut chosen: Vec<&LearningEntry> = entries.iter().filter(|e| e.chosen).collect();
+        chosen.sort_by_key(|e| std::cmp::Reverse(e.last_access));
+        let mut others: Vec<&LearningEntry> = entries
+            .iter()
+            .filter(|e| !e.chosen && e.surface != reading)
+            .collect();
+        others.sort_by(|a, b| score(b, now).total_cmp(&score(a, now)));
+        chosen
+            .into_iter()
+            .chain(others)
+            .map(|e| (e.surface.clone(), score(e, now)))
+            .collect()
+    }
+
+    /// Record that `surface` was picked for `reading` right after the
+    /// word `prev` (any text: a Japanese word, an English one, `#` for a
+    /// number). Kept apart from what is learned for the bare reading.
+    pub fn record_after(&mut self, prev: &str, reading: &str, surface: &str) {
+        if prev.is_empty() || reading.is_empty() {
+            return;
+        }
+        self.record_chosen(&after_key(prev, reading), surface);
+    }
+
+    /// What was last picked for `reading` right after the word `prev`.
+    pub fn after(&self, prev: &str, reading: &str) -> Option<String> {
+        if prev.is_empty() {
+            return None;
+        }
+        self.entries
+            .get(&after_key(prev, reading))?
+            .iter()
+            .filter(|e| e.chosen)
+            .max_by_key(|e| e.last_access)
+            .map(|e| e.surface.clone())
+    }
+
+    /// Record that the user picked `surface` for `reading` after the
+    /// word `prev` (empty: at the start of a sentence) where the
+    /// conversion shown had no word over those kana at all — it had cut
+    /// them into other words. Such a pick says more than which spelling
+    /// is wanted: that there is a word there.
+    pub fn record_recut(&mut self, prev: &str, reading: &str, surface: &str) {
+        if reading.is_empty() {
+            return;
+        }
+        self.record_chosen(&recut_key(prev, reading), surface);
+        // (Whatever the word before: for finding such sentences again.)
+        self.record_chosen(&format!("{RECUT_MARK}〉{reading}"), surface);
+    }
+
+    /// The spellings picked for `reading` against another cut of the
+    /// kana, after whatever word (`record_recut`).
+    pub fn recuts(&self, reading: &str) -> Vec<String> {
+        self.entries
+            .get(&format!("{RECUT_MARK}〉{reading}"))
+            .map(|entries| {
+                entries
+                    .iter()
+                    .filter(|e| e.chosen)
+                    .map(|e| e.surface.clone())
+                    .collect()
+            })
+            .unwrap_or_default()
+    }
+
+    /// What was last picked for `reading` after `prev` against another
+    /// cut of the kana (`record_recut`).
+    pub fn recut(&self, prev: &str, reading: &str) -> Option<String> {
+        self.entries
+            .get(&recut_key(prev, reading))?
+            .iter()
+            .filter(|e| e.chosen)
+            .max_by_key(|e| e.last_access)
+            .map(|e| e.surface.clone())
+    }
+
+    /// Record how the user writes an inflecting word, whatever its form:
+    /// the part of its reading that the kanji stand for and those kanji
+    /// (す and 過 of 過ぎる, 過ぎた, 過ぎて), and whether they are wanted
+    /// or the kana is. The latest record for a stem is the one that
+    /// counts.
+    pub fn record_stem(&mut self, stem_reading: &str, stem_surface: &str, wanted: bool) {
+        if stem_reading.is_empty() || stem_surface.is_empty() {
+            return;
+        }
+        let key = format!("{STEM_MARK}{stem_reading}");
+        let against = format!("{AGAINST}{stem_surface}");
+        let (keep, drop) = if wanted {
+            (stem_surface, against.as_str())
+        } else {
+            (against.as_str(), stem_surface)
+        };
+        if let Some(entries) = self.entries.get_mut(&key) {
+            entries.retain(|e| e.surface != drop);
+        }
+        self.record_chosen(&key, keep);
+    }
+
+    /// How many times the kana was picked over the kanji `stem_surface`
+    /// of the stem reading `stem_reading` (`record_stem` with
+    /// `wanted = false`).
+    pub fn stem_refusals(&self, stem_reading: &str, stem_surface: &str) -> u32 {
+        self.entries
+            .get(&format!("{STEM_MARK}{stem_reading}"))
+            .and_then(|entries| {
+                entries
+                    .iter()
+                    .find(|e| e.surface.strip_prefix(AGAINST) == Some(stem_surface))
+            })
+            .map_or(0, |e| e.frequency)
+    }
+
+    /// The kanji wanted for the stem reading `stem_reading`, the ones
+    /// said last first (`record_stem`).
+    pub fn stems(&self, stem_reading: &str) -> Vec<String> {
+        let Some(entries) = self.entries.get(&format!("{STEM_MARK}{stem_reading}")) else {
+            return Vec::new();
+        };
+        let mut wanted: Vec<&LearningEntry> = entries
+            .iter()
+            .filter(|e| e.chosen && !e.surface.starts_with(AGAINST))
+            .collect();
+        wanted.sort_by_key(|e| std::cmp::Reverse(e.last_access));
+        wanted.into_iter().map(|e| e.surface.clone()).collect()
+    }
+
+    /// Forget what was said about a stem (`record_stem`). Returns whether
+    /// there was anything.
+    pub fn forget_stem(&mut self, stem_reading: &str, stem_surface: &str) -> bool {
+        let key = format!("{STEM_MARK}{stem_reading}");
+        let against = format!("{AGAINST}{stem_surface}");
+        let Some(entries) = self.entries.get_mut(&key) else {
+            return false;
+        };
+        let before = entries.len();
+        entries.retain(|e| e.surface != stem_surface && e.surface != against);
+        let removed = entries.len() != before;
+        if entries.is_empty() {
+            self.entries.remove(&key);
+        }
+        if removed {
+            self.dirty = true;
+            self.revision += 1;
+        }
+        removed
+    }
+
+    /// Whether the user wants the kanji `stem_surface` for the stem
+    /// reading `stem_reading` (`Some(true)`), wants the kana instead
+    /// (`Some(false)`), or never said (`None`). See `record_stem`.
+    pub fn stem(&self, stem_reading: &str, stem_surface: &str) -> Option<bool> {
+        let entries = self.entries.get(&format!("{STEM_MARK}{stem_reading}"))?;
+        entries.iter().find_map(|e| {
+            if e.surface == stem_surface {
+                Some(true)
+            } else if e.surface.strip_prefix(AGAINST) == Some(stem_surface) {
+                Some(false)
+            } else {
+                None
+            }
+        })
+    }
+
+    /// A number that changes whenever the cache does.
+    pub fn revision(&self) -> u64 {
+        self.revision
+    }
+
+    /// Words that tell what and how the user writes, for a persona: of the
+    /// surfaces they picked themselves that are written with kanji or
+    /// katakana, the most used and the latest in turns, as many as fit in
+    /// `budget` characters (a space between two counted), oldest first.
+    /// Entries under a marked reading (`〈数〉さい`) are counters and say
+    /// nothing; long surfaces are sentences, not words.
+    pub fn persona_words(&self, budget: usize) -> Vec<String> {
+        const MAX_WORD_CHARS: usize = 6;
+        let telling = |c: char| matches!(c, '\u{4E00}'..='\u{9FFF}' | '\u{3400}'..='\u{4DBF}' | '\u{30A1}'..='\u{30FA}');
+        let mut words: Vec<&LearningEntry> = self
+            .entries
+            .iter()
+            .filter(|(reading, _)| !reading.starts_with('〈') && !reading.starts_with('＠'))
+            .flat_map(|(_, entries)| entries)
+            .filter(|e| {
+                e.chosen
+                    && e.surface.chars().count() <= MAX_WORD_CHARS
+                    && e.surface.chars().any(telling)
+                    && !e.surface.chars().any(char::is_whitespace)
+            })
+            .collect();
+        // Ties broken by the surface, so the result does not depend on the
+        // order of a hash map.
+        words.sort_by(|a, b| (b.last_access, &b.surface).cmp(&(a.last_access, &a.surface)));
+        let latest = words.clone();
+        words.sort_by(|a, b| {
+            (b.frequency, b.last_access, &b.surface).cmp(&(a.frequency, a.last_access, &a.surface))
+        });
+        let mut picked: Vec<&LearningEntry> = Vec::new();
+        let mut used = 0;
+        for entry in words
+            .iter()
+            .zip(&latest)
+            .flat_map(|(most_used, newest)| [*most_used, *newest])
+        {
+            if picked.iter().any(|p| p.surface == entry.surface) {
+                continue;
+            }
+            let cost = entry.surface.chars().count() + usize::from(!picked.is_empty());
+            if used + cost > budget {
+                continue;
+            }
+            used += cost;
+            picked.push(entry);
+        }
+        picked.sort_by(|a, b| (a.last_access, &a.surface).cmp(&(b.last_access, &b.surface)));
+        picked.into_iter().map(|e| e.surface.clone()).collect()
     }
 
     /// Remove every learned entry that would resurface `surface` for input
@@ -108,7 +413,16 @@ impl LearningCache {
     pub fn remove_suggestion(&mut self, reading: &str, surface: &str) -> bool {
         let mut removed = false;
         self.entries.retain(|r, entries| {
-            if !r.starts_with(reading) {
+            // What was learned for the reading after some word
+            // (`record_after`) goes with it.
+            let plain = match r
+                .strip_prefix(AFTER_MARK)
+                .or_else(|| r.strip_prefix(RECUT_MARK))
+            {
+                Some(rest) => rest.split_once('〉').map_or("", |(_, reading)| reading),
+                None => r.as_str(),
+            };
+            if !plain.starts_with(reading) || (plain.is_empty() && !reading.is_empty()) {
                 return true;
             }
             let before = entries.len();
@@ -118,6 +432,7 @@ impl LearningCache {
         });
         if removed {
             self.dirty = true;
+            self.revision += 1;
         }
         removed
     }
@@ -159,11 +474,16 @@ impl LearningCache {
     pub fn prefix_lookup(&self, prefix: &str) -> Vec<(String, String, f64)> {
         let now = now_unix();
         let mut results: Vec<(String, String, f64)> = Vec::new();
-        for (reading, entries) in &self.entries {
-            if reading.starts_with(prefix) {
-                for entry in entries {
-                    results.push((reading.clone(), entry.surface.clone(), score(entry, now)));
-                }
+        for (reading, entries) in self
+            .entries
+            .range::<str, _>((
+                std::ops::Bound::Included(prefix),
+                std::ops::Bound::Unbounded,
+            ))
+            .take_while(|(reading, _)| reading.starts_with(prefix))
+        {
+            for entry in entries {
+                results.push((reading.clone(), entry.surface.clone(), score(entry, now)));
             }
         }
         results.sort_by(|a, b| b.2.total_cmp(&a.2));
@@ -200,6 +520,7 @@ impl LearningCache {
                 Err(_) => continue,
             };
 
+            cache.clock = cache.clock.max(last_access);
             cache
                 .entries
                 .entry(reading.to_string())
@@ -208,11 +529,14 @@ impl LearningCache {
                     surface: surface.to_string(),
                     frequency,
                     last_access,
+                    // A fifth column marks a surface the user picked.
+                    chosen: parts.get(4) == Some(&CHOSEN_MARK),
                 });
         }
 
         // Not dirty — just loaded from disk
         cache.dirty = false;
+        cache.stamp = file_stamp(path);
         Ok(cache)
     }
 
@@ -224,28 +548,33 @@ impl LearningCache {
             std::fs::create_dir_all(parent)?;
         }
 
-        let file = std::fs::File::create(path)?;
-        let mut writer = std::io::BufWriter::new(file);
-        writeln!(writer, "# karukan learning cache v1")?;
-
-        // Sort readings for deterministic output
-        let mut readings: Vec<&String> = self.entries.keys().collect();
-        readings.sort();
-
-        for reading in readings {
-            if let Some(entries) = self.entries.get(reading) {
+        // Written beside the file and moved over it: a process that dies
+        // while saving leaves the old file whole instead of half a new one.
+        let mut temporary = path.as_os_str().to_owned();
+        temporary.push(".tmp");
+        let temporary = PathBuf::from(temporary);
+        {
+            let file = std::fs::File::create(&temporary)?;
+            let mut writer = std::io::BufWriter::new(file);
+            writeln!(writer, "# karukan learning cache v1")?;
+            for (reading, entries) in &self.entries {
                 for entry in entries {
-                    writeln!(
+                    write!(
                         writer,
                         "{}\t{}\t{}\t{}",
                         reading, entry.surface, entry.frequency, entry.last_access
                     )?;
+                    if entry.chosen {
+                        write!(writer, "\t{CHOSEN_MARK}")?;
+                    }
+                    writeln!(writer)?;
                 }
             }
+            writer.flush()?;
         }
-
-        writer.flush()?;
+        std::fs::rename(&temporary, path)?;
         self.dirty = false;
+        self.stamp = file_stamp(path);
         Ok(())
     }
 
@@ -302,6 +631,229 @@ impl LearningCache {
     }
 }
 
+/// The learning stores opened from a file, by path: every engine of a
+/// process shares one (see [`LearningCache::open`]).
+static SHARED: Mutex<Vec<(PathBuf, Weak<Mutex<Store>>)>> = Mutex::new(Vec::new());
+
+/// In-memory cache of user learning data.
+///
+/// A handle: the data behind it is shared by every cache opened from the
+/// same file ([`open`](Self::open)). A frontend with one engine per input
+/// field (fcitx5) would otherwise give each field its own copy, read when
+/// the field was first used — what was learned in one window would be
+/// unknown in the others, and lost when one of them saved its older copy
+/// over the file.
+#[derive(Debug, Clone)]
+pub struct LearningCache {
+    inner: Arc<Mutex<Store>>,
+}
+
+impl LearningCache {
+    /// Create an empty cache of its own with the given limits.
+    pub fn new(config: LearningConfig) -> Self {
+        Self {
+            inner: Arc::new(Mutex::new(Store::new(config))),
+        }
+    }
+
+    fn store(&self) -> MutexGuard<'_, Store> {
+        self.inner
+            .lock()
+            .unwrap_or_else(|poisoned| poisoned.into_inner())
+    }
+
+    /// Load a learning cache of its own from a TSV file.
+    ///
+    /// Format: `reading\tsurface\tfrequency\tlast_access[\tchosen]`
+    /// Lines starting with `#` are comments.
+    pub fn load(path: &Path, config: LearningConfig) -> anyhow::Result<Self> {
+        Ok(Self {
+            inner: Arc::new(Mutex::new(Store::load(path, config)?)),
+        })
+    }
+
+    /// The cache every caller in this process shares for `path`: read
+    /// from the file by the first one (empty when there is no file yet),
+    /// the same data for everyone after. The limits of the latest caller
+    /// apply. A file changed behind the cache's back (edited or deleted
+    /// by hand) is read again, unless there are unsaved changes.
+    pub fn open(path: &Path, config: LearningConfig) -> anyhow::Result<Self> {
+        let mut shared = SHARED
+            .lock()
+            .unwrap_or_else(|poisoned| poisoned.into_inner());
+        shared.retain(|(_, store)| store.strong_count() > 0);
+        let read = |path: &Path| -> anyhow::Result<Store> {
+            if path.exists() {
+                Store::load(path, config)
+            } else {
+                Ok(Store::new(config))
+            }
+        };
+        if let Some(inner) = shared
+            .iter()
+            .find(|(known, _)| known == path)
+            .and_then(|(_, store)| store.upgrade())
+        {
+            let cache = Self { inner };
+            {
+                let mut store = cache.store();
+                store.max_entries = config.max_entries;
+                store.max_surface_chars = config.max_surface_chars;
+                if !store.dirty && file_stamp(path) != store.stamp {
+                    let revision = store.revision + 1;
+                    let clock = store.clock;
+                    *store = read(path)?;
+                    store.revision = revision;
+                    store.clock = store.clock.max(clock);
+                }
+            }
+            return Ok(cache);
+        }
+        let cache = Self {
+            inner: Arc::new(Mutex::new(read(path)?)),
+        };
+        shared.push((path.to_path_buf(), Arc::downgrade(&cache.inner)));
+        Ok(cache)
+    }
+
+    /// Record a user selection. Increments frequency and updates last_access.
+    ///
+    /// Surfaces longer than `max_surface_chars` are skipped; see
+    /// [`LearningConfig::max_surface_chars`] for why.
+    pub fn record(&mut self, reading: &str, surface: &str) {
+        self.store().record(reading, surface);
+    }
+
+    /// Record a surface the user picked from the candidates. It is marked
+    /// as chosen, which is what [`preferred`](Self::preferred) goes by.
+    pub fn record_chosen(&mut self, reading: &str, surface: &str) {
+        self.store().record_chosen(reading, surface);
+    }
+
+    /// What the user prefers for exactly `reading`, best first: the
+    /// surfaces they picked themselves, the latest pick leading, then
+    /// entries of unknown origin by score.
+    pub fn preferred(&self, reading: &str) -> Vec<(String, f64)> {
+        self.store().preferred(reading)
+    }
+
+    /// The surfaces the user picked themselves for exactly `reading`, the
+    /// latest pick first.
+    pub fn chosen(&self, reading: &str) -> Vec<String> {
+        self.store().chosen(reading)
+    }
+
+    /// See [`Store::record_after`]: `surface` was picked for `reading`
+    /// right after the word `prev`.
+    pub fn record_after(&mut self, prev: &str, reading: &str, surface: &str) {
+        self.store().record_after(prev, reading, surface);
+    }
+
+    /// What was last picked for `reading` right after the word `prev`.
+    pub fn after(&self, prev: &str, reading: &str) -> Option<String> {
+        self.store().after(prev, reading)
+    }
+
+    /// Record a pick made against another cut of the kana (see
+    /// [`LearningCache::record_recut`]).
+    pub fn record_recut(&mut self, prev: &str, reading: &str, surface: &str) {
+        self.store().record_recut(prev, reading, surface);
+    }
+
+    /// What was last picked for `reading` after `prev` against another
+    /// cut of the kana.
+    pub fn recut(&self, prev: &str, reading: &str) -> Option<String> {
+        self.store().recut(prev, reading)
+    }
+
+    /// The spellings picked for `reading` against another cut of the
+    /// kana, after whatever word.
+    pub fn recuts(&self, reading: &str) -> Vec<String> {
+        self.store().recuts(reading)
+    }
+
+    /// Record how the user writes an inflecting word in all its forms:
+    /// the kanji of its stem are wanted, or the kana is.
+    pub fn record_stem(&mut self, stem_reading: &str, stem_surface: &str, wanted: bool) {
+        self.store().record_stem(stem_reading, stem_surface, wanted);
+    }
+
+    /// Whether the kanji `stem_surface` are wanted for the stem reading
+    /// `stem_reading`, the kana is, or nothing was said.
+    pub fn stem(&self, stem_reading: &str, stem_surface: &str) -> Option<bool> {
+        self.store().stem(stem_reading, stem_surface)
+    }
+
+    /// The kanji wanted for the stem reading `stem_reading`, the ones
+    /// said last first.
+    pub fn stems(&self, stem_reading: &str) -> Vec<String> {
+        self.store().stems(stem_reading)
+    }
+
+    /// How many times the kana was picked over the kanji of a stem.
+    pub fn stem_refusals(&self, stem_reading: &str, stem_surface: &str) -> u32 {
+        self.store().stem_refusals(stem_reading, stem_surface)
+    }
+
+    /// Forget what was said about a stem. Returns whether there was
+    /// anything.
+    pub fn forget_stem(&mut self, stem_reading: &str, stem_surface: &str) -> bool {
+        self.store().forget_stem(stem_reading, stem_surface)
+    }
+
+    /// A number that changes whenever the cache does.
+    pub fn revision(&self) -> u64 {
+        self.store().revision()
+    }
+
+    /// Words that tell what and how the user writes, for a persona.
+    pub fn persona_words(&self, budget: usize) -> Vec<String> {
+        self.store().persona_words(budget)
+    }
+
+    /// Remove every learned entry that would resurface `surface` for input
+    /// `reading`. Returns whether anything was removed; persisted at the
+    /// next `save`.
+    pub fn remove_suggestion(&mut self, reading: &str, surface: &str) -> bool {
+        self.store().remove_suggestion(reading, surface)
+    }
+
+    /// Exact-match lookup: returns `(surface, score)` pairs sorted by score descending.
+    pub fn lookup(&self, reading: &str) -> Vec<(String, f64)> {
+        self.store().lookup(reading)
+    }
+
+    /// Score of each of `surfaces` summed over every reading it was
+    /// committed under. Surfaces never committed are absent.
+    pub fn surface_scores<'a>(
+        &self,
+        surfaces: impl IntoIterator<Item = &'a str>,
+    ) -> HashMap<String, f64> {
+        self.store().surface_scores(surfaces)
+    }
+
+    /// Prefix-match lookup: returns `(reading, surface, score)` triples
+    /// for all readings that start with `prefix`, sorted by score descending.
+    pub fn prefix_lookup(&self, prefix: &str) -> Vec<(String, String, f64)> {
+        self.store().prefix_lookup(prefix)
+    }
+
+    /// Save the cache to a TSV file, evicting low-score entries if over capacity.
+    pub fn save(&mut self, path: &Path) -> anyhow::Result<()> {
+        self.store().save(path)
+    }
+
+    /// Whether there are unsaved changes.
+    pub fn is_dirty(&self) -> bool {
+        self.store().is_dirty()
+    }
+
+    /// Total number of (reading, surface) pairs across all readings.
+    pub fn entry_count(&self) -> usize {
+        self.store().entry_count()
+    }
+}
+
 /// Compute a candidate score: recency-weighted with frequency bonus.
 ///
 /// Inspired by mozc's UserHistoryPredictor: recent selections rank higher,
@@ -465,11 +1017,13 @@ mod tests {
             surface: "A".to_string(),
             frequency: 1,
             last_access: now,
+            chosen: false,
         };
         let old = LearningEntry {
             surface: "B".to_string(),
             frequency: 1,
             last_access: now.saturating_sub(30 * 86400), // 30 days ago
+            chosen: false,
         };
         assert!(score(&recent, now) > score(&old, now));
     }
@@ -481,11 +1035,13 @@ mod tests {
             surface: "A".to_string(),
             frequency: 100,
             last_access: now,
+            chosen: false,
         };
         let low_freq = LearningEntry {
             surface: "B".to_string(),
             frequency: 1,
             last_access: now,
+            chosen: false,
         };
         assert!(score(&high_freq, now) > score(&low_freq, now));
     }
@@ -633,3 +1189,210 @@ mod tests {
         assert_eq!(cache.entry_count(), 1);
     }
 }
+
+#[cfg(test)]
+mod chosen_tests {
+    use super::*;
+
+    #[test]
+    fn the_latest_pick_leads_and_bare_kana_of_unknown_origin_is_left_out() {
+        let mut cache = LearningCache::new(Default::default());
+        for _ in 0..20 {
+            cache.record("わたし", "わたし");
+        }
+        cache.record("わたし", "渡し");
+        assert_eq!(cache.preferred("わたし")[0].0, "渡し");
+        cache.record_chosen("わたし", "私");
+        let names: Vec<String> = cache.preferred("わたし").into_iter().map(|p| p.0).collect();
+        assert_eq!(names, ["私", "渡し"]);
+        // Kana picked on purpose counts.
+        cache.store().entries.get_mut("わたし").unwrap()[2].last_access -= 10;
+        cache.record_chosen("わたし", "わたし");
+        assert_eq!(cache.preferred("わたし")[0].0, "わたし");
+    }
+
+    #[test]
+    fn the_mark_survives_save_and_load_and_old_rows_load_unmarked() {
+        let dir = tempfile::tempdir().unwrap();
+        let path = dir.path().join("learning.tsv");
+        let mut cache = LearningCache::new(Default::default());
+        cache.record("さい", "再");
+        cache.record_chosen("さい", "歳");
+        cache.save(&path).unwrap();
+        let text = std::fs::read_to_string(&path).unwrap();
+        assert!(
+            text.contains("歳\t1\t") && text.contains("\tchosen\n"),
+            "{text}"
+        );
+        assert!(
+            text.lines()
+                .any(|l| l.starts_with("さい\t再\t") && l.split('\t').count() == 4)
+        );
+        let loaded = LearningCache::load(&path, Default::default()).unwrap();
+        let names: Vec<String> = loaded.preferred("さい").into_iter().map(|p| p.0).collect();
+        assert_eq!(names, ["歳", "再"]);
+    }
+
+    #[test]
+    fn persona_words_are_the_users_own_kanji_and_katakana_words() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        cache.record_chosen("でき", "出来");
+        cache.record_chosen("しろこ", "シロコ");
+        // Not chosen, kana only, a counter, a sentence: none of these tell.
+        cache.record("きょう", "今日");
+        cache.record_chosen("いろんな", "いろんな");
+        cache.record_chosen("〈数〉さい", "歳");
+        cache.record_chosen("きょうはいいてんきですね", "今日はいい天気ですね");
+        // Oldest first.
+        assert_eq!(cache.persona_words(30), ["出来", "シロコ"]);
+        // As many as fit, a space between two counted; the latest first.
+        assert_eq!(cache.persona_words(5), ["シロコ"]);
+        assert!(cache.persona_words(1).is_empty());
+        // The revision tells a reader when to look again.
+        let before = cache.revision();
+        cache.record_chosen("わたし", "私");
+        assert!(cache.revision() > before);
+        assert_eq!(cache.persona_words(30), ["出来", "シロコ", "私"]);
+    }
+
+    #[test]
+    fn caches_opened_from_one_file_share_what_they_learn() {
+        let dir = tempfile::tempdir().unwrap();
+        let path = dir.path().join("learning.tsv");
+        // No file yet: still one cache for everyone.
+        let mut first = LearningCache::open(&path, LearningConfig::default()).unwrap();
+        let mut second = LearningCache::open(&path, LearningConfig::default()).unwrap();
+        first.record_chosen("かんじ", "漢字");
+        assert_eq!(second.chosen("かんじ"), ["漢字"]);
+        // Whoever saves writes everything: nothing learned elsewhere is lost.
+        second.record_chosen("すぎる", "過ぎる");
+        second.save(&path).unwrap();
+        assert!(!first.is_dirty());
+        let text = std::fs::read_to_string(&path).unwrap();
+        assert!(
+            text.contains("かんじ\t漢字\t") && text.contains("すぎる\t過ぎる\t"),
+            "{text}"
+        );
+        // A cache of its own (`load`) is not part of the sharing.
+        let alone = LearningCache::load(&path, LearningConfig::default()).unwrap();
+        first.record_chosen("いろんな", "色んな");
+        assert!(alone.chosen("いろんな").is_empty());
+        // A file changed by hand is read again by the next one to open it.
+        drop(alone);
+        std::fs::write(
+            &path,
+            "# karukan learning cache v1\nあめ\t飴\t1\t5\tchosen\n",
+        )
+        .unwrap();
+        first.save(&path).unwrap(); // unsaved changes win over the file
+        let third = LearningCache::open(&path, LearningConfig::default()).unwrap();
+        assert_eq!(third.chosen("いろんな"), ["色んな"]);
+        std::fs::write(
+            &path,
+            "# karukan learning cache v1\nあめ\t飴\t1\t5\tchosen\n",
+        )
+        .unwrap();
+        let fourth = LearningCache::open(&path, LearningConfig::default()).unwrap();
+        assert_eq!(fourth.chosen("あめ"), ["飴"]);
+        assert!(
+            first.chosen("かんじ").is_empty(),
+            "the shared data was replaced"
+        );
+    }
+
+    #[test]
+    fn the_latest_pick_is_the_latest_even_within_one_second() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        cache.record_chosen("かんじ", "感じ");
+        cache.record_chosen("かんじ", "漢字");
+        assert_eq!(cache.chosen("かんじ"), ["漢字", "感じ"]);
+        cache.record_chosen("かんじ", "感じ");
+        assert_eq!(cache.chosen("かんじ"), ["感じ", "漢字"]);
+    }
+
+    #[test]
+    fn what_follows_a_word_is_kept_apart_from_the_bare_reading() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        cache.record_chosen("かんじ", "漢字");
+        cache.record_after("いい", "かんじ", "感じ");
+        cache.record_after("#", "かい", "回");
+        cache.record_after("Windows", "ばん", "版");
+        assert_eq!(cache.after("いい", "かんじ").as_deref(), Some("感じ"));
+        assert_eq!(cache.after("#", "かい").as_deref(), Some("回"));
+        assert_eq!(cache.after("Windows", "ばん").as_deref(), Some("版"));
+        assert_eq!(cache.after("わるい", "かんじ"), None);
+        assert_eq!(cache.after("", "かんじ"), None);
+        // The bare reading and the lists typing looks at do not see them.
+        assert_eq!(cache.chosen("かんじ"), ["漢字"]);
+        assert_eq!(cache.prefix_lookup("かん").len(), 1);
+        assert!(cache.persona_words(30).iter().all(|w| w == "漢字"));
+        // The latest pick after the same word replaces the older one.
+        cache.record_after("いい", "かんじ", "漢字");
+        assert_eq!(cache.after("いい", "かんじ").as_deref(), Some("漢字"));
+        // Removing a suggestion removes what was learned after words too.
+        assert!(cache.remove_suggestion("かんじ", "漢字"));
+        assert_eq!(cache.after("いい", "かんじ").as_deref(), Some("感じ"));
+        assert!(cache.chosen("かんじ").is_empty());
+    }
+
+    #[test]
+    fn a_pick_against_another_cut_is_kept_for_the_word_before_it() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        cache.record_recut("お前", "なに", "何");
+        cache.record_recut("", "なに", "何");
+        assert_eq!(cache.recut("お前", "なに").as_deref(), Some("何"));
+        // (The start of a sentence is a place too.)
+        assert_eq!(cache.recut("", "なに").as_deref(), Some("何"));
+        assert_eq!(cache.recut("君", "なに"), None);
+        assert_eq!(cache.recuts("なに"), ["何"]);
+        // Kept apart from the bare reading and from what follows a word.
+        assert!(cache.chosen("なに").is_empty());
+        assert_eq!(cache.after("お前", "なに"), None);
+        // Forgetting the word forgets these too.
+        assert!(cache.remove_suggestion("なに", "何"));
+        assert_eq!(cache.recut("お前", "なに"), None);
+        assert!(cache.recuts("なに").is_empty());
+    }
+
+    #[test]
+    fn a_stem_is_wanted_in_kanji_or_in_kana_whichever_was_said_last() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        assert_eq!(cache.stem("す", "過"), None);
+        cache.record_stem("す", "過", true);
+        assert_eq!(cache.stem("す", "過"), Some(true));
+        assert_eq!(cache.stem("す", "済"), None);
+        cache.record_stem("す", "過", false);
+        assert_eq!(cache.stem("す", "過"), Some(false));
+        cache.record_stem("す", "済", true);
+        assert_eq!(cache.stem("す", "済"), Some(true));
+        assert_eq!(cache.stem("す", "過"), Some(false));
+        cache.record_stem("す", "過", true);
+        assert_eq!(cache.stem("す", "過"), Some(true));
+        assert!(cache.forget_stem("す", "済"));
+        assert_eq!(cache.stem("す", "済"), None);
+        assert!(!cache.forget_stem("す", "済"));
+        cache.record_stem("す", "済", true);
+        // Survives the file.
+        let file = tempfile::NamedTempFile::new().unwrap();
+        cache.save(file.path()).unwrap();
+        let loaded = LearningCache::load(file.path(), LearningConfig::default()).unwrap();
+        assert_eq!(loaded.stem("す", "過"), Some(true));
+        assert_eq!(loaded.stem("す", "済"), Some(true));
+    }
+
+    #[test]
+    fn a_large_cache_keeps_its_entries_and_finds_prefixes() {
+        let mut cache = LearningCache::new(LearningConfig::default());
+        for n in 0..30_000 {
+            cache.record_chosen(&format!("よみ{n}"), &format!("読み{n}"));
+        }
+        let file = tempfile::NamedTempFile::new().unwrap();
+        cache.save(file.path()).unwrap();
+        assert_eq!(
+            cache.entry_count(),
+            30_000,
+            "the default limit is far above this"
+        );
+        assert_eq!(cache.prefix_lookup("よみ2999").len(), 11);
+    }
+}
diff --git a/karukan-engine/src/lib.rs b/karukan-engine/src/lib.rs
index 7305509..42b65a3 100644
--- a/karukan-engine/src/lib.rs
+++ b/karukan-engine/src/lib.rs
@@ -1,17 +1,21 @@
+pub mod colloc;
 pub mod dict;
 pub mod kana;
 pub mod kanji;
+pub mod lattice;
 pub mod learning;
 pub mod rewriter;
 pub mod romaji;
 pub mod width;
 
+pub use colloc::CollocData;
 pub use dict::{Candidate as DictCandidate, DictEntry, Dictionary, LookupResult, PredictiveMatch};
 pub use kana::{
     contains_kana, hiragana_to_katakana, is_pure_full_katakana, is_pure_hiragana,
     katakana_to_hiragana, normalize_nfkc,
 };
 pub use kanji::{KanaKanjiConverter, ModelSource};
+pub use lattice::{LatticeData, LatticeWord, SpecialIds};
 pub use learning::{LearningCache, LearningConfig};
 pub use rewriter::{
     AlphabetRewriter, DateConfig, DatePhrase, DateRewriter, EmojiRewriter,
diff --git a/karukan-im/core/config/default.toml b/karukan-im/core/config/default.toml
index a87bbf0..4342d10 100644
--- a/karukan-im/core/config/default.toml
+++ b/karukan-im/core/config/default.toml
@@ -3,20 +3,29 @@
 
 [conversion]
 # 変換ストラテジー: adaptive（動的切替）, light（軽量モデルのみ）, main（メインモデルのみ）
-strategy = "adaptive"
+# karukan-kz: main。AJIMEE-Bench（文脈つきの変換 200 問）の先頭 60 問をライブ変換で打って測ると、
+#   adaptive + chunk_chars 30 … 正解 69.5%（遅い PC では軽量モデルに切り替わるため）
+#   main     + chunk_chars 30 … 正解 78.0%
+#   main     + chunk_chars 60 … 正解 86.4%
+# 打つのが重く感じる PC では adaptive に戻す。
+strategy = "main"
 # 変換候補数（Space押下時）
 num_candidates = 9
 # 周辺テキスト（カーソル左側の確定済みテキスト）を変換時のコンテキストとして使用する
 use_context = true
-# 変換API に渡す周辺テキストの最大文字数
-context_chars = 10
+# 変換API に渡す周辺テキストの最大文字数。直前に書いた文章をここまでモデルに見せる
+# （日本語だけでなく英単語や数字も含む）。長いほど文脈に合った変換になり、
+# 一度読んだ文脈は使い回すので打鍵の重さはほぼ変わらない。
+context_chars = 40
 # 変換ペルソナ。よく書く文章と関連のあるキーワード（例: "プログラミング"）を書くとモデルへ渡す左コンテキストの
 # 先頭に毎回付与され、それに合わせた変換が出やすくなる（くろーど → Claude）。
 # 詳細は docs/persona.md を参照。末尾25文字まで使用（10〜20文字推奨）。空で無効。
 persona = ""
 # 一度にAI変換する Chunk の最大文字数。長文を入力しても1キーあたりの変換時間が
 # 伸びないようにするための区切り。詳細は docs/chunking.md を参照。
-chunk_chars = 30
+# karukan-kz: 60。30 だと 30 文字ごとの区切りが単語の途中に来て、そこが壊れる
+# （過剰摂取した → 過剰摂氏ゅした）。長くするほど 1 キーあたりの変換は重くなる。
+chunk_chars = 60
 # ひと続きで変換する Chunk に残せる記号（、。！？など）の数。
 # この数までの記号は区切らずに一緒に変換されるため、「おい、お前だよ」が
 # 読点を入力した時点で「老、」に固定されず、最後までまとめて変換される。
@@ -36,7 +45,7 @@ chunk_alphabets = 0
 # 別候補（ビームサーチ）を出す範囲の文字数。Chunk の切れ目に合わせて末尾から
 # まとめるため、実際の範囲はこの値以下、かつ最後の Chunk 以上になる。
 # 数字・記号の Chunk と、自分で入れた区切りが境界になる。
-beam_chars = 30
+beam_chars = 60
 # 別候補の本数（ビーム幅）
 beam_width = 3
 # メインモデルの推論がこの時間(ms)を超えたらlight_modelに自動切替(0で無効)
@@ -57,6 +66,91 @@ light_model = "jinen-v2-xsmall-q8"
 n_threads = 4
 # 起動時にライブ変換を有効にする（Ctrl+Shift+L で実行中も切替可能）
 live_conversion = true
+# 変換中（Space で候補を選んでいる間）に文字キーを押したときの動き。
+#   true : 選択中の候補を確定し、押した文字から次の入力を始める（MS-IME / Mozc と同じ）
+#   false: 確定せずに読みを伸ばして変換し直す（Karukan 本来の動き）
+# Ctrl+T / Ctrl+R / Ctrl+I で候補を絞り込んでいる間と絵文字入力中は、検索なので
+# どちらの設定でも読みを伸ばす。
+commit_on_input = true
+# 打った読みより長い読みの候補（続きの予測）を出すか。
+#   false: 読みがぴったり同じ候補だけを出す（あ → あわせて のような候補は出ない）
+#   true : 辞書と学習から、打った読みで始まる長い読みの候補も出す（Karukan 本来の動き）
+prediction = false
+# ひらがな・カタカナで打った読みに、英字だけの辞書の候補（かい → KAI）を出すか。
+# false で出さない。英字で打ったとき（ローマ字のまま Space など）は関係なく出る。
+alphabet_candidates = false
+# かなで書かれた言葉を漢字にする強さ。AI が一番と見る文より、言葉を1つ漢字に書きかえた文が
+# この数字（AI の確からしさの点数の差）以内なら、漢字のほうを先頭にする。ライブ変換でも同じ。
+#   できる → 出来る、きれい → 綺麗、たくさん → 沢山、よろしく → 宜しく
+# 0 で無効。大きくするほど漢字が増える。
+# この設定が 0 でも、漢字で書くのが普通の言葉（わたし → 私、なに → 何、いろんな → 色んな）は漢字になる。
+# この設定を大きくしても漢字にしないもの:
+#   - 助詞・助動詞（まで を 迄 にはしない）
+#   - ほかの言葉にくっつく言葉: 形式名詞（こと、もの、ため）と補助の動詞・形容詞
+#     （〜ていく、〜てくる、〜てください、〜てほしい）
+#     ただし複合動詞の後ろ半分（食べ過ぎる、読み始める、書き直す、言い出す、話し合う など）は漢字にする
+#   - 今はかなで書くのが普通の言葉（ない → 無い、ある → 有る、ありがとう → 有難う、どこ → 何処）
+# これらを漢字で書きたいときは、候補から一度漢字のほうを選ぶ。選んだ言葉は活用した形も含めて覚える
+# （過ぎる を一度選べば、過ぎた・過ぎて・過ぎない も漢字になる）。逆に、漢字になった言葉のかなを
+# 一度選べば、その言葉は活用した形も含めてかなのままになる。
+kanji_preference = 0.0
+# 「自分で登録した辞書」のファイル名の始まり。~/.local/share/karukan-im/user_dicts/ の中で、
+# 名前がこの文字で始まるファイル（setup.sh が置く 00-KDE-IME.txt など）は、配られた辞書ではなく
+# 自分で一語ずつ登録した辞書として扱う。そこに書いた言葉は「その読みで一度選んだ言葉」と同じ重みになり、
+# ライブ変換でも文の中でも先に出る（とうじ → 甚爾）。AI がその漢字を見たことが無くても関係ない。
+# 同じ読みの別の言葉（当時）を候補から選べば、選んだほうが先に出るようになり、登録した言葉は2番目になる。
+# "" にすると、どの辞書も特別扱いしない。
+own_dictionary = "00-"
+# 「あなたが書いている作品の言葉の辞書」のファイル名の始まり。user_dicts の中で、名前がこの文字で始まるファイル
+# （辞書セットの setup.sh が、あなたの辞書と学習記録から作品を見つけて作る 01-topics.txt）の言葉は、
+# AI が一度も見たことの無い名前でも「よく使う普通の言葉」と同じ重さで並ぶ。
+# じょうご → 漏瑚 は、めずらしい 上戸・漏斗 より先に出る。ゆき は 雪 が先で、由基 はその次。
+# 候補から一度選べば、選んだ言葉が先になる（ほかの学習と同じ）。"" にすると、どの辞書も特別扱いしない。
+topic_dictionary = "01-"
+# 単語のラティス（lattice.bin。辞書セットの setup.sh が作る）を使うか。
+# ラティス（lattice = 格子）とは、読みのどの位置からどの単語が始まれるかを全部並べた表のこと。
+# 単語ごとの「よく使われるか」と、品詞どうしの「つながりやすさ」（どちらも Mozc の辞書のデータ）から、
+# 単語として自然な文を安い順に取り出せる。これを AI と組み合わせて使う:
+#   - AI の答えに、ラティスの安い文も候補として足す（AI が思いつかなかった区切り方が出る）
+#   - AI の点数からラティスの値段を引いて並べる（漢字と打ちたいのに → 漢字倒置帯の2 のような、
+#     言葉になっていない文を AI が気に入っても先頭にしない）
+#   - 変換した文を文節に分けて、文節ごとに候補を選び直せるようにする（変換中に ← →）
+#   - 学習を単語ごとにする（動詞は活用した形もまとめて覚える）
+# false にすると、ラティスが無かった版と同じ変換になる（下の word_prior と auto_persona はそのときだけ使う）。
+lattice = true
+# コロケーション（言葉の組み合わせ）のデータ colloc.bin（辞書セットの setup.sh が作る）の重み。
+# コロケーション（collocation）とは「よく一緒に使われる言葉の組み合わせ」のこと。実際の文章で
+# どの言葉がどの言葉の近くに何回出たかを数えたデータで、同じ読みの言葉（同音異義語）を、まわりの言葉
+# （同じ文の中の言葉と、カーソルの前にすでに書いてある言葉）で見分ける:
+#   あついほん → 厚い本、あついおちゃ → 熱いお茶、ねこをかう → 猫を飼う、「猫を」の後の かう → 飼う
+# 比べるのは「同じ読みで、漢字が違う言葉」どうしだけ。かなで書くか漢字で書くかには口を出さない
+# （ただし、まわりの言葉がはっきり1つの漢字を指している動詞・形容詞は漢字にする: ネクタイを しめる → 締める）。
+# 数字は「データの言い分を、AI の点数に対してどれだけ重く見るか」。0 にすると使わない。
+# 名前や、自分で選んだ書き方（学習）はこのデータより強い。一度選んだだけの普段使いの同音異義語
+# （買う を選んだ後の 猫を飼う）は、まわりの言葉がはっきり他方を指していればそちらになる。
+# データが知らない言葉や、めずらしくて回数が足りない組み合わせを理由に、言葉を下げることはしない
+# （「一緒に出たのを見たことが無い」と「一緒には使わない」は別のこと）。
+# ラティス（上の lattice）を使うときだけ働く。
+collocation = 3.0
+# 【lattice = false のときだけ】1つの単語だけを変換するとき、AI の点数に「その言葉がどれくらいよく使われるか」（システム辞書の
+# コスト。Mozc の辞書の数字）を足す重み。AI だけだと単語1つの変換が不安定なため
+# （ぼく → 朴、きかん → 季刊）。左に文があるときは AI に任せるので使わない。
+# 同じデータで、次のこともする（どれも AI の点数が大きく離れていないときだけ）:
+#   - AI がひらがなのままにした言葉を、かなと同じくらいよく使う漢字にする（いろんな単語 → 色んな単語）
+#   - 同じ読みの言葉のうち、ずっとよく使うほうを先頭にする（返還制度が悪い → 変換精度が悪い）
+# 0 で全部無効。辞書セット（setup.sh）で作ったシステム辞書が必要。
+word_prior = 0.3
+
+# 【lattice = false のときだけ】学習記録からペルソナ（あなたが何について・どんな書き方で書く人か）を自動で作る。
+# ラティスがあるときは、学習した言葉そのものに点数を足すので、この仕組みは使わない。
+# 候補から選んで覚えた言葉のうち、漢字かカタカナを含む6文字以内のものを、よく使う順と新しい順に
+# 合わせて30文字ぶん集める。変換のたびに、AI が出した上位の答えを「この言葉たちが前に書かれていたら
+# どれが自然か」でもう一度比べ、はっきり変わったものがあれば先頭にする。
+#   出来る・色んな を選んだことがある → たぶん大丈夫 が 多分大丈夫 に
+#   銀行・残高 を選んだことがある     → こうざ が 口座 に
+# AI の文そのものは書きかえない（関係ない言葉まで引っぱられないように、比べるのは AI が自分で出した
+# 答えどうしだけ）。カーソルの左に文章があるときは、その文章のほうが確かなので使わない。false で無効。
+auto_persona = true
 # ユーザー辞書: ~/.local/share/karukan-im/user_dicts/ に辞書ファイルを配置（Mozc TSV or KRKN binary）
 
 # 変換モデル。model / light_model はここのキーを参照する。値は 2 通り:
@@ -79,14 +173,15 @@ jinen-v1-xsmall-q5 = { repo = "togatogah/jinen-v1-xsmall.gguf", filename = "jine
 [learning]
 # 変換学習を有効にする
 enabled = true
-# 学習エントリの最大数
-max_entries = 10000
+# 学習エントリの最大数。この数を超えると、古くて使っていないものから消す。
+# 決まった上限は無い（好きな数を書ける）。数十万件あっても変換の速さは変わらない。
+max_entries = 100000
 # 学習する変換結果の最大文字数
 max_surface_chars = 50
 
 [display]
 # 補助テキストに詳細（別候補の範囲・推論時間・モデル名・文脈）を表示する。
-# Ctrl+Shift+V でいつでも切り替えられる。
+# （前は Ctrl+Shift+V で切り替えられたが、端末の貼り付けと同じキーなのでやめた。ここで決める。）
 verbose = false
 # 候補ウィンドウをいつ開くか。"always" は入力中から常時、"conversion" は Space で
 # 変換を始めてから。絵文字モードの候補は設定に関わらず出る。
diff --git a/karukan-im/core/src/config/settings.rs b/karukan-im/core/src/config/settings.rs
index 7dd6a0c..eb0c079 100644
--- a/karukan-im/core/src/config/settings.rs
+++ b/karukan-im/core/src/config/settings.rs
@@ -128,7 +128,7 @@ pub enum CandidateWindow {
 /// Aux-line settings
 #[derive(Debug, Clone, Serialize, Deserialize)]
 pub struct DisplaySettings {
-    /// Start with the detailed aux line (Ctrl+Shift+V toggles it live):
+    /// Show the detailed aux line:
     /// which part the alternatives cover, inference timing, the model that
     /// ran, and the context handed to it.
     pub verbose: bool,
@@ -212,6 +212,67 @@ pub struct ConversionSettings {
     pub n_threads: u32,
     /// Enable live conversion at startup (Ctrl+Shift+L still toggles at runtime)
     pub live_conversion: bool,
+    /// A printable keystroke during an unfiltered conversion commits the
+    /// selection and starts the next composition with it (MS-IME / mozc
+    /// style). `false` keeps the refine-in-place behaviour. Narrowed source
+    /// views and the emoji picker always refine.
+    pub commit_on_input: bool,
+    /// Offer candidates whose reading extends the typed one (predictive
+    /// dictionary and learning completions). `false` keeps only exact
+    /// readings.
+    pub prediction: bool,
+    /// Offer Latin-only dictionary surfaces (かい → KAI) for a reading
+    /// typed in kana.
+    pub alphabet_candidates: bool,
+    /// How far (in nats of the model's log-probability) a conversion that
+    /// writes more of its words in kanji may fall behind the model's best
+    /// one and still lead: いろんな単語 → 色んな単語. 0 turns it off.
+    pub kanji_preference: f32,
+    /// Weight of word frequency (the system dictionary's cost, Mozc's)
+    /// next to the model's score when a reading is one dictionary word.
+    /// 0 turns it off.
+    pub word_prior: f32,
+    /// Whether the words the user chose before (the learning record) are
+    /// put in front of the left context as a persona of their own.
+    pub auto_persona: bool,
+    /// Whether the word lattice (`lattice.bin`) is used: ranking with the
+    /// lattice, phrase-by-phrase conversion, learning word by word.
+    #[serde(default = "default_true")]
+    pub lattice: bool,
+    /// How much the collocation data (`colloc.bin`: which words stand
+    /// near which in real text) counts when words read alike are told
+    /// apart, per nat of what it says. 0 turns it off.
+    #[serde(default = "default_collocation")]
+    pub collocation: f32,
+    /// Which files of `user_dicts/` are the user's own dictionary — the
+    /// words they registered by hand, as opposed to dictionaries that
+    /// came in a package: those whose name starts with this. A word of
+    /// it counts as one the user picked for its reading. Empty: none.
+    #[serde(default = "default_own_dictionary")]
+    pub own_dictionary: String,
+    /// Which files of `user_dicts/` hold the words of what the user
+    /// writes about (the names and terms of a story, a game): those
+    /// whose name starts with this. A word of them is weighed as an
+    /// everyday word of middling frequency, whatever the model makes of
+    /// a name it has never read. Empty: none.
+    #[serde(default = "default_topic_dictionary")]
+    pub topic_dictionary: String,
+}
+
+fn default_topic_dictionary() -> String {
+    "01-".to_string()
+}
+
+fn default_own_dictionary() -> String {
+    "00-".to_string()
+}
+
+fn default_collocation() -> f32 {
+    crate::core::engine::DEFAULT_COLLOCATION
+}
+
+fn default_true() -> bool {
+    true
 }
 
 /// Learning cache settings
@@ -407,9 +468,13 @@ mod tests {
         let settings = Settings::default();
         assert_eq!(settings.conversion.num_candidates, 9);
         assert!(settings.conversion.use_context);
-        assert_eq!(settings.conversion.context_chars, 10);
+        assert_eq!(settings.conversion.context_chars, 40);
         assert!(settings.learning.enabled);
-        assert_eq!(settings.learning.max_entries, 10000);
+        assert!(settings.conversion.lattice);
+        assert_eq!(settings.conversion.collocation, 3.0);
+        assert_eq!(settings.conversion.own_dictionary, "00-");
+        assert_eq!(settings.conversion.topic_dictionary, "01-");
+        assert_eq!(settings.learning.max_entries, 100000);
         assert_eq!(settings.learning.max_surface_chars, 50);
     }
 
@@ -487,7 +552,7 @@ beam_width = 5
         .unwrap();
 
         let settings = Settings::load_from(file.path()).unwrap();
-        assert_eq!(settings.conversion.chunk_chars, 30);
+        assert_eq!(settings.conversion.chunk_chars, 60);
         assert_eq!(settings.conversion.beam_width, 5);
     }
 
@@ -507,7 +572,7 @@ max_surface_chars = 10
         let settings = Settings::load_from(file.path()).unwrap();
         assert_eq!(settings.learning.max_surface_chars, 10);
         assert!(settings.learning.enabled);
-        assert_eq!(settings.learning.max_entries, 10000);
+        assert_eq!(settings.learning.max_entries, 100000);
     }
 
     #[test]
@@ -588,6 +653,45 @@ use_context = false
         assert!(!settings.conversion.use_context);
     }
 
+    #[test]
+    fn test_commit_on_input_default_and_override() {
+        // Shipped default: typing during a conversion commits it.
+        assert!(Settings::default().conversion.commit_on_input);
+
+        let mut file = NamedTempFile::new().unwrap();
+        writeln!(
+            file,
+            r#"
+[conversion]
+commit_on_input = false
+"#
+        )
+        .unwrap();
+        let settings = Settings::load_from(file.path()).unwrap();
+        assert!(!settings.conversion.commit_on_input);
+        assert!(!crate::core::engine::EngineConfig::from_settings(&settings).commit_on_input);
+    }
+
+    #[test]
+    fn test_exact_only_defaults_and_override() {
+        // Shipped default: no completions of longer readings, no Latin-only
+        // dictionary surfaces for kana.
+        let d = Settings::default();
+        assert!(!d.conversion.prediction);
+        assert!(!d.conversion.alphabet_candidates);
+        let c = crate::core::engine::EngineConfig::from_settings(&d);
+        assert!(!c.prediction && !c.alphabet_candidates);
+
+        let mut file = NamedTempFile::new().unwrap();
+        writeln!(
+            file,
+            "[conversion]\nprediction = true\nalphabet_candidates = true"
+        )
+        .unwrap();
+        let s = Settings::load_from(file.path()).unwrap();
+        assert!(s.conversion.prediction && s.conversion.alphabet_candidates);
+    }
+
     #[test]
     fn test_user_dict_dir() {
         let dir = Settings::user_dict_dir();
@@ -614,7 +718,7 @@ num_candidates = 3
         assert_eq!(settings.conversion.num_candidates, 3);
         // Should use default for unspecified values
         assert!(settings.conversion.use_context);
-        assert_eq!(settings.conversion.context_chars, 10);
+        assert_eq!(settings.conversion.context_chars, 40);
     }
 
     #[test]
@@ -735,7 +839,7 @@ num_candidates = 5
 
         let path = file.path().to_path_buf();
         let settings = Settings::load_from(&path).unwrap();
-        assert_eq!(settings.conversion.strategy, StrategyMode::Adaptive);
+        assert_eq!(settings.conversion.strategy, StrategyMode::Main);
     }
 
     #[test]
diff --git a/karukan-im/core/src/core/candidate.rs b/karukan-im/core/src/core/candidate.rs
index a4e7f0b..dc2266a 100644
--- a/karukan-im/core/src/core/candidate.rs
+++ b/karukan-im/core/src/core/candidate.rs
@@ -289,6 +289,11 @@ impl CandidateList {
         }
     }
 
+    /// Append a candidate at the end of the list.
+    pub fn push(&mut self, candidate: Candidate) {
+        self.candidates.push(candidate);
+    }
+
     /// Move the cursor to `cursor`, clamped into the list (0 when empty).
     pub fn set_cursor(&mut self, cursor: usize) {
         self.cursor = cursor.min(self.candidates.len().saturating_sub(1));
diff --git a/karukan-im/core/src/core/engine/chunk/mod.rs b/karukan-im/core/src/core/engine/chunk/mod.rs
index 04945af..475fafb 100644
--- a/karukan-im/core/src/core/engine/chunk/mod.rs
+++ b/karukan-im/core/src/core/engine/chunk/mod.rs
@@ -50,7 +50,7 @@ impl InputMethodEngine {
     /// preceding chunks as its left context. Live conversion and the
     /// explicit conversion's grid replay share it, so the two can never
     /// disagree about where the boundaries are.
-    fn convert_chunks(&mut self, chars: &[char], base_ctx: &str) -> Vec<ComposingChunk> {
+    pub(super) fn convert_chunks(&mut self, chars: &[char], base_ctx: &str) -> Vec<ComposingChunk> {
         let groups = self.split_chunks(chars);
         let mut chunks: Vec<ComposingChunk> = Vec::new();
         let mut combined = String::new();
@@ -93,14 +93,87 @@ impl InputMethodEngine {
     /// Split `chars` with the engine's configured rules. The single place
     /// the settings and the manual breaks meet [`group_chunks`], so a new
     /// rule reaches every caller at once.
+    ///
+    /// A chunk that reached the length cap would end wherever the cap
+    /// falls, in the middle of a word as often as not (…映画を観るこ｜とに
+    /// しました, converted as 観る子・とにしました). With the lattice it
+    /// ends on the last phrase before the cap instead (`word_cut`).
     fn split_chunks(&self, chars: &[char]) -> Vec<String> {
+        /// Chunks of one composition moved to a word's end, at most.
+        const MOVED: usize = 16;
         let limits = ChunkLimits {
             chars: self.chunk_chars(),
             symbols: self.config.chunk_symbols,
             digits: self.config.chunk_digits,
             alphabets: self.config.chunk_alphabets,
         };
-        group_chunks(chars, limits, &self.chunk_breaks)
+        let mut breaks = self.chunk_breaks.clone();
+        let mut chunks = group_chunks(chars, limits, &breaks);
+        if self.dicts.lattice.is_none() {
+            return chunks;
+        }
+        for _ in 0..MOVED {
+            // The first chunk the cap ended, with more Japanese after it.
+            let mut start = 0;
+            let mut moved = None;
+            for (at, chunk) in chunks.iter().enumerate() {
+                let len = chunk.chars().count();
+                let end = start + len;
+                let capped = len >= limits.chars
+                    && !breaks.contains(&end)
+                    && chunk.chars().next_back().is_some_and(is_japanese)
+                    && chunks
+                        .get(at + 1)
+                        .and_then(|next| next.chars().next())
+                        .is_some_and(is_japanese);
+                if capped && let Some(cut) = self.word_cut(chunk) {
+                    moved = Some(start + cut);
+                    break;
+                }
+                start = end;
+            }
+            let Some(at) = moved else {
+                break;
+            };
+            breaks.push(at);
+            breaks.sort_unstable();
+            chunks = group_chunks(chars, limits, &breaks);
+        }
+        chunks
+    }
+
+    /// Where a chunk that the length cap ended should end instead: after
+    /// the last phrase (文節) of the lattice's cheapest reading of it
+    /// that leaves at least `TAIL` characters for the next chunk — the
+    /// last word before the cap may be the beginning of a longer one —
+    /// and at least half of the chunk in place. `None` when there is no
+    /// such place. The same reading gives the same cut, so the chunks
+    /// before the caret stay as they are while more is typed.
+    fn word_cut(&self, chunk: &str) -> Option<usize> {
+        const TAIL: usize = 4;
+        const KEPT: usize = 256;
+        if let Some(known) = self.word_cuts.borrow().get(chunk) {
+            return *known;
+        }
+        let len = chunk.chars().count();
+        let cut = self.lattice_with(chunk, false, false).and_then(|lattice| {
+            let best = lattice
+                .nbest(super::lattice::Edge::Open, super::lattice::Edge::Open, 1)
+                .into_iter()
+                .next()?;
+            lattice
+                .phrases(&lattice.apart(&best))
+                .into_iter()
+                .map(|phrase| phrase.reading.end)
+                .filter(|end| *end + TAIL <= len && *end * 2 >= len)
+                .max()
+        });
+        let mut known = self.word_cuts.borrow_mut();
+        if known.len() >= KEPT {
+            known.clear();
+        }
+        known.insert(chunk.to_string(), cut);
+        cut
     }
 
     /// Top-1 conversion of `chars` on the same chunk grid live conversion
@@ -127,7 +200,21 @@ impl InputMethodEngine {
     ) -> ComposingChunk {
         let converted = if reading.chars().any(is_japanese) {
             let lctx = self.lctx_for(base_ctx, combined);
-            self.convert_chunk(&reading, &lctx)
+            let converted = self.convert_chunk(&reading, &lctx);
+            // What was learned, where the context allows it: the whole
+            // chunk, or a word inside it (see `prefer`).
+            let converted = self.apply_preferences(&reading, &lctx, converted);
+            // `alphabet_candidates = false`: kana typed as るる must not
+            // turn into lulu on screen, nor あっぷでーと into Update: the
+            // katakana, a dictionary word or the kana as typed instead.
+            if !self.config.alphabet_candidates
+                && super::conversion::is_unwanted_latin(&reading, &converted)
+                && !super::conversion::is_latin_only(&reading)
+            {
+                self.japanese_instead(&reading, &lctx)
+            } else {
+                converted
+            }
         } else {
             reading.clone()
         };
diff --git a/karukan-im/core/src/core/engine/colloc.rs b/karukan-im/core/src/core/engine/colloc.rs
new file mode 100644
index 0000000..5143b84
--- /dev/null
+++ b/karukan-im/core/src/core/engine/colloc.rs
@@ -0,0 +1,779 @@
+//! Collocations in the ranking: which of several words read alike goes
+//! with the words around it.
+//!
+//! あついほん is 熱い本 to the model as readily as 厚い本; that 厚い is
+//! what books are and 熱い what tea is, is in the collocation data
+//! (`karukan_engine::CollocData`): for words that share their reading
+//! with another, how often each stood within `WINDOW` content words of
+//! every other word in real text, against how often it would by chance.
+//!
+//! It is used in three places (see `rank`):
+//!
+//! * a sentence whose word has a namesake the words around it are seen
+//!   with far more often is offered with that namesake in its place
+//!   (`colloc_swaps`), so that the model is asked about it too;
+//! * for each stretch of the reading that the sentences of the pool
+//!   write as different words in kanji, every sentence is marked down by
+//!   how much less the words around say for its word than for the word
+//!   they like best there (`colloc_scores`) — added to the model's score,
+//!   the lattice's price and the learning record;
+//! * where a word in kana is to be written in kanji (`rank`'s
+//!   `prefer_kanji`), a kanji the words around speak against is not the
+//!   one.
+//!
+//! The data lists only pairs seen often enough to be worth their bytes;
+//! of the rest it knows a range (`CollocData::affinity`). A word is marked
+//! down only by what is certain: the most that can be said for it,
+//! against the least that is said for the best-supported one. Two rare
+//! words never seen together may still belong together (ギャラリーの開館
+//! is not 会館 for 会館 being the one in the table).
+//!
+//! Only words in kanji are compared, with other words in kanji for the
+//! same kana: whether a word is written in kanji at all is not the
+//! data's business.
+
+use std::collections::{HashMap, HashSet};
+
+use karukan_engine::CollocData;
+use karukan_engine::lattice::pos;
+
+use super::lattice::{Lattice, Node, Origin, Path, stem};
+use super::prefer::{self, Script, script};
+use super::*;
+
+/// How far apart, in content words, two words still count as near (the
+/// same as when the data was counted).
+const WINDOW: usize = 2;
+/// A namesake is offered when the words around say this much more for it
+/// than for the word that is there, the `SWAPS` likeliest per sentence;
+/// it may be this much dearer in the lattice.
+const SWAP_GAIN: f32 = 2.0;
+const SWAPS: usize = 2;
+const SWAP_COST: i32 = 4000;
+/// The most the data marks a sentence down by.
+const MOST_AGAINST: f32 = 9.0;
+/// What the words around say for a word they are plainly for: only
+/// then does a word the data cannot speak about give way to it — one
+/// left in kana (and then only where this is `KANA_CLEAR` more than for
+/// the next kanji), one the data does not have, one of a kind it does
+/// not count.
+const PLAINLY: f32 = 2.0;
+const KANA_CLEAR: f32 = 1.0;
+/// ... and when the model does not put the sentence with the kanji more
+/// than this behind the one with the kana.
+const KANA_MODEL: f32 = 1.0;
+/// The least the words around must say for the best-supported word of a
+/// stretch for the others to be marked down.
+const SUPPORTED: f32 = 0.5;
+/// Words whose support is this close to the best-supported word's are
+/// as well supported: 自分 goes with 自信 nearly as often as with 自身.
+const SAME: f32 = 0.5;
+
+/// What ends a sentence: words on either side are not near each other.
+const SENTENCE_END: &str = "。．！？!?\n";
+
+/// A stretch of the reading, in characters: where a word starts and ends.
+type Span = (usize, usize);
+
+/// The words of the text around the reading that the data knows (see
+/// `context_words`): those before it, in order, and — where the text
+/// after it is known, a phrase in the middle of a conversion — those
+/// after it.
+#[derive(Default)]
+pub(super) struct Around {
+    pub before: Vec<u32>,
+    pub after: Vec<u32>,
+}
+
+/// A content word of the text around the reading or of a sentence.
+struct Counted {
+    /// Its place in the path; `None` for a word of the text around.
+    at: Option<usize>,
+    /// Its index in the data, when the data has it.
+    id: Option<u32>,
+    /// What it counts as next to other words: itself — or, a noun the
+    /// data does not have, the longest word it begins with (感謝状:
+    /// 感謝), which is how the text the data was counted from was cut.
+    near: Option<u32>,
+    /// Which sentence of the input it stands in.
+    sentence: usize,
+}
+
+/// The words within `window` content words of the `i`th, in the same
+/// sentence, that the data knows.
+fn neighbours(words: &[Counted], i: usize, window: usize) -> Vec<u32> {
+    (i.saturating_sub(window)..=(i + window).min(words.len() - 1))
+        .filter(|j| *j != i && words[*j].sentence == words[i].sentence)
+        .filter_map(|j| words[j].near)
+        .collect()
+}
+
+/// The longest word of the data that a noun in kanji begins with, of two
+/// characters or more.
+fn beginning(data: &CollocData, surface: &str) -> Option<u32> {
+    let chars: Vec<char> = surface.chars().collect();
+    if chars.len() < 3 || chars.iter().any(|c| script(*c) != Script::Kanji) {
+        return None;
+    }
+    (2..chars.len())
+        .rev()
+        .find_map(|len| data.id(&chars[..len].iter().collect::<String>()))
+}
+
+/// A word in kanji on a stretch the pool spells as different words.
+struct Judged {
+    span: (usize, usize),
+    surface: String,
+    /// Whether it is a verb or an adjective.
+    inflects: bool,
+    /// Whether it is an everyday word (`rank::EVERYDAY_COST`).
+    everyday: bool,
+    /// Its index in the data, when the data knows it.
+    id: Option<u32>,
+    /// The words near it that the data knows.
+    around: Vec<u32>,
+    /// The least the words around say for it (see `says`).
+    least: f32,
+}
+
+/// What the words `around` say for a word: the sum of its affinity with
+/// each of them, at the least and at the most (a pair too rare to be in
+/// the table was seen some unknown number of times under the table's
+/// threshold: `CollocData::affinity`).
+fn says(data: &CollocData, id: u32, around: &[u32]) -> (f32, f32) {
+    around
+        .iter()
+        .map(|other| data.affinity(id, *other))
+        .fold((0.0, 0.0), |sum, pair| (sum.0 + pair.0, sum.1 + pair.1))
+}
+
+/// The kinds of noun the data does not count (the same as when it was
+/// counted): words that lean on another, pronouns, numbers.
+const SKIPPED_NOUNS: &[&str] = &[
+    "非自立",
+    "代名詞",
+    "数",
+    "接尾",
+    "特殊",
+    "接続詞的",
+    "動詞非自立的",
+    "引用文字列",
+];
+
+/// The key of a word in the collocation data: an inflecting word written
+/// with kanji and okurigana is its kanji stem (渡っ, 渡る, 渡れ → 渡〜,
+/// so every form is one word, and 描く is one word whether it was read
+/// かく or えがく where it was counted), any other word its spelling. Words in kana count only as katakana of two characters
+/// or more and hiragana nouns of three or more; `None` for the rest.
+pub(super) fn key(reading: &str, surface: &str, inflects: bool) -> Option<String> {
+    if prefer::kanji_count(surface) == 0 {
+        let count = surface.chars().count();
+        let all = |kind: Script| surface.chars().all(|c| script(c) == kind);
+        return ((count >= 2 && all(Script::Kata))
+            || (!inflects && count >= 3 && all(Script::Hira)))
+        .then(|| surface.to_string());
+    }
+    if inflects && let Some((_, stem_surface)) = stem(reading, surface) {
+        return Some(format!("{stem_surface}〜"));
+    }
+    Some(surface.to_string())
+}
+
+/// The spans (in characters of the reading) that the sentences of a pool
+/// write as different words in kanji. Two spellings whose kanji are the
+/// same ones, or part of the other's (友達 and 友だち, 子供 and 子ども),
+/// are one word written two ways, and not for the data to choose
+/// between.
+pub(super) fn contested_spans<'a>(
+    paths: impl Iterator<Item = &'a Path>,
+) -> HashSet<(usize, usize)> {
+    let mut spellings: HashMap<(usize, usize), Vec<HashSet<char>>> = HashMap::new();
+    for path in paths {
+        for node in &path.nodes {
+            let kanji: HashSet<char> = node
+                .surface
+                .chars()
+                .filter(|c| script(*c) == Script::Kanji)
+                .collect();
+            if !kanji.is_empty() {
+                let known = spellings.entry((node.start, node.end)).or_default();
+                if !known.contains(&kanji) {
+                    known.push(kanji);
+                }
+            }
+        }
+    }
+    spellings
+        .into_iter()
+        .filter(|(_, kanji)| {
+            kanji.iter().enumerate().any(|(i, a)| {
+                kanji[i + 1..]
+                    .iter()
+                    .any(|b| !a.is_subset(b) && !b.is_subset(a))
+            })
+        })
+        .map(|(span, _)| span)
+        .collect()
+}
+
+/// Whether two spellings of one stretch are one word written two ways:
+/// the kanji of one are those of the other, or some of them.
+fn same_word(a: &str, b: &str) -> bool {
+    let kanji = |text: &str| -> HashSet<char> {
+        text.chars()
+            .filter(|c| script(*c) == Script::Kanji)
+            .collect()
+    };
+    let (a, b) = (kanji(a), kanji(b));
+    a.is_subset(&b) || b.is_subset(&a)
+}
+
+/// The longest spelling looked up in the text before the reading, and
+/// the longest kanji stem.
+const CONTEXT_WORD_CHARS: usize = 8;
+const CONTEXT_STEM_CHARS: usize = 3;
+
+/// The words of the text before the reading that the data knows, in
+/// order — as well as they can be told without their readings: a run of
+/// kanji or katakana by its spelling, the longest first (猫, 工場,
+/// カメラ), and kanji followed by okurigana as the inflecting word of
+/// that stem (厚い → 厚〜). These are the words the first
+/// words of the reading stand next to: someone who converts 厚い and
+/// then types ほん has the same sentence as someone who types it in one
+/// go.
+pub(super) fn context_words(data: &CollocData, lctx: &str) -> Vec<u32> {
+    // Of the sentence being written only: the data was counted within
+    // sentences, and 橋を渡る。 says nothing about the はし that follows.
+    let lctx = lctx
+        .rsplit(|c| SENTENCE_END.contains(c))
+        .next()
+        .unwrap_or(lctx);
+    words_of(data, lctx)
+}
+
+/// The words of the text after the reading that the data knows, up to
+/// the end of the sentence (see `context_words`).
+pub(super) fn context_words_after(data: &CollocData, rctx: &str) -> Vec<u32> {
+    let rctx = rctx
+        .split(|c| SENTENCE_END.contains(c))
+        .next()
+        .unwrap_or(rctx);
+    words_of(data, rctx)
+}
+
+/// The words of a stretch of text that the data knows, in order (see
+/// `context_words`).
+fn words_of(data: &CollocData, text: &str) -> Vec<u32> {
+    const PARTICLES: &str = "をがはにでとものへやか";
+    let chars: Vec<char> = text.chars().collect();
+    let mut words = Vec::new();
+    let mut i = 0;
+    while i < chars.len() {
+        let first = script(chars[i]);
+        if !matches!(first, Script::Kanji | Script::Kata) {
+            i += 1;
+            continue;
+        }
+        let run = chars[i..]
+            .iter()
+            .take_while(|c| script(**c) == Script::Kanji)
+            .count();
+        // A noun by its spelling, the longest the data knows; not one
+        // that stops in the middle of a katakana word.
+        let noun = (1..=CONTEXT_WORD_CHARS.min(chars.len() - i))
+            .rev()
+            .find_map(|len| {
+                let cut_katakana = script(chars[i + len - 1]) == Script::Kata
+                    && chars
+                        .get(i + len)
+                        .is_some_and(|c| script(*c) == Script::Kata);
+                let word: String = chars[i..i + len].iter().collect();
+                (!cut_katakana && !(len == 1 && first == Script::Kata))
+                    .then(|| data.id(&word))
+                    .flatten()
+                    .map(|id| (id, len))
+            });
+        // Kanji with okurigana: an inflecting word — unless a noun the
+        // data knows takes the okurigana with it (気持ち, 手続き).
+        let stem = (first == Script::Kanji
+            && run <= CONTEXT_STEM_CHARS
+            && !noun.is_some_and(|(_, len)| len > run)
+            && chars
+                .get(i + run)
+                .is_some_and(|c| script(*c) == Script::Hira && !PARTICLES.contains(*c)))
+        .then(|| {
+            let stem: String = chars[i..i + run].iter().chain(&['〜']).collect();
+            data.id(&stem)
+        })
+        .flatten();
+        match (stem, noun) {
+            (Some(id), _) => {
+                words.push(id);
+                i += run;
+            }
+            (None, Some((id, len))) => {
+                words.push(id);
+                i += len;
+            }
+            (None, None) => i += 1,
+        }
+    }
+    words
+}
+
+impl InputMethodEngine {
+    /// The words around the reading — before it in `lctx`, after it in
+    /// `rctx` (see `context_words`); none without the data.
+    pub(super) fn colloc_context(&self, lctx: &str, rctx: &str) -> Around {
+        self.dicts
+            .colloc
+            .as_deref()
+            .map_or_else(Around::default, |data| Around {
+                before: context_words(data, lctx),
+                after: context_words_after(data, rctx),
+            })
+    }
+
+    /// Whether the data counts a word of the lattice, and as an inflecting
+    /// one: the same kinds of word as when the data was counted.
+    fn colloc_kind(lattice: &Lattice, node: &Node) -> Option<bool> {
+        match node.origin {
+            Origin::Data => {
+                let mut feature = lattice.data.feature(node.lid).split(',');
+                let (kind, sub, sub2) = (
+                    feature.next().unwrap_or(""),
+                    feature.next().unwrap_or(""),
+                    feature.next().unwrap_or(""),
+                );
+                match kind {
+                    "名詞" => (!SKIPPED_NOUNS.contains(&sub)
+                        && !(sub == "固有名詞" && sub2 == "人名"))
+                        .then_some(false),
+                    // 非自立 too (合う in 話し合う is tagged so, and the
+                    // lattice may take a plain 合う for it): the same
+                    // word as far as its namesakes go.
+                    "動詞" | "形容詞" => Some(true),
+                    "副詞" => Some(false),
+                    _ => None,
+                }
+            }
+            Origin::System | Origin::User | Origin::Learned => Some(false),
+            Origin::Kana | Origin::Through | Origin::Guess => None,
+        }
+    }
+
+    fn colloc_key(lattice: &Lattice, node: &Node) -> Option<String> {
+        let inflects = Self::colloc_kind(lattice, node)?;
+        let reading: String = lattice.r[node.start..node.end].iter().collect();
+        key(&reading, &node.surface, inflects)
+    }
+
+    /// The content words of the text before, of a sentence and of the
+    /// text after, in order.
+    fn colloc_words(
+        data: &CollocData,
+        lattice: &Lattice,
+        path: &Path,
+        around: &Around,
+    ) -> Vec<Counted> {
+        let before = &around.before;
+        let mut words: Vec<Counted> = before[before.len().saturating_sub(WINDOW)..]
+            .iter()
+            .map(|id| Counted {
+                at: None,
+                id: Some(*id),
+                near: Some(*id),
+                sentence: 0,
+            })
+            .collect();
+        let mut sentence = 0;
+        for (at, node) in path.nodes.iter().enumerate() {
+            if node.surface.chars().any(|c| SENTENCE_END.contains(c)) {
+                sentence += 1;
+            }
+            let Some(key) = Self::colloc_key(lattice, node) else {
+                continue;
+            };
+            let id = data.id(&key);
+            let noun = Self::colloc_kind(lattice, node) == Some(false)
+                && matches!(node.origin, Origin::Data | Origin::System);
+            words.push(Counted {
+                at: Some(at),
+                id,
+                near: id.or_else(|| noun.then(|| beginning(data, &node.surface)).flatten()),
+                sentence,
+            });
+        }
+        words.extend(around.after.iter().take(WINDOW).map(|id| Counted {
+            at: None,
+            id: Some(*id),
+            near: Some(*id),
+            sentence,
+        }));
+        words
+    }
+
+    /// The words of a sentence that are in kanji on a `contested`
+    /// stretch, each with the content words near it and the least they
+    /// say for it (0 for a word the data does not have). Near: next to
+    /// it, or within `WINDOW` of it — whichever says more. (厚い本を読む:
+    /// 厚い is what the book is; that books are read says little about
+    /// 厚い either way.)
+    fn colloc_support(
+        data: &CollocData,
+        lattice: &Lattice,
+        path: &Path,
+        contested: &HashSet<Span>,
+        around: &Around,
+    ) -> Vec<Judged> {
+        let words = Self::colloc_words(data, lattice, path, around);
+        let mut judged = Vec::new();
+        for (at, node) in path.nodes.iter().enumerate() {
+            if !contested.contains(&(node.start, node.end))
+                || prefer::kanji_count(&node.surface) == 0
+                || Self::is_users_own(lattice, node)
+            {
+                continue;
+            }
+            // (Not among `words`: a kind of word the data does not count
+            // — 頃, 事, a number.)
+            let i = words.iter().position(|word| word.at == Some(at));
+            let id = i.and_then(|i| words[i].id);
+            let (least, around) = match (i, id) {
+                (Some(i), Some(id)) => {
+                    let (next, wide) = (neighbours(&words, i, 1), neighbours(&words, i, WINDOW));
+                    let (by_next, by_wide) = (says(data, id, &next).0, says(data, id, &wide).0);
+                    if by_next > by_wide {
+                        (by_next, next)
+                    } else {
+                        (by_wide, wide)
+                    }
+                }
+                (Some(i), None) => (0.0, neighbours(&words, i, WINDOW)),
+                (None, _) => (0.0, Vec::new()),
+            };
+            judged.push(Judged {
+                span: (node.start, node.end),
+                surface: node.surface.clone(),
+                inflects: node.origin == Origin::Data
+                    && lattice.data.flags(node.lid) & pos::INFLECTS != 0,
+                everyday: node.origin == Origin::Data && node.cost <= rank::EVERYDAY_COST,
+                least,
+                id,
+                around,
+            });
+        }
+        judged
+    }
+
+    /// A name or a spelling the user picked: not up for judgement. (An
+    /// everyday word picked once among everyday namesakes is: the pick
+    /// says the user writes that word too, not that a cat is bought and
+    /// never kept.)
+    ///
+    /// A word that is only in the user's dictionary, never picked, is up
+    /// for it: はち is 捌 to someone who registered it, and still 蜂 in
+    /// 蜂に刺された — it gives way where the words around are plainly
+    /// for another, as any word the data cannot speak about does.
+    ///
+    /// So is a word of the lattice data that was picked (飴): the data
+    /// counts such a word, and 明日は雨が降る is what it is there to say.
+    fn is_users_own(lattice: &Lattice, node: &Node) -> bool {
+        node.learned > 0.0
+            && !Self::has_everyday_namesake(lattice, node)
+            && (node.picked || !node.own)
+            && (node.origin != Origin::Data || node.own)
+    }
+
+    /// What the collocation data says about each of a pool of sentences
+    /// (the same reading spelled differently): for every stretch that
+    /// the pool writes as different words in kanji, how far the words
+    /// around a sentence's word are behind what they say for the word
+    /// they like best there — 0 for that word, negative for the others.
+    ///
+    /// Relative, so that only words read alike are compared with each
+    /// other: a sentence that writes the stretch as part of a longer
+    /// word (重い荷物 as one dictionary entry) is neither for nor
+    /// against. One that leaves it in kana is neither, too — unless the words around are plainly for one of the
+    /// kanji (`PLAINLY`, and `KANA_CLEAR` ahead of the next), that one
+    /// is a verb or an adjective still written in kanji today, and the
+    /// model itself likes the kanji no less (`model`: its score for each
+    /// sentence, where it was asked): after ネクタイを, しめる is 締める
+    /// to the model too, and it was the lattice that put the kana first.
+    /// (A noun in kana is left alone: こと after 音楽 is not 琴.) All 0
+    /// without the data.
+    pub(super) fn colloc_scores(
+        &self,
+        lattice: &Lattice,
+        paths: &[&Path],
+        model: &[Option<f32>],
+        around: &Around,
+    ) -> Vec<f32> {
+        let Some(data) = self.dicts.colloc.as_deref() else {
+            return vec![0.0; paths.len()];
+        };
+        let contested = contested_spans(paths.iter().copied());
+        if contested.is_empty() || self.config.collocation <= 0.0 {
+            return vec![0.0; paths.len()];
+        }
+        // One word on one stretch has one support, whatever else differs
+        // between the sentences it stands in: the most any of them is
+        // sure of (a neighbour hidden in a longer dictionary entry, or
+        // left in kana, shows less).
+        let judged: Vec<Judged> = paths
+            .iter()
+            .flat_map(|path| Self::colloc_support(data, lattice, path, &contested, around))
+            .collect();
+        let mut seen: HashMap<(Span, &str), &Judged> = HashMap::new();
+        for word in &judged {
+            let known = seen
+                .entry((word.span, word.surface.as_str()))
+                .or_insert(word);
+            if word.least > known.least {
+                *known = word;
+            }
+        }
+        // ... and one word written two ways has one support, too: 観にいく
+        // and 観に行く are the same word to the lattice's dictionary, and
+        // only the first is one the data can look up (see `same_word`).
+        struct Word<'a> {
+            /// The least the words around say for it, where they say the
+            /// most, and those words.
+            least: f32,
+            around: &'a [u32],
+            /// What the data knows it as, under any of its spellings;
+            /// empty for a word it does not have, or a kind of word it
+            /// does not count.
+            ids: Vec<u32>,
+            inflects: bool,
+            everyday: bool,
+        }
+        let support: HashMap<(Span, &str), Word> = seen
+            .iter()
+            .map(|((span, surface), word)| {
+                let mut family: Vec<(&str, &Judged)> = seen
+                    .iter()
+                    .filter(|((other, spelling), _)| other == span && same_word(surface, spelling))
+                    .map(|((_, spelling), word)| (*spelling, *word))
+                    .collect();
+                // (In a fixed order, so that equals are told apart the
+                // same way every time.)
+                family.sort_by(|a, b| b.1.least.total_cmp(&a.1.least).then(a.0.cmp(b.0)));
+                let lead = family[0].1;
+                let word = Word {
+                    least: lead.least,
+                    around: &lead.around,
+                    ids: family.iter().filter_map(|(_, word)| word.id).collect(),
+                    inflects: word.inflects,
+                    everyday: word.everyday,
+                };
+                ((*span, *surface), word)
+            })
+            .collect();
+        // The most that can be said for a word: what the words around it
+        // surely say where they say the most, or what `around` (the
+        // words around a rival, where they say the most for the rival)
+        // may say for it at best. What the table does not list does not
+        // count against a word: two rare words never seen together may
+        // still belong together.
+        let at_most = |word: &Word, around: &[u32]| -> f32 {
+            word.ids
+                .iter()
+                .map(|id| says(data, *id, around).1)
+                .fold(word.least, f32::max)
+        };
+        // Per stretch: the best-supported word (every spelling of it),
+        // how far ahead it is of the next everyday word (a rare spelling
+        // of the same word — 顕す beside 現す — is as well supported and
+        // no rival), and whether a word left in kana is to be taken for
+        // it.
+        struct Best<'a> {
+            sum: f32,
+            surfaces: Vec<&'a str>,
+            /// The words around it, where they say the most for it.
+            around: &'a [u32],
+            ahead: f32,
+            for_kana: bool,
+            /// The model's best score for a sentence with this word.
+            model: Option<f32>,
+        }
+        let mut best: HashMap<Span, Best> = HashMap::new();
+        let mut ordered: Vec<(&(Span, &str), &Word)> = support.iter().collect();
+        ordered.sort_by(|a, b| b.1.least.total_cmp(&a.1.least).then(a.0.1.cmp(b.0.1)));
+        for ((span, surface), word) in ordered {
+            let top = best.entry(*span).or_insert(Best {
+                sum: word.least,
+                surfaces: Vec::new(),
+                around: word.around,
+                ahead: f32::INFINITY,
+                for_kana: false,
+                model: None,
+            });
+            if word.least >= top.sum {
+                top.surfaces.push(surface);
+                top.for_kana |= word.inflects && !rank::is_old_kanji(surface);
+            } else if word.everyday {
+                top.ahead = top.ahead.min(top.sum - at_most(word, top.around));
+            }
+        }
+        // A sentence is judged by what it writes on each stretch — one
+        // word or several (進め|る for 進める: the same spelling, the
+        // same word).
+        let written = |path: &Path, span: &Span| -> Option<String> {
+            let inside: Vec<&Node> = path
+                .nodes
+                .iter()
+                .filter(|n| n.start >= span.0 && n.end <= span.1)
+                .collect();
+            (inside.first()?.start == span.0
+                && inside.last()?.end == span.1
+                && !inside.iter().any(|n| Self::is_users_own(lattice, n)))
+            .then(|| inside.iter().map(|n| n.surface.as_str()).collect())
+        };
+        for (span, top) in best.iter_mut() {
+            top.model = paths
+                .iter()
+                .zip(model)
+                .filter(|(path, _)| {
+                    written(path, span).is_some_and(|text| top.surfaces.contains(&text.as_str()))
+                })
+                .filter_map(|(_, score)| *score)
+                .reduce(f32::max);
+        }
+        paths
+            .iter()
+            .zip(model)
+            .map(|(path, own)| {
+                let behind: f32 = best
+                    .iter()
+                    // Where the words around are for none of the words
+                    // (完璧な ほかん を求める: neither 保管 nor 補完 was
+                    // seen there), which one they are less against is no
+                    // evidence.
+                    .filter(|(_, best)| best.sum >= SUPPORTED)
+                    .filter_map(|(span, best)| {
+                        let text = written(path, span)?;
+                        if prefer::kanji_count(&text) == 0 {
+                            // Kana: only where the model, too, would
+                            // rather have the kanji (it was the lattice
+                            // that put the kana first). 鼻をかむ stays,
+                            // however often 鼻を噛む is written.
+                            let agreed = match (best.model, own) {
+                                (Some(kanji), Some(kana)) => kanji >= *kana - KANA_MODEL,
+                                _ => false,
+                            };
+                            return (agreed
+                                && best.for_kana
+                                && best.sum >= PLAINLY
+                                && best.ahead >= KANA_CLEAR)
+                                .then_some(-best.sum);
+                        }
+                        if best.surfaces.contains(&text.as_str()) {
+                            return Some(0.0);
+                        }
+                        // The most that can be said for this word against
+                        // the least that is said for the best. A little
+                        // less support is no evidence either. A word the
+                        // data cannot speak about (頃 is no content word
+                        // to the text it was counted from; 詳解 is too
+                        // rare for it) gives way only where the words
+                        // around are plainly for another — as kana does.
+                        let word = support.get(&(*span, text.as_str()))?;
+                        (!word.ids.is_empty() || best.sum >= PLAINLY)
+                            .then(|| (at_most(word, best.around) - best.sum + SAME).min(0.0))
+                    })
+                    .sum();
+                (self.config.collocation * behind).max(-MOST_AGAINST)
+            })
+            .collect()
+    }
+
+    /// `path` with one word replaced by a namesake that the words around
+    /// it are seen with far more often (あつい本: 熱い → 厚い), likeliest
+    /// first. A name or a spelling the user picked stays (see
+    /// `colloc_support`).
+    pub(super) fn colloc_swaps(
+        &self,
+        lattice: &Lattice,
+        path: &Path,
+        around: &Around,
+    ) -> Vec<String> {
+        let Some(data) = self.dicts.colloc.as_deref() else {
+            return Vec::new();
+        };
+        let words = Self::colloc_words(data, lattice, path, around);
+        let mut swaps: Vec<(f32, String)> = Vec::new();
+        for (i, word) in words.iter().enumerate() {
+            let Some(at) = word.at else {
+                continue;
+            };
+            let node = &path.nodes[at];
+            if prefer::kanji_count(&node.surface) == 0
+                || Self::is_users_own(lattice, node)
+                || !matches!(node.origin, Origin::Data | Origin::System)
+            {
+                continue;
+            }
+            // The least the words near it say for another word over the
+            // most they may say for the one that is there — those next
+            // to it, or those within `WINDOW`, whichever shows more.
+            let arounds: Vec<Vec<u32>> = [1, WINDOW]
+                .into_iter()
+                .map(|window| neighbours(&words, i, window))
+                .filter(|around| !around.is_empty())
+                .collect();
+            if arounds.is_empty() {
+                continue;
+            }
+            let gain = |other: u32| {
+                arounds
+                    .iter()
+                    .map(|around| {
+                        let own = word.id.map_or(0.0, |id| says(data, id, around).1);
+                        says(data, other, around).0 - own
+                    })
+                    .fold(f32::NEG_INFINITY, f32::max)
+            };
+            let inflects = lattice.data.flags(node.lid) & pos::INFLECTS != 0;
+            let best = lattice
+                .words_at(node.start)
+                .iter()
+                .filter(|other| {
+                    other.end == node.end
+                        && other.surface != node.surface
+                        && other.origin == Origin::Data
+                        && other.learned >= 0.0
+                        && prefer::kanji_count(&other.surface) > 0
+                        && other.cost <= node.cost + SWAP_COST
+                        // An inflecting word in the same form, so that
+                        // the sentence reads on the same way.
+                        && (!inflects || (other.lid == node.lid && other.rid == node.rid))
+                        && Self::colloc_kind(lattice, other) == Some(inflects)
+                })
+                .filter_map(|other| {
+                    let id = data.id(&Self::colloc_key(lattice, other)?)?;
+                    Some((gain(id), other))
+                })
+                .filter(|(gain, _)| *gain >= SWAP_GAIN)
+                .max_by(|a, b| a.0.total_cmp(&b.0));
+            if let Some((gain, other)) = best {
+                let text: String = path
+                    .nodes
+                    .iter()
+                    .enumerate()
+                    .map(|(k, n)| {
+                        if k == at {
+                            other.surface.as_str()
+                        } else {
+                            n.surface.as_str()
+                        }
+                    })
+                    .collect();
+                swaps.push((gain, text));
+            }
+        }
+        swaps.sort_by(|a, b| b.0.total_cmp(&a.0));
+        swaps.truncate(SWAPS);
+        swaps.into_iter().map(|(_, text)| text).collect()
+    }
+}
diff --git a/karukan-im/core/src/core/engine/conversion.rs b/karukan-im/core/src/core/engine/conversion.rs
index c694793..5688de8 100644
--- a/karukan-im/core/src/core/engine/conversion.rs
+++ b/karukan-im/core/src/core/engine/conversion.rs
@@ -2,7 +2,7 @@
 //! handling, and commit. Model dispatch lives in the sibling `model`
 //! module, the Ctrl+R source views in `filter`, live chunking in `chunk`.
 
-use std::collections::HashSet;
+use std::collections::{HashMap, HashSet};
 
 use tracing::debug;
 
@@ -19,16 +19,16 @@ const MAX_PREDICTIVE_SUGGESTIONS: usize = 3;
 
 /// Min typed characters before predictive dictionary lookup kicks in — a
 /// single key would flood the list from a large dictionary
-const MIN_PREDICTIVE_PREFIX_CHARS: usize = 2;
+pub(super) const MIN_PREDICTIVE_PREFIX_CHARS: usize = 2;
 
 /// What the dictionaries hold for a reading, by how each entry matched.
 /// Both lists run user dictionary first, then system.
 pub(super) struct DictionaryHits {
     /// Entries registered under the typed reading itself.
-    exact: Vec<AnnotatedCandidate>,
+    pub(super) exact: Vec<AnnotatedCandidate>,
     /// Entries whose reading extends it (けいざい → 経済移民): longer words
     /// the user may not have meant. Each carries its full reading.
-    predictive: Vec<AnnotatedCandidate>,
+    pub(super) predictive: Vec<AnnotatedCandidate>,
 }
 
 impl DictionaryHits {
@@ -48,6 +48,144 @@ enum TailConstraint {
     Dead,
 }
 
+/// Where the first symbols of a reading sit in the list, and how many.
+const SYMBOL_SLOT: usize = 4;
+const SYMBOLS_LIFTED: usize = 4;
+
+/// ほし is typed for ☆ as often as for 星: the first plain symbols the
+/// symbol table has for the reading move up to the fifth to eighth place
+/// instead of trailing every dictionary word (Mozc places them likewise).
+pub(super) fn lift_symbols(list: &mut Vec<AnnotatedCandidate>) {
+    let is_symbol = |c: &AnnotatedCandidate| {
+        c.source == CandidateSource::Rewriter
+            && !c.text.is_empty()
+            && c.text
+                .chars()
+                .all(|ch| !ch.is_alphanumeric() && (ch as u32) < 0x1_0000)
+    };
+    let found: Vec<usize> = list
+        .iter()
+        .enumerate()
+        .filter(|(_, c)| is_symbol(c))
+        .map(|(i, _)| i)
+        .take(SYMBOLS_LIFTED)
+        .collect();
+    for (n, from) in found.into_iter().enumerate() {
+        let to = SYMBOL_SLOT + n;
+        if from > to {
+            let symbol = list.remove(from);
+            list.insert(to, symbol);
+        }
+    }
+}
+
+/// Whether `reading` is a ＠ character lookup (＠こいし): the user
+/// dictionaries list a character's names and skills under ＠ + name.
+pub(super) fn is_character_query(reading: &str) -> bool {
+    reading.starts_with(['＠', '@']) && reading.chars().count() > 1
+}
+
+/// Whether `reading` holds any hiragana or katakana (full or half width).
+pub(super) fn has_kana(reading: &str) -> bool {
+    reading.chars().any(|c| {
+        ('\u{3041}'..='\u{309F}').contains(&c)
+            || ('\u{30A0}'..='\u{30FF}').contains(&c)
+            || ('\u{FF66}'..='\u{FF9F}').contains(&c)
+    })
+}
+
+/// Whether `text` is written in Latin letters only — ASCII or full-width
+/// letters, digits, spaces and punctuation, with at least one letter
+/// (KAI, Lulu, LuLu!!, ｒｕｒｕ). Greek, kana and kanji are not.
+pub(super) fn is_latin_only(text: &str) -> bool {
+    let mut letter = false;
+    for c in text.chars() {
+        let half = if ('\u{FF01}'..='\u{FF5E}').contains(&c) {
+            char::from_u32(c as u32 - 0xFEE0).unwrap_or(c)
+        } else if c == '\u{3000}' {
+            ' '
+        } else {
+            c
+        };
+        if !half.is_ascii() || half.is_ascii_control() {
+            return false;
+        }
+        letter |= half.is_ascii_alphabetic();
+    }
+    letter
+}
+
+/// Whether `text` holds a piece of romaji: three or more lowercase Latin
+/// letters in a row with no capital or digit beside them (mimiが好きです,
+/// macoら). Tシャツ, USBメモリ and iPhone do not count.
+pub(super) fn has_romaji_fragment(text: &str) -> bool {
+    let chars: Vec<char> = text.chars().collect();
+    let mut i = 0;
+    while i < chars.len() {
+        if !chars[i].is_ascii_alphanumeric() {
+            i += 1;
+            continue;
+        }
+        let start = i;
+        while i < chars.len() && chars[i].is_ascii_alphanumeric() {
+            i += 1;
+        }
+        let run = &chars[start..i];
+        if run.len() >= 3 && run.iter().all(|c| c.is_ascii_lowercase()) {
+            return true;
+        }
+    }
+    false
+}
+
+/// Whether `surface` has kana that do not spell `reading`: な〜ん, なァに
+/// and 何あに, which the system dictionary lists for なに. Such an entry
+/// is a nickname or a drawn-out way of saying the word that somebody
+/// tagged with the plain word's reading; offered for なに it is a
+/// candidate for something that was not typed.
+///
+/// A spelling all in kana must be the reading, in hiragana or katakana,
+/// and nothing else: トモダチ☆★ and ありがとう・・・ are the reading
+/// with decoration, which nobody typed either. One with kanji must have
+/// its kana in the reading, in their order (食べる in たべる).
+pub(super) fn misspells(reading: &str, surface: &str) -> bool {
+    let is_kana = |c: char| matches!(c, '\u{3041}'..='\u{3094}' | '\u{30A1}'..='\u{30F4}' | 'ー');
+    if !reading.chars().all(is_kana) {
+        return false;
+    }
+    let mut spelled: Vec<char> = Vec::new();
+    let (mut other, mut marks) = (false, false);
+    for c in surface.chars() {
+        if is_kana(c) {
+            spelled.push(match c {
+                '\u{30A1}'..='\u{30F4}' => char::from_u32(c as u32 - 0x60).unwrap_or(c),
+                _ => c,
+            });
+        } else if c.is_alphanumeric() {
+            other = true;
+        } else if !"・＝=゠ 　".contains(c) {
+            // (The marks inside a name are part of how it is written:
+            // レオナルド・ダ・ヴィンチ.)
+            marks = true;
+        }
+    }
+    if spelled.is_empty() {
+        return false;
+    }
+    if !other {
+        return marks || !spelled.iter().copied().eq(reading.chars());
+    }
+    let mut rest = reading.chars();
+    !spelled.iter().all(|c| rest.any(|r| r == *c))
+}
+
+/// What `alphabet_candidates = false` keeps out of a kana reading's model
+/// answers: English-only text and romaji fragments.
+pub(super) fn is_unwanted_latin(reading: &str, text: &str) -> bool {
+    is_latin_only(text)
+        || (!reading.chars().any(|c| c.is_ascii_alphabetic()) && has_romaji_fragment(text))
+}
+
 /// Mozc-style width/script annotation for a pure-kana candidate, or `None`
 /// if the text mixes scripts or contains kanji/punctuation. Used to label
 /// `あ` / `ア` / `ｱ` candidates in the conversion list.
@@ -66,13 +204,13 @@ pub(super) fn width_annotation(text: &str) -> Option<&'static str> {
 /// Two push paths exist: [`push`] dedups by text (skips duplicates), and
 /// [`push_force`] always inserts (used for learning candidates that should
 /// appear at the top even if a later source re-emits the same text).
-struct CandidateBuilder {
+pub(super) struct CandidateBuilder {
     candidates: Vec<AnnotatedCandidate>,
     seen: HashSet<String>,
 }
 
 impl CandidateBuilder {
-    fn new() -> Self {
+    pub(super) fn new() -> Self {
         Self {
             candidates: Vec::new(),
             seen: HashSet::new(),
@@ -80,7 +218,7 @@ impl CandidateBuilder {
     }
 
     /// Push a candidate if its text hasn't been seen yet.
-    fn push(&mut self, ac: AnnotatedCandidate) {
+    pub(super) fn push(&mut self, ac: AnnotatedCandidate) {
         if self.seen.insert(ac.text.clone()) {
             self.candidates.push(ac);
         }
@@ -118,6 +256,7 @@ impl InputMethodEngine {
         // displayed candidate survives even if re-inference diverges.
         let prev_suggest_text = self.live_text_with_pending();
         self.live.shown = false;
+        self.phrase_edit = None;
 
         if reading.is_empty() {
             return EngineResult::consumed();
@@ -139,8 +278,49 @@ impl InputMethodEngine {
         {
             candidates.insert(
                 0,
-                AnnotatedCandidate::new(prev_suggest_text, CandidateSource::Model),
+                AnnotatedCandidate::new(prev_suggest_text.clone(), CandidateSource::Model),
             );
+        } else if candidates
+            .first()
+            .is_some_and(|c| c.source == CandidateSource::Model)
+            && let Some(at) = candidates.iter().position(|c| c.text == prev_suggest_text)
+        {
+            // Two model answers disagree (live conversion fell back to the
+            // light model, or judged a learned word differently): Space
+            // starts from the text on screen, not from another one.
+            let shown = candidates.remove(at);
+            candidates.insert(0, shown);
+        }
+
+        // What a choice is compared with when it is learned is what was
+        // on the screen before Space — the live conversion's text — and
+        // without one the candidate the list opens on, whichever step put
+        // it there. (The list may open on another text than the screen
+        // showed: a word of the user's dictionary for the whole reading
+        // comes first. Taking that one with Enter is a choice against
+        // what live conversion had put, and is learned as one.)
+        let on_screen = (!prev_suggest_text.is_empty()).then_some(prev_suggest_text.as_str());
+        if let Some(memo) = &mut self.rank_memo
+            && let Some(tail) = on_screen
+                .and_then(|text| text.strip_prefix(memo.prefix.as_str()))
+                .filter(|tail| {
+                    memo.paths.contains_key(*tail)
+                        || memo.lattice.price(tail, memo.left, memo.right).is_some()
+                })
+                .or_else(|| {
+                    candidates
+                        .first()
+                        .and_then(|first| first.text.strip_prefix(memo.prefix.as_str()))
+                })
+        {
+            if !memo.paths.contains_key(tail)
+                && let Some(path) = memo.lattice.price(tail, memo.left, memo.right)
+            {
+                memo.paths.insert(tail.to_string(), path);
+            }
+            if memo.paths.contains_key(tail) {
+                memo.leader = tail.to_string();
+            }
         }
 
         if candidates.is_empty() {
@@ -226,6 +406,22 @@ impl InputMethodEngine {
         let mut exact = Vec::new();
         let mut predictive = Vec::new();
         let mut seen = HashSet::new();
+        // かい → KAI: an English word or romaji spelling is not what a kana
+        // reading asks for. Marking them seen also keeps them out of the
+        // predictive pass below.
+        // ＠ readings list a character's skills, and some are English
+        // (WHITE FANG 465): keep them.
+        let drop_latin =
+            !self.config.alphabet_candidates && has_kana(reading) && !is_character_query(reading);
+        // (da・ka・ra is Latin letters with marks between them.)
+        let latin = |surface: &str| {
+            is_latin_only(surface)
+                || (surface.chars().any(|c| c.is_ascii_alphabetic())
+                    && surface
+                        .chars()
+                        .all(|c| c.is_ascii() || !c.is_alphanumeric()))
+        };
+        let wanted = |surface: &str| !(drop_latin && latin(surface));
 
         // Exact matches, user dictionary first — only when no romaji tail
         // is pending (an exact hit on the base would ignore the typed
@@ -241,7 +437,10 @@ impl InputMethodEngine {
                 if exact.len() >= limit {
                     break;
                 }
-                if seen.insert(cand.surface.clone()) {
+                // (The user's dictionaries say what they say.)
+                let junk =
+                    source == CandidateSource::Dictionary && misspells(reading, &cand.surface);
+                if !junk && wanted(&cand.surface) && seen.insert(cand.surface.clone()) {
                     exact.push(AnnotatedCandidate::new(cand.surface.clone(), source));
                 }
             }
@@ -252,7 +451,8 @@ impl InputMethodEngine {
         // rides on the candidate so selecting it commits and records under
         // the right key.
         let constraint = self.tail_constraint(pending);
-        if reading.chars().count() >= min_prefix_chars
+        if self.config.prediction
+            && reading.chars().count() >= min_prefix_chars
             && !matches!(constraint, TailConstraint::Dead)
         {
             let mut budget = predictive_limit;
@@ -272,7 +472,7 @@ impl InputMethodEngine {
                     if budget == 0 || exact.len() + predictive.len() >= limit {
                         break;
                     }
-                    if seen.insert(m.candidate.surface.clone()) {
+                    if wanted(&m.candidate.surface) && seen.insert(m.candidate.surface.clone()) {
                         budget -= 1;
                         predictive.push(
                             AnnotatedCandidate::new(m.candidate.surface.clone(), source)
@@ -323,26 +523,105 @@ impl InputMethodEngine {
         // just means no model candidates: symbol-only and early keystrokes
         // still get dictionary/rewriter/fallback candidates. Loading here
         // synchronously would block the key-event thread on the download.
-        let candidates = self.model_candidates(reading, num_candidates);
+        // A ＠ lookup the user dictionaries answer (＠こいし) is a list, not
+        // text to convert: the model would only add ＠小石 / ＠Koiし.
+        let listed = is_character_query(reading)
+            && self
+                .dicts
+                .user
+                .as_ref()
+                .is_some_and(|d| d.exact_match_search(reading).is_some());
+        // With the lattice data the list comes from the ranking of model,
+        // lattice and learning record together (see `rank`, `ranked`).
+        // What follows is how it is done without: the model alone, with
+        // the dictionaries respelling its words.
+        if !listed
+            && let Some(list) =
+                self.build_ranked_candidates(reading, base, pending, num_candidates, learning)
+        {
+            return list;
+        }
+        let candidates = if listed {
+            Vec::new()
+        } else {
+            self.model_candidates(reading, num_candidates)
+        };
 
         let hiragana = reading.to_string();
-        let katakana = karukan_engine::hiragana_to_katakana(reading);
+
+        // What is preferred for the span the model converts (the whole
+        // reading unless it is long or starts with digits): the learned
+        // surface when the text on the left does not argue against it, a
+        // counter after a number (18さい → 18歳), and learned words inside
+        // the model's sentence. Live conversion asks the same questions of
+        // the same span, so Space confirms what was on screen.
+        let use_learning = learning == LearningLookup::Use;
+        let (prefix, span, span_lctx) = self.span_parts(reading);
+        let whole = prefix.is_empty();
+        let span_top: Option<String> = candidates
+            .first()
+            .and_then(|c| c.strip_prefix(prefix.as_str()))
+            .map(str::to_string);
+        let pick = if listed || span.is_empty() {
+            None
+        } else {
+            self.preferred_surface(&span, &span_lctx, span_top.as_deref(), use_learning)
+        };
+        let in_sentence = match (&pick, &span_top) {
+            (None, Some(top)) if !listed => {
+                self.respell_sentence(&span, &span_lctx, top, use_learning, ModelRole::Main)
+            }
+            _ => prefer::SentenceLearning::default(),
+        };
+        let learned_first = matches!(pick, Some((_, CandidateSource::Learning)));
 
         let mut builder = CandidateBuilder::new();
 
-        // 1. Learning cache candidates (highest priority).
-        //    Force-inserted so they win against duplicate text from later sources.
+        // 1. Learning cache candidates (highest priority), unless the
+        //    context argues against them: then the model's answer for this
+        //    context leads and they follow it (18|さい: 歳 before a learned 再).
         //    Skipped when the caller asks for a learning-free conversion (Tab key).
-        if learning == LearningLookup::Use {
+        //    Only exact matches go first: a learned reading that merely
+        //    starts with the typed one (るるはその for るる) is a past
+        //    sentence, not this word, and waits with the other predictive
+        //    candidates in step 4.
+        let mut learned_predictive = Vec::new();
+        let mut learned_exact = Vec::new();
+        if use_learning {
             for c in self.lookup_learning_candidates(reading) {
                 // Exact matches have reading == input reading; use None to avoid redundancy
                 let cand_reading = c.reading.filter(|r| r != reading);
-                builder.push_force(
-                    AnnotatedCandidate::new(c.text, CandidateSource::Learning)
-                        .with_reading(cand_reading),
-                );
+                let ac = AnnotatedCandidate::new(c.text, CandidateSource::Learning)
+                    .with_reading(cand_reading);
+                if ac.reading.is_some() {
+                    learned_predictive.push(ac);
+                } else if whole {
+                    learned_exact.push(ac);
+                } else {
+                    // A whole composition learned as it stands (18さい): the
+                    // span's judgement does not cover it.
+                    builder.push_force(ac);
+                }
             }
         }
+        if let Some((surface, source)) = &pick {
+            builder.push(AnnotatedCandidate::new(
+                format!("{prefix}{surface}"),
+                *source,
+            ));
+        }
+        if !learned_first
+            && !learned_exact.is_empty()
+            && let Some(best) = candidates.first()
+        {
+            builder.push(AnnotatedCandidate::new(
+                best.clone(),
+                CandidateSource::Model,
+            ));
+        }
+        for ac in learned_exact {
+            builder.push(ac);
+        }
 
         // 2. Exact user dictionary matches: what the user registered for
         //    this very reading outranks the model.
@@ -362,7 +641,236 @@ impl InputMethodEngine {
             builder.push(ac);
         }
 
-        // 3. Model inference results
+        // 3. Model inference results. With `alphabet_candidates = false` a
+        //    kana reading gets no Latin-only sentence from the model either
+        //    (るる → Lulu).
+        let drop_latin =
+            !self.config.alphabet_candidates && has_kana(reading) && !is_character_query(reading);
+        let mut candidates = candidates;
+        let swaps: Vec<String> = match candidates.first() {
+            // One word of the model's best sentence, swapped for its other
+            // dictionary spellings (何々の旅に → 何々の度に). The dictionaries
+            // below only match the whole reading, so inside a sentence these
+            // are the only dictionary alternatives there are.
+            Some(best) => self
+                .word_swap_candidates(reading, best, drop_latin)
+                .into_iter()
+                .filter(|t| !(drop_latin && is_unwanted_latin(reading, t)))
+                .collect(),
+            None => Vec::new(),
+        };
+        // Every other word of the sentence, in every spelling the
+        // dictionaries have for it (see `word_alternatives`).
+        let mut loose: HashSet<String> = HashSet::new();
+        let mut recuts: HashSet<String> = HashSet::new();
+        // What `kanji_preference` does not put first: another word or
+        // another cut is not "the same in kanji", and a word that is as
+        // good as always left in kana stays so (ありがとう).
+        let mut not_for_kanji_preference: HashSet<String> = HashSet::new();
+        let mut swaps = swaps;
+        // Those that may take the lead unasked, with the margin each may
+        // trail by and still do so (see `may_lead`).
+        let mut common: HashMap<String, f32> = HashMap::new();
+        if let Some(top) = &span_top
+            && !listed
+        {
+            let alternatives = self.word_alternatives(&span, top, drop_latin);
+            for (alternative, margin) in self.may_lead(&alternatives, ModelRole::Main) {
+                common.insert(format!("{prefix}{}", alternative.text), margin);
+            }
+            for alternative in alternatives {
+                let text = format!("{prefix}{}", alternative.text);
+                if !alternative.kana || alternative.kana_usual {
+                    not_for_kanji_preference.insert(text.clone());
+                }
+                if !alternative.kana {
+                    loose.insert(text.clone());
+                }
+                if !swaps.contains(&text) {
+                    swaps.push(text);
+                }
+            }
+            // The same kana cut into words at other places (くろきちょう:
+            // 黒き蝶 → 黒木町, 黒基調; see `lattice`), dealt in among the
+            // respellings so that a tight budget keeps some of each.
+            let mut recut: Vec<String> = Vec::new();
+            for found in self.lattice_alternatives(&span, top, drop_latin) {
+                let text = format!("{prefix}{}", found.text);
+                // A cut that holds a word the user chose before may lead
+                // as long as the model does not find it far-fetched.
+                if found.learned {
+                    common
+                        .entry(text.clone())
+                        .or_insert(prefer::LEARNED_RECUT_MARGIN);
+                }
+                if !swaps.contains(&text) {
+                    recut.push(text);
+                }
+            }
+            recuts.extend(recut.iter().cloned());
+            let mut recut = recut.into_iter();
+            let mut dealt: Vec<String> = Vec::new();
+            for (at, text) in std::mem::take(&mut swaps).into_iter().enumerate() {
+                dealt.push(text);
+                if at % 2 == 1 {
+                    dealt.extend(recut.next());
+                }
+            }
+            dealt.extend(recut);
+            swaps = dealt;
+        }
+        let answered = !candidates.is_empty();
+        candidates.retain(|t| !(drop_latin && is_unwanted_latin(reading, t)));
+        // Every answer was English (あっぷでーと → Update): the model's
+        // choice among the Japanese spellings stands in for it.
+        if answered && candidates.is_empty() && whole && !listed {
+            candidates.push(self.japanese_instead(&span, &span_lctx));
+        }
+        // The other beams, the swaps and the word alternatives are judged
+        // together by the main model: its likeliest first, and nothing it
+        // finds far-fetched next to its best answer (耳が主基です,
+        // で着ていない). A sentence it finds clearly more natural than its
+        // own first answer takes the lead — greedy decoding does not always
+        // find its likeliest sentence — and so does, with
+        // `kanji_preference`, one that writes more of the words in kanji
+        // without falling far behind (いろんな単語 → 色んな単語). Then the
+        // other words get their turn against the new leader
+        // (皮の箸 → 皮の橋 → 川の橋).
+        let mut swap_texts: HashSet<String> = swaps.iter().cloned().collect();
+        if let Some(best) = candidates.first().cloned() {
+            let mut pool = candidates.split_off(1);
+            for text in swaps {
+                if text != best && !pool.contains(&text) {
+                    pool.push(text);
+                }
+            }
+            // Scoring costs time in proportion to what is scored: a long
+            // sentence gets fewer alternatives than a short one.
+            let budget = (prefer::SCORE_BUDGET_CHARS / span.chars().count().max(1))
+                .clamp(prefer::MIN_SCORED, prefer::MAX_SCORED);
+            pool.truncate(budget);
+            let mut leader = best;
+            let mut passed: Vec<String> = Vec::new();
+            let mut ceiling = f32::NEG_INFINITY;
+            let mut known: HashMap<String, f32> = HashMap::new();
+            for round in 0..=prefer::MAX_RESPELL_ROUNDS {
+                let Some((top, ranked)) =
+                    self.rank_by_model(&prefix, &span, &span_lctx, &leader, pool.clone(), &loose)
+                else {
+                    break;
+                };
+                ceiling = ceiling.max(top);
+                known.insert(leader.clone(), top);
+                known.extend(ranked.iter().map(|(score, text)| (text.clone(), *score)));
+                pool = ranked.iter().map(|(_, text)| text.clone()).collect();
+                if round == prefer::MAX_RESPELL_ROUNDS || listed {
+                    break;
+                }
+                let more_natural = ranked
+                    .first()
+                    .filter(|(score, _)| *score >= ceiling + prefer::ADOPT_MARGIN);
+                let more_kanji = || {
+                    let margin = self.config.kanji_preference;
+                    let kanji = prefer::kanji_count(&leader);
+                    ranked.iter().find(|(score, text)| {
+                        margin > 0.0
+                            && *score >= ceiling - margin
+                            && prefer::kanji_count(text) > kanji
+                            && !not_for_kanji_preference.contains(text)
+                            && !recuts.contains(text)
+                    })
+                };
+                let unasked = || {
+                    ranked.iter().find(|(score, text)| {
+                        common
+                            .get(text)
+                            .is_some_and(|margin| *score >= ceiling - margin)
+                    })
+                };
+                let Some((score, next)) =
+                    more_natural.or_else(more_kanji).or_else(unasked).cloned()
+                else {
+                    break;
+                };
+                ceiling = ceiling.max(score);
+                pool.retain(|text| *text != next);
+                passed.insert(0, std::mem::replace(&mut leader, next));
+                if let Some(tail) = leader.strip_prefix(prefix.as_str()) {
+                    let alternatives = self.word_alternatives(&span, tail, drop_latin);
+                    common = self
+                        .may_lead(&alternatives, ModelRole::Main)
+                        .into_iter()
+                        .map(|(alternative, margin)| {
+                            (format!("{prefix}{}", alternative.text), margin)
+                        })
+                        .collect();
+                    for alternative in alternatives {
+                        let kana = alternative.kana;
+                        let text = format!("{prefix}{}", alternative.text);
+                        if text == leader || passed.contains(&text) || pool.contains(&text) {
+                            continue;
+                        }
+                        if !kana || alternative.kana_usual {
+                            not_for_kanji_preference.insert(text.clone());
+                        }
+                        if !kana {
+                            loose.insert(text.clone());
+                        }
+                        swap_texts.insert(text.clone());
+                        pool.push(text);
+                    }
+                }
+            }
+            // Behind the leader, everything in the model's order (what it
+            // could not score keeps its place at the end).
+            passed.extend(pool);
+            passed.sort_by(|a, b| {
+                let score = |text: &String| known.get(text).copied().unwrap_or(f32::NEG_INFINITY);
+                score(b).total_cmp(&score(a))
+            });
+            candidates.clear();
+            candidates.push(leader);
+            candidates.extend(passed);
+        }
+        // Learned words inside the model's sentence: ahead of it when the
+        // context accepts them, right behind it otherwise.
+        let mut respelled: Vec<String> = in_sentence
+            .alternatives
+            .iter()
+            .map(|s| format!("{prefix}{s}"))
+            .collect();
+        if let Some(sentence) = &in_sentence.accepted {
+            candidates.insert(0, format!("{prefix}{sentence}"));
+            respelled.insert(0, candidates[1].clone());
+        }
+        if !candidates.is_empty() {
+            let rest = candidates.split_off(1);
+            candidates.extend(respelled);
+            candidates.extend(rest);
+        }
+        // The dictionary's own order knows nothing of the text on the left:
+        // the model orders the first of the exact matches for this context,
+        // steadied by how common each word is, and the best of them goes
+        // ahead of the model's answer when that answer is just another of
+        // these words (ぼく: 僕 before 朴). Symbols and emoji that the
+        // dictionary files hold wait for the curated symbol table below
+        // (はーと: ♡ ♥ before 💓 💕 💖).
+        let (system_exact, pictographs): (Vec<_>, Vec<_>) = system_exact
+            .into_iter()
+            .partition(|c| c.text.chars().any(char::is_alphanumeric));
+        let system_exact = if whole && pending.is_empty() && !listed {
+            let top = candidates.first().cloned();
+            let (ordered, ahead) =
+                self.order_by_model(&span, &span_lctx, system_exact, top.as_deref());
+            if ahead && let Some(first) = ordered.first() {
+                swap_texts.insert(first.text.clone());
+                candidates.retain(|text| *text != first.text);
+                candidates.insert(0, first.text.clone());
+            }
+            ordered
+        } else {
+            system_exact
+        };
         if candidates.is_empty() {
             // No literal fallback in emoji mode: `:smile` must not outrank
             // the 😄 surfaced by the rewriter step below.
@@ -374,17 +882,72 @@ impl InputMethodEngine {
             }
         } else {
             for text in candidates {
-                builder.push(AnnotatedCandidate::new(text, CandidateSource::Model));
+                let source = if swap_texts.contains(&text) {
+                    CandidateSource::Dictionary
+                } else {
+                    CandidateSource::Model
+                };
+                builder.push(AnnotatedCandidate::new(text, source));
             }
         }
 
-        // 4. Exact system dictionary matches
-        for ac in system_exact {
+        // 4. Exact system dictionary matches (ordered above, by the model
+        //    and by how common each word is), then what was learned for a
+        //    longer reading.
+        for ac in system_exact.into_iter().chain(learned_predictive) {
             builder.push(ac);
         }
 
+        // The user's own words judge between the first answers (see
+        // `persona_judge`); what was learned for this very reading or
+        // stands in a user dictionary is not theirs to overrule.
+        if whole
+            && !listed
+            && prefix.is_empty()
+            && let Some(first) = builder.candidates.first()
+            && matches!(
+                first.source,
+                CandidateSource::Model | CandidateSource::Dictionary
+            )
+            && first.text != hiragana
+        {
+            let judged: Vec<String> = builder
+                .candidates
+                .iter()
+                .filter(|c| {
+                    matches!(
+                        c.source,
+                        CandidateSource::Model | CandidateSource::Dictionary
+                    ) && c.text != hiragana
+                })
+                .map(|c| c.text.clone())
+                .collect();
+            let texts: Vec<&str> = judged.iter().map(String::as_str).collect();
+            if let Some(winner) = self.persona_judge(&span, &span_lctx, &texts, ModelRole::Main)
+                && let Some(at) = builder.candidates.iter().position(|c| c.text == winner)
+            {
+                let mut winner = builder.candidates.remove(at);
+                winner.source = CandidateSource::Dictionary;
+                builder.candidates.insert(0, winner);
+            }
+        }
+
+        self.finish_candidates(builder, reading, dictionary.predictive, pictographs, listed)
+    }
+
+    /// The tail every candidate list shares: predictive dictionary
+    /// matches, the kana pair, dates, the rewriter's variants and the
+    /// dictionary's pictographs, then the descriptions.
+    pub(super) fn finish_candidates(
+        &mut self,
+        mut builder: CandidateBuilder,
+        reading: &str,
+        predictive: Vec<AnnotatedCandidate>,
+        pictographs: Vec<AnnotatedCandidate>,
+        listed: bool,
+    ) -> Vec<AnnotatedCandidate> {
         // 5. Predictive matches, user dictionary first
-        for ac in dictionary.predictive {
+        for ac in predictive {
             builder.push(ac);
         }
 
@@ -392,8 +955,14 @@ impl InputMethodEngine {
         // shows rewriter (emoji) candidates only — no kana pair, like an
         // emoji picker; Enter in Composing still commits the literal query.
         if self.mode.current() != InputMode::Emoji {
-            builder.push(AnnotatedCandidate::new(hiragana, CandidateSource::Fallback));
-            builder.push(AnnotatedCandidate::new(katakana, CandidateSource::Fallback));
+            builder.push(AnnotatedCandidate::new(
+                reading.to_string(),
+                CandidateSource::Fallback,
+            ));
+            builder.push(AnnotatedCandidate::new(
+                karukan_engine::hiragana_to_katakana(reading),
+                CandidateSource::Fallback,
+            ));
         }
         // Date/time candidates sit above the width/kana variants; like the
         // rewriters they derive from the typed reading alone.
@@ -405,12 +974,21 @@ impl InputMethodEngine {
         }
         // Rewriters run on the typed reading only; running them on other
         // sources' candidates would emit variants nobody asked for.
-        for (variant, description) in self.rewriter_variants(reading) {
+        // Plain symbols before playing cards and emoji: ♡ ♥ ❤ lead for はーと.
+        let emoji_mode = self.mode.current() == InputMode::Emoji;
+        let (plain, astral): (Vec<_>, Vec<_>) = self
+            .rewriter_variants(reading)
+            .into_iter()
+            .partition(|(variant, _)| emoji_mode || variant.chars().all(|c| (c as u32) < 0x1_0000));
+        for (variant, description) in plain.into_iter().chain(astral) {
             builder.push(
                 AnnotatedCandidate::new(variant, CandidateSource::Rewriter)
                     .with_description(description),
             );
         }
+        for ac in pictographs {
+            builder.push(ac);
+        }
 
         // 8. Back-fill descriptions. Symbol names are Fallback-only —
         //    model/dict/learning candidates must not inherit labels like
@@ -430,7 +1008,11 @@ impl InputMethodEngine {
                 .map(str::to_string);
         }
 
-        builder.into_candidates()
+        let mut list = builder.into_candidates();
+        if self.mode.current() != InputMode::Emoji && !listed {
+            lift_symbols(&mut list);
+        }
+        list
     }
 
     /// Look up learning cache candidates for a reading (exact + prefix match, max 3).
@@ -477,7 +1059,11 @@ impl InputMethodEngine {
         }
 
         // Prefix match (predictive), narrowed to the kana the tail can
-        // still become — mirrors the dictionary's expanded search
+        // still become — mirrors the dictionary's expanded search. Off with
+        // `prediction = false`: あ must not offer a learned あわせて.
+        if !self.config.prediction {
+            return candidates;
+        }
         for (full_reading, surface, _score) in cache.prefix_lookup(reading) {
             if candidates.len() >= max {
                 break;
@@ -590,6 +1176,11 @@ impl InputMethodEngine {
         if key.modifiers.alt_key {
             return EngineResult::not_consumed();
         }
+        // The arrows take the conversion apart into phrases, and while it
+        // is apart most keys act on the focused phrase (see `phrase`).
+        if let Some(result) = self.process_key_phrases(key) {
+            return result;
+        }
         match key.keysym {
             Keysym::RETURN => self.commit_conversion(),
             // Ctrl+M commits like Enter, matching mozc's MS-IME keymap.
@@ -689,10 +1280,14 @@ impl InputMethodEngine {
                     }
                 }
 
-                // A printable character refines instead of committing:
-                // the reading grows and the suggestion rewrites in place,
-                // keeping any active source filter.
+                // A printable character either commits the selection and
+                // starts the next composition (`commit_on_input`), or
+                // refines: the reading grows and the suggestion rewrites in
+                // place, keeping any active source filter.
                 if key.to_char().is_some() && !key.modifiers.control_key {
+                    if self.commits_on_input() {
+                        return self.commit_and_continue(key);
+                    }
                     return self.refine_through_composing(key);
                 }
 
@@ -704,6 +1299,57 @@ impl InputMethodEngine {
         }
     }
 
+    /// Whether a printable keystroke commits instead of refining: only with
+    /// `commit_on_input` on, and never inside a narrowed source view or the
+    /// emoji picker — those are searches, where typing narrows the query.
+    fn commits_on_input(&self) -> bool {
+        self.config.commit_on_input
+            && self.state.filter().is_none()
+            && self.mode.current() != InputMode::Emoji
+    }
+
+    /// Commit the selected candidate exactly as Enter does (learning record
+    /// included), then feed `key` to the Empty state as the first keystroke
+    /// of the next composition — the MS-IME / mozc flow. The committed text
+    /// is appended to the left context: the frontend captures the editor's
+    /// surrounding text only when a key arrives in the Empty state, which
+    /// this keystroke never does, so without it the next composition would
+    /// be converted against the stale pre-commit context.
+    fn commit_and_continue(&mut self, key: &KeyEvent) -> EngineResult {
+        let committed = self.commit_conversion();
+        let Some(text) = committed.actions.iter().find_map(|action| match action {
+            EngineAction::Commit(text) => Some(text.clone()),
+            _ => None,
+        }) else {
+            // Nothing to commit (an empty selection): keep the old behaviour.
+            return self.refine_through_composing(key);
+        };
+        self.extend_left_context(&text);
+        // A new word starts here, like the first key in the Empty state.
+        self.metrics.adaptive_use_light_model = false;
+        let next = self.process_key_empty(key);
+        // The commit has been made either way; if the Empty state declines
+        // the key, it reaches the application after the committed text.
+        EngineResult {
+            consumed: next.consumed,
+            actions: committed.actions.into_iter().chain(next.actions).collect(),
+        }
+    }
+
+    /// Append just-committed text to the left surrounding context, keeping
+    /// the right side. Goes through `set_surrounding_context`, so the
+    /// current-line cut, the whitespace rule and the length cap all apply.
+    fn extend_left_context(&mut self, committed: &str) {
+        let (left, right) = match &self.surrounding_context {
+            Some(context) => (
+                context.left.clone().unwrap_or_default(),
+                context.right.clone().unwrap_or_default(),
+            ),
+            None => (String::new(), String::new()),
+        };
+        self.set_surrounding_context(&format!("{left}{committed}"), &right);
+    }
+
     /// Feed a refining keystroke (printable char, Backspace) through the
     /// composing path, then re-enter the conversion with the previous
     /// source filter if one was active. With a filter the composing render
@@ -749,6 +1395,11 @@ impl InputMethodEngine {
 
     /// Get selected text and reading from conversion state, or None if not in conversion
     pub(super) fn selected_conversion_info(&self) -> Option<(String, Option<String>)> {
+        // Taken apart into phrases: the phrases as they stand. What that
+        // teaches is each phrase's own business (`learn_phrases`).
+        if let (Some(edit), InputState::Conversion { .. }) = (&self.phrase_edit, &self.state) {
+            return Some((edit.text(), None));
+        }
         match &self.state {
             InputState::Conversion {
                 candidates,
@@ -779,16 +1430,29 @@ impl InputMethodEngine {
         if self.mode.current() == InputMode::Emoji {
             return;
         }
+        let lctx = self.truncate_context_for_api();
+        let (key, surface) = prefer::learning_key(reading, surface, &lctx);
         if let Some(cache) = &mut self.learning {
-            cache.record(reading, surface);
+            cache.record_chosen(&key, &surface);
         }
     }
 
     /// Record the committed conversion in the learning cache and end the
     /// composition.
     pub(super) fn finish_conversion(&mut self, text: &str, reading: &Option<String>) {
+        if let Some(edit) = self.phrase_edit.take() {
+            self.learn_phrases(&edit);
+        }
         if let Some(reading) = reading {
-            self.record_learning(reading, text);
+            match self.learn_ranked_choice(reading, text) {
+                ranked::Taught::Words => {}
+                ranked::Taught::Whole => self.record_learning(reading, text),
+                ranked::Taught::NotRanked => {
+                    self.learn_word_choice(reading, text);
+                    self.record_learning(reading, text);
+                }
+            }
+            self.remember_recent(reading, text);
         }
         self.end_composition();
     }
@@ -839,10 +1503,20 @@ impl InputMethodEngine {
         let Some(reading) = self.state.reading().map(str::to_string) else {
             return EngineResult::consumed();
         };
-        let removed = self
-            .learning
-            .as_mut()
-            .is_some_and(|cache| cache.remove_suggestion(&reading, &surface));
+        // The entry may be a counter learned after a number (see
+        // `prefer::learning_key`): the same row, under its own key.
+        let lctx = self.truncate_context_for_api();
+        let (number_key, number_surface) = prefer::learning_key(&reading, &surface, &lctx);
+        let marked = format!("{}{reading}", prefer::NUMBER_MARK);
+        let removed = self.learning.as_mut().is_some_and(|cache| {
+            let plain = cache.remove_suggestion(&reading, &surface);
+            let keyed = cache.remove_suggestion(&number_key, &number_surface);
+            let after_number = cache.remove_suggestion(&marked, &surface);
+            plain || keyed || after_number
+        });
+        // With the lattice a sentence leads because of the words in it
+        // that were picked before: those are what is forgotten.
+        let removed = self.forget_ranked_choice(&reading, &surface) || removed;
         if !removed {
             return EngineResult::consumed();
         }
diff --git a/karukan-im/core/src/core/engine/display.rs b/karukan-im/core/src/core/engine/display.rs
index 1046f26..1adf017 100644
--- a/karukan-im/core/src/core/engine/display.rs
+++ b/karukan-im/core/src/core/engine/display.rs
@@ -384,13 +384,24 @@ impl InputMethodEngine {
 
     /// Truncate context to safe size for API calls
     pub(super) fn truncate_context_for_api(&self) -> String {
-        match self
-            .surrounding_context
-            .as_ref()
-            .and_then(|ctx| ctx.left.as_deref())
-        {
-            Some(left) => self.truncate_context(left),
-            None => String::new(),
+        match &self.surrounding_context {
+            Some(ctx) => ctx
+                .left
+                .as_deref()
+                .map(|left| self.truncate_context(left))
+                .unwrap_or_default(),
+            // The editor reported nothing on either side: it cannot, or
+            // the line is empty. What the engine itself just committed
+            // there is the context (empty again after Enter or a caret
+            // move, see `OwnContext::follow`).
+            None => {
+                let own = self.own_context.text();
+                if own.trim().is_empty() {
+                    String::new()
+                } else {
+                    self.truncate_context(own)
+                }
+            }
         }
     }
 
diff --git a/karukan-im/core/src/core/engine/init.rs b/karukan-im/core/src/core/engine/init.rs
index aa0ca67..441eb03 100644
--- a/karukan-im/core/src/core/engine/init.rs
+++ b/karukan-im/core/src/core/engine/init.rs
@@ -1,6 +1,8 @@
 //! Engine initialization (model loading, dictionary setup)
 
-use std::sync::mpsc;
+use std::path::{Path, PathBuf};
+use std::sync::{Arc, Mutex, Weak, mpsc};
+use std::time::SystemTime;
 
 use anyhow::{Context, Result};
 use karukan_engine::ModelSource;
@@ -10,15 +12,6 @@ use crate::config::settings::StrategyMode;
 
 use super::*;
 
-/// Process-global cache of the merged user dictionary.
-///
-/// The merged dictionary (potentially several large TSVs) takes seconds to
-/// load and merge. Karukan creates one engine per input context; without
-/// this cache, every new context (window/field switch) re-read and
-/// re-merged all dictionaries.
-static USER_DICT_CACHE: std::sync::OnceLock<Option<std::sync::Arc<Dictionary>>> =
-    std::sync::OnceLock::new();
-
 /// Converters produced by the background model-loading thread, handed to the
 /// engine through the `model_loading` channel.
 pub(super) struct LoadedConverters {
@@ -85,7 +78,13 @@ impl InputMethodEngine {
         );
 
         self.init_system_dictionary(settings.conversion.dict_path.as_deref());
-        self.init_user_dictionaries();
+        self.init_user_dictionaries(
+            &settings.conversion.own_dictionary,
+            &settings.conversion.topic_dictionary,
+        );
+        if settings.conversion.lattice {
+            self.init_lattice();
+        }
         self.init_learning_cache(
             settings.learning.enabled,
             LearningConfig {
@@ -198,13 +197,99 @@ impl InputMethodEngine {
             return;
         }
 
-        match Dictionary::load(&path) {
-            Ok(dict) => {
-                debug!("System dictionary loaded from {:?}", path);
-                self.dicts.system = Some(std::sync::Arc::new(dict));
+        let key = vec![file_stamp(&path)];
+        self.dicts.system =
+            shared_dictionary(&SYSTEM_DICT, key, || match Dictionary::load(&path) {
+                Ok(dict) => {
+                    debug!("System dictionary loaded from {:?}", path);
+                    Some(dict)
+                }
+                Err(e) => {
+                    debug!("Failed to load system dictionary from {:?}: {}", path, e);
+                    None
+                }
+            });
+    }
+
+    /// Load the word lattice data, `data_dir/lattice.bin` (built by the
+    /// dictionary set's setup). Without the file the engine runs without
+    /// a lattice.
+    pub fn init_lattice(&mut self) {
+        if self.dicts.lattice.is_some() {
+            return;
+        }
+        let Some(path) = Settings::data_dir().map(|dir| dir.join("lattice.bin")) else {
+            return;
+        };
+        self.init_lattice_from(&path);
+        if self.dicts.lattice.is_some() {
+            self.init_colloc_from(&path.with_file_name("colloc.bin"));
+        }
+    }
+
+    /// Load the word lattice data from `path`; every engine of the
+    /// process shares one copy.
+    pub fn init_lattice_from(&mut self, path: &Path) {
+        if !path.exists() {
+            debug!("Lattice data not found at {:?}, skipping", path);
+            return;
+        }
+        let key = file_stamp(path);
+        let mut slot = LATTICE
+            .lock()
+            .unwrap_or_else(|poisoned| poisoned.into_inner());
+        if let Some((cached_key, cached)) = slot.as_ref()
+            && *cached_key == key
+            && let Some(data) = cached.upgrade()
+        {
+            self.dicts.lattice = Some(data);
+            return;
+        }
+        match karukan_engine::LatticeData::load(path) {
+            Ok(data) => {
+                debug!("Lattice data loaded from {:?}: {:?}", path, data);
+                let data = Arc::new(data);
+                *slot = Some((key, Arc::downgrade(&data)));
+                self.dicts.lattice = Some(data);
+            }
+            Err(e) => {
+                tracing::warn!("Failed to load lattice data from {:?}: {:#}", path, e);
+            }
+        }
+    }
+
+    /// Load the collocation data from `path` (`colloc.bin` beside the
+    /// lattice data, built by the same setup); every engine of the
+    /// process shares one copy. Without the file the ranking does without
+    /// it.
+    pub fn init_colloc_from(&mut self, path: &Path) {
+        if self.dicts.colloc.is_some() || !path.exists() {
+            return;
+        }
+        let key = file_stamp(path);
+        let mut slot = COLLOC
+            .lock()
+            .unwrap_or_else(|poisoned| poisoned.into_inner());
+        if let Some((cached_key, cached)) = slot.as_ref()
+            && *cached_key == key
+            && let Some(data) = cached.upgrade()
+        {
+            self.dicts.colloc = Some(data);
+            return;
+        }
+        match karukan_engine::CollocData::load(path) {
+            Ok(data) => {
+                debug!(
+                    "Collocation data loaded from {:?}: {} words",
+                    path,
+                    data.len()
+                );
+                let data = Arc::new(data);
+                *slot = Some((key, Arc::downgrade(&data)));
+                self.dicts.colloc = Some(data);
             }
             Err(e) => {
-                debug!("Failed to load system dictionary from {:?}: {}", path, e);
+                tracing::warn!("Failed to load collocation data from {:?}: {:#}", path, e);
             }
         }
     }
@@ -221,11 +306,13 @@ impl InputMethodEngine {
             return;
         }
 
+        // One cache per file for every engine of the process: fcitx5 has
+        // an engine per input field, and each used to read its own copy.
         let cache = match Settings::learning_file() {
-            Some(path) if path.exists() => match LearningCache::load(&path, config) {
+            Some(path) => match LearningCache::open(&path, config) {
                 Ok(cache) => {
                     debug!(
-                        "Learning cache loaded from {:?} ({} entries)",
+                        "Learning cache opened from {:?} ({} entries)",
                         path,
                         cache.entry_count()
                     );
@@ -236,10 +323,6 @@ impl InputMethodEngine {
                     LearningCache::new(config)
                 }
             },
-            Some(path) => {
-                debug!("Learning cache not found at {:?}, starting empty", path);
-                LearningCache::new(config)
-            }
             None => {
                 debug!("Could not determine learning cache path");
                 LearningCache::new(config)
@@ -255,17 +338,17 @@ impl InputMethodEngine {
     /// order; earlier files have higher priority after merging.
     ///
     /// Default directory: `~/.local/share/karukan-im/user_dicts/`
-    pub fn init_user_dictionaries(&mut self) {
+    ///
+    /// The files whose name starts with `own` (not empty) are loaded a
+    /// second time on their own: the user's own dictionary (see
+    /// `Dictionaries::own`). Those whose name starts with `topic`
+    /// likewise: the words of what the user writes about
+    /// (`Dictionaries::topic`).
+    pub fn init_user_dictionaries(&mut self, own: &str, topic: &str) {
         if self.dicts.user.is_some() {
             return;
         }
 
-        if let Some(cached) = USER_DICT_CACHE.get() {
-            debug!("User dictionaries resolved from process-level cache (no reload)");
-            self.dicts.user = cached.clone();
-            return;
-        }
-
         let Some(dir) = Settings::user_dict_dir() else {
             debug!("Could not determine user dictionary directory");
             return;
@@ -297,40 +380,114 @@ impl InputMethodEngine {
         // Sort for deterministic load order (alphabetical)
         paths.sort();
 
-        let mut dicts = Vec::new();
-        for path in &paths {
-            match Dictionary::load_auto(path) {
-                Ok(dict) => {
-                    debug!("User dictionary loaded from {:?}", path);
-                    dicts.push(dict);
+        let starting_with = |prefix: &str| -> Vec<&std::path::PathBuf> {
+            paths
+                .iter()
+                .filter(|path| {
+                    !prefix.is_empty()
+                        && path
+                            .file_name()
+                            .is_some_and(|name| name.to_string_lossy().starts_with(prefix))
+                })
+                .collect()
+        };
+        let load = |slot: &'static DictSlot, some: Vec<&std::path::PathBuf>| {
+            let key = some.iter().map(|path| file_stamp(path)).collect();
+            shared_dictionary(slot, key, || {
+                let dicts: Vec<Dictionary> = some
+                    .iter()
+                    .filter_map(|path| Dictionary::load_auto(path).ok())
+                    .collect();
+                Dictionary::merge(dicts).ok().flatten()
+            })
+        };
+        self.dicts.own = load(&OWN_DICTS, starting_with(own));
+        self.dicts.topic = load(&TOPIC_DICTS, starting_with(topic));
+
+        let key = paths.iter().map(|path| file_stamp(path)).collect();
+        self.dicts.user = shared_dictionary(&USER_DICTS, key, || {
+            let mut dicts = Vec::new();
+            for path in &paths {
+                match Dictionary::load_auto(path) {
+                    Ok(dict) => {
+                        debug!("User dictionary loaded from {:?}", path);
+                        dicts.push(dict);
+                    }
+                    Err(e) => {
+                        debug!("Failed to load user dictionary from {:?}: {}", path, e);
+                    }
+                }
+            }
+
+            if dicts.is_empty() {
+                return None;
+            }
+
+            match Dictionary::merge(dicts) {
+                Ok(Some(merged)) => {
+                    debug!(
+                        "User dictionaries merged successfully ({} files from {:?})",
+                        paths.len(),
+                        dir
+                    );
+                    Some(merged)
                 }
+                Ok(None) => None,
                 Err(e) => {
-                    debug!("Failed to load user dictionary from {:?}: {}", path, e);
+                    debug!("Failed to merge user dictionaries: {}", e);
+                    None
                 }
             }
-        }
+        });
+    }
+}
 
-        if dicts.is_empty() {
-            return;
-        }
+/// Identity of a dictionary file as loaded: path, mtime and size. A rebuilt
+/// file gets a new stamp, so engines created afterwards load the new copy.
+type FileStamp = (PathBuf, Option<SystemTime>, u64);
+
+fn file_stamp(path: &Path) -> FileStamp {
+    let meta = std::fs::metadata(path).ok();
+    (
+        path.to_path_buf(),
+        meta.as_ref().and_then(|m| m.modified().ok()),
+        meta.map_or(0, |m| m.len()),
+    )
+}
 
-        match Dictionary::merge(dicts) {
-            Ok(Some(merged)) => {
-                debug!(
-                    "User dictionaries merged successfully ({} files from {:?})",
-                    paths.len(),
-                    dir
-                );
-                let merged = std::sync::Arc::new(merged);
-                self.dicts.user = Some(merged.clone());
-                let _ = USER_DICT_CACHE.set(Some(merged));
-            }
-            Ok(None) => {
-                let _ = USER_DICT_CACHE.set(None);
-            }
-            Err(e) => {
-                debug!("Failed to merge user dictionaries: {}", e);
-            }
-        }
+/// The last dictionary loaded under a key, held weakly: it stays shared
+/// while any engine uses it and is freed with the last one.
+type DictSlot = Mutex<Option<(Vec<FileStamp>, Weak<Dictionary>)>>;
+
+/// fcitx5 creates one engine per input context, and every engine used to
+/// load its own copy of the dictionaries on its first key — hundreds of MB
+/// per window for a large system dictionary, and a stall on the first key
+/// of every new window. Engines in one process now share a single copy.
+static SYSTEM_DICT: DictSlot = Mutex::new(None);
+/// The lattice data, shared the same way.
+static LATTICE: Mutex<Option<(FileStamp, Weak<karukan_engine::LatticeData>)>> = Mutex::new(None);
+/// The collocation data, shared the same way.
+static COLLOC: Mutex<Option<(FileStamp, Weak<karukan_engine::CollocData>)>> = Mutex::new(None);
+static USER_DICTS: DictSlot = Mutex::new(None);
+static OWN_DICTS: DictSlot = Mutex::new(None);
+static TOPIC_DICTS: DictSlot = Mutex::new(None);
+
+/// Return the dictionary cached under `key`, or run `load` and cache it.
+/// The slot stays locked while loading, so engines initialising at the
+/// same time wait for one load instead of each doing their own.
+fn shared_dictionary(
+    slot: &DictSlot,
+    key: Vec<FileStamp>,
+    load: impl FnOnce() -> Option<Dictionary>,
+) -> Option<Arc<Dictionary>> {
+    let mut slot = slot.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
+    if let Some((cached_key, cached)) = slot.as_ref()
+        && *cached_key == key
+        && let Some(dict) = cached.upgrade()
+    {
+        return Some(dict);
     }
+    let dict = Arc::new(load()?);
+    *slot = Some((key, Arc::downgrade(&dict)));
+    Some(dict)
 }
diff --git a/karukan-im/core/src/core/engine/input.rs b/karukan-im/core/src/core/engine/input.rs
index 90f4a02..2455f3d 100644
--- a/karukan-im/core/src/core/engine/input.rs
+++ b/karukan-im/core/src/core/engine/input.rs
@@ -32,8 +32,11 @@ impl InputMethodEngine {
         // Auto-suggest via chunked conversion. Skipped in alphabet mode
         // unless the buffer still contains kana (mode switched mid-word),
         // so live conversion stays alive on a mixed reading.
+        // ＠こいし is a lookup, not text: no live conversion (＠恋し), so the
+        // preedit keeps the kana and the dictionary's list is shown.
         let convert = !self.suppress_suggest
             && !full_reading.is_empty()
+            && !super::conversion::is_character_query(&full_reading)
             && (self.mode.current() != InputMode::Alphabet
                 || karukan_engine::contains_kana(&full_reading));
         let candidates = if convert {
@@ -402,7 +405,12 @@ impl InputMethodEngine {
                 .with_action(EngineAction::HideAuxText);
         }
 
-        self.record_learning(&reading, &text);
+        // Nothing is learned here: Enter on the live conversion is the
+        // engine's own answer coming back, not a choice. Learning it filled
+        // the history with sentences and bare kana (わたし → わたし) that
+        // then outranked what the user really picked. (Its words are kept
+        // for a while as what the text is about: see `recent`.)
+        self.remember_recent(&reading, &text);
         self.end_composition();
 
         // HideCandidates is required here: the auto-suggest/live-conversion
diff --git a/karukan-im/core/src/core/engine/inspect.rs b/karukan-im/core/src/core/engine/inspect.rs
new file mode 100644
index 0000000..bb29094
--- /dev/null
+++ b/karukan-im/core/src/core/engine/inspect.rs
@@ -0,0 +1,103 @@
+//! A look inside, for the test tools: what the lattice makes of a reading.
+//! Reached through the `inspect` request of `karukan-imserver`; nothing
+//! here changes the engine's state.
+
+use serde_json::{Value, json};
+
+use super::lattice::{Edge, Path};
+use super::*;
+
+impl InputMethodEngine {
+    /// `what` is `nbest` (the `count` cheapest sentences for `reading`),
+    /// `price` (the cheapest words that spell `text`) or `rank` (what
+    /// Space would list for `reading` after `text`, with every part of
+    /// each score).
+    pub fn inspect(&mut self, what: &str, reading: &str, text: &str, count: usize) -> Value {
+        let Some(lattice) = self.lattice(reading) else {
+            return json!({ "error": "no lattice data" });
+        };
+        let show = |path: &Path| -> Value {
+            let phrases: Vec<String> = lattice
+                .phrases(&lattice.apart(path))
+                .into_iter()
+                .map(|phrase| phrase.text)
+                .collect();
+            json!({
+                "cost": path.cost,
+                "text": path.text(),
+                "phrases": phrases,
+                "words": path.nodes.iter().map(|n| json!({
+                    "surface": n.surface,
+                    "reading": lattice.r[n.start..n.end].iter().collect::<String>(),
+                    "cost": n.cost,
+                    "pos": lattice.data.feature(n.lid),
+                    "origin": format!("{:?}", n.origin),
+                    "learned": n.learned,
+                })).collect::<Vec<_>>(),
+            })
+        };
+        match what {
+            "nbest" => json!(
+                lattice
+                    .nbest(Edge::Closed, Edge::Closed, count.max(1))
+                    .iter()
+                    .map(show)
+                    .collect::<Vec<_>>()
+            ),
+            "price" => match lattice.price(text, Edge::Closed, Edge::Closed) {
+                Some(path) => show(&path),
+                None => json!({ "error": "the text does not line up with the reading" }),
+            },
+            "rank" | "live" => {
+                let purpose = if what == "rank" {
+                    rank::Purpose::Space
+                } else {
+                    rank::Purpose::Live
+                };
+                let width = if what == "rank" { count.max(1) } else { 1 };
+                let beams = self.run_kana_kanji_conversion(reading, text, width, Budget::Space);
+                match self.rank(reading, text, &beams, purpose, ModelRole::Main, true) {
+                    Some(ranking) => json!({
+                        "beams": beams,
+                        "list": ranking.list.iter().map(|ranked| json!({
+                            "text": ranked.text,
+                            "score": ranked.score,
+                            "model": ranked.model,
+                            "prior": ranked.prior,
+                            "user": ranked.user,
+                            "colloc": ranked.colloc,
+                            "cost": ranked.path.as_ref().map(|path| path.cost),
+                            "words": ranked.path.as_ref().map(|path| {
+                                path.nodes.iter().map(|n| n.cost).collect::<Vec<_>>()
+                            }),
+                        })).collect::<Vec<_>>(),
+                    }),
+                    None => json!({ "error": "nothing to rank" }),
+                }
+            }
+            // `text` is the context and the sentences, tab-separated.
+            "score" => {
+                let mut parts = text.split('\t');
+                let ctx = parts.next().unwrap_or("");
+                let asked: Vec<&str> = parts.collect();
+                match self.model_scores_from(ModelRole::Main, reading, ctx, &asked) {
+                    Some(scores) => json!(
+                        asked
+                            .iter()
+                            .zip(scores)
+                            .map(|(text, score)| json!({
+                                "text": text,
+                                "model": score,
+                                "cost": lattice
+                                    .price(text, Edge::Closed, Edge::Closed)
+                                    .map(|path| path.cost),
+                            }))
+                            .collect::<Vec<_>>()
+                    ),
+                    None => json!({ "error": "no model" }),
+                }
+            }
+            _ => json!({ "error": "unknown request" }),
+        }
+    }
+}
diff --git a/karukan-im/core/src/core/engine/lattice.rs b/karukan-im/core/src/core/engine/lattice.rs
new file mode 100644
index 0000000..c1cfb0e
--- /dev/null
+++ b/karukan-im/core/src/core/engine/lattice.rs
@@ -0,0 +1,1449 @@
+//! The word lattice: a reading laid out as every dictionary word that can
+//! stand at every position, with what each word costs and what it costs to
+//! put one kind of word after another (`karukan_engine::LatticeData`).
+//!
+//! The neural model reads a whole sentence and usually knows best which of
+//! two homophones is meant, but it does not know what a word is: its
+//! likeliest answer for かんじとうちたいのに can be 漢字倒置帯の2. The
+//! lattice is the opposite — words and grammar, no meaning — and here it
+//! does four things the model cannot:
+//!
+//! * the cheapest paths through it are candidates of their own
+//!   (`nbest`): other ways to cut the reading into words, each of them
+//!   made of real words in a grammatical order;
+//! * any sentence, the model's included, can be priced on it (`price`):
+//!   the cheapest path that spells exactly that sentence, or a heavy
+//!   price where no words do. The ranking (`rank`) holds that price
+//!   against the model's score;
+//! * a priced sentence is cut into words with their readings, so what the
+//!   user picks is learned word by word, and into phrases (文節,
+//!   `phrases`), which is what the phrase-by-phrase conversion edits;
+//! * the words know their part of speech: a particle is never offered in
+//!   kanji, a learned verb is recognised in all its forms.
+
+use std::cmp::Reverse;
+use std::collections::{BinaryHeap, HashMap};
+use std::ops::Range;
+use std::sync::Arc;
+
+use karukan_engine::LatticeData;
+use karukan_engine::lattice::pos;
+
+use super::prefer::{self, Script, script};
+use super::*;
+
+/// The longest reading looked up as one word.
+pub(super) const MAX_WORD_CHARS: usize = 16;
+/// A kana the dictionaries have no word for, as a word of its own.
+const UNKNOWN_KANA_COST: i32 = 12000;
+/// A system-dictionary word the lattice data does not have and the
+/// frequency data has no cost for (names, titles, new words): rarer than
+/// nearly every word the lattice data does have.
+const SYSTEM_WORD_COST: i32 = 8500;
+/// A word of the user's dictionaries, and one only the learning record
+/// has.
+const USER_WORD_COST: i32 = 4500;
+const LEARNED_WORD_COST: i32 = 4000;
+/// A word of what the user writes about (see `mark_topic`).
+const TOPIC_WORD_COST: i32 = 5000;
+/// A counter the user dictionaries or the learning record hold for a
+/// reading right after a number.
+const COUNTER_COST: i32 = 1500;
+/// Spellings taken per reading from the system and the user dictionaries
+/// (the lattice data's own are all taken).
+const SYSTEM_SPELLINGS: usize = 6;
+const USER_SPELLINGS: usize = 8;
+/// What a word the user chose before is cheaper by while the lattice is
+/// searched, so that it is among the first paths; the ranking does the
+/// real weighing (see `rank`).
+const LEARNED_DISCOUNT: i32 = 5000;
+/// What a word picked before against another cut of the kana is cheaper
+/// by while the lattice is searched (see `level_learned`).
+const RECUT_DISCOUNT: i32 = 3000;
+/// What a word written a moment ago counts beside a picked one (1) where
+/// the two are compared (see `recent`).
+pub(super) const RECENT_WEIGHT: f32 = 0.3;
+/// Pricing a sentence: a katakana word no dictionary has, and a run of
+/// kanji (or anything else) no dictionary has for the kana it must stand
+/// for — per run and per kana.
+const GUESSED_KATAKANA_COST: i32 = 6500;
+/// Added to a digit standing for up to `DIGIT_KANA` kana.
+const DIGIT_FOR_KANA_COST: i32 = 3000;
+const DIGIT_KANA: usize = 2;
+/// Taken off a user-dictionary word of `USER_WORD_CHARS` kana or more
+/// while searching (not from the price of a sentence).
+const USER_WORD_DISCOUNT: i32 = 2000;
+const USER_WORD_CHARS: usize = 3;
+const GUESSED_RUN_COST: i32 = 14000;
+const GUESSED_KANA_COST: i32 = 1000;
+/// Kana one guessed character may stand for.
+const MAX_GUESSED_KANA_PER_CHAR: usize = 5;
+/// Paths the N-best search pops before it gives up.
+const MAX_POPS: usize = 60_000;
+
+/// Where a word comes from.
+#[derive(Clone, Copy, PartialEq, Eq, Debug)]
+pub(super) enum Origin {
+    /// The lattice data (with a real part of speech).
+    Data,
+    /// The system dictionary only.
+    System,
+    /// A user dictionary.
+    User,
+    /// Only the learning record.
+    Learned,
+    /// A kana no dictionary has a word for.
+    Kana,
+    /// Not kana: digits, letters, symbols, passed through as typed.
+    Through,
+    /// Made up while pricing a sentence, to match what no word spells.
+    Guess,
+}
+
+/// A word of the lattice.
+#[derive(Clone, Debug)]
+pub(super) struct Node {
+    /// Where its reading starts and ends, in characters of the reading.
+    pub start: usize,
+    pub end: usize,
+    pub lid: u16,
+    pub rid: u16,
+    /// How rare the word is in this spelling (−500·ln p).
+    pub cost: i32,
+    /// What the word counts for in a path: its cost, less what the kana
+    /// spelling of the same word is cheaper by (see
+    /// `InputMethodEngine::level_kana`).
+    pub price: i32,
+    pub surface: String,
+    pub origin: Origin,
+    /// How much the user wants this spelling for this reading: 1 for the
+    /// latest pick, less for older ones, negative for a spelling they
+    /// turned down (see `InputMethodEngine::learned_weight`).
+    pub learned: f32,
+    /// Whether the user's own dictionary has this spelling for this
+    /// reading (see `InputMethodEngine::mark_own`).
+    pub own: bool,
+    /// Whether the user picked this spelling for this reading from a
+    /// list (the learning record says so), as opposed to only having it
+    /// in their dictionary.
+    pub picked: bool,
+    /// What the word costs while the lattice is searched (see
+    /// `InputMethodEngine::level_learned`).
+    pub search: i32,
+    /// Whether the user's word is the only word any dictionary has for
+    /// its stretch of the reading: a word they taught the engine (ルル,
+    /// 呪霊), not a spelling they prefer among the ones it knew.
+    pub fresh: bool,
+    /// Whether the word is one of what the user writes about (see
+    /// `InputMethodEngine::mark_topic`).
+    pub topic: bool,
+    /// Whether the user picked the word for its reading before where
+    /// the conversion had cut the kana into other words (see
+    /// `LearningCache::record_recut`).
+    pub recut: bool,
+    /// Whether the word was written for its reading a moment ago (see
+    /// `recent`).
+    pub recent: bool,
+}
+
+impl Node {
+    /// Whether the word is written in kana as typed.
+    pub(super) fn is_kana(&self) -> bool {
+        self.surface.chars().all(|c| script(c) == Script::Hira)
+    }
+}
+
+/// What stands on one side of the reading.
+#[derive(Clone, Copy, PartialEq, Eq, Debug)]
+pub(super) enum Edge {
+    /// The beginning or the end of the input.
+    Closed,
+    /// Unknown text: nothing is charged.
+    Open,
+    /// A word with this id on the side that touches the reading.
+    Id(u16),
+}
+
+/// A path through the lattice: a sentence as words.
+#[derive(Clone, Debug)]
+pub(super) struct Path {
+    pub cost: i32,
+    pub nodes: Vec<Node>,
+}
+
+impl Path {
+    pub(super) fn text(&self) -> String {
+        self.nodes.iter().map(|n| n.surface.as_str()).collect()
+    }
+}
+
+/// A phrase (文節) of a path.
+#[derive(Clone, Debug, PartialEq, Eq)]
+pub(super) struct Phrase {
+    /// Characters of the reading.
+    pub reading: Range<usize>,
+    /// The words of the path it holds.
+    pub nodes: Range<usize>,
+    pub text: String,
+}
+
+/// A reading laid out as words.
+pub(super) struct Lattice {
+    pub data: Arc<LatticeData>,
+    pub r: Vec<char>,
+    /// The words starting at each position.
+    begins: Vec<Vec<Node>>,
+}
+
+/// The kind of a dictionary word by its part of speech (see
+/// `Lattice::kind`): a particle or an auxiliary (1); a word that leans on
+/// the one before it — してる's てる, 食べている's いる, こと, もの (3); a
+/// suffix, a counter or a prefix (4); a verb (5); an adjective (6); a
+/// noun (0); any other word that stands by itself — an adverb, a
+/// conjunction (7). A noun picked for かく (各) is not how the verb かく
+/// is "also written".
+fn kind_of_flags(flags: u16) -> u8 {
+    if flags & pos::FUNCTION != 0 {
+        1
+    } else if flags & pos::BOUND != 0 {
+        3
+    } else if flags & (pos::SUFFIX | pos::PREFIX) != 0 {
+        4
+    } else if flags & pos::VERB != 0 {
+        5
+    } else if flags & pos::ADJECTIVE != 0 {
+        6
+    } else if flags & pos::NOUN != 0 {
+        0
+    } else {
+        7
+    }
+}
+
+fn is_kana_char(c: char) -> bool {
+    script(c) == Script::Hira || c == 'ー'
+}
+
+/// Full-width ASCII as ASCII: the model's text and the typed text may
+/// differ in width only (see `settle_text`).
+fn fold(c: char) -> char {
+    match c {
+        '\u{FF01}'..='\u{FF5E}' => char::from_u32(c as u32 - 0xFEE0).unwrap_or(c),
+        '\u{3000}' => ' ',
+        _ => c,
+    }
+}
+
+fn hiragana(c: char) -> char {
+    match c {
+        '\u{30A1}'..='\u{30F6}' => char::from_u32(c as u32 - 0x60).unwrap_or(c),
+        _ => c,
+    }
+}
+
+impl Lattice {
+    fn edge_in(&self, left: Edge, lid: u16) -> i32 {
+        match left {
+            Edge::Closed => self.data.connection(0, lid) + self.data.prefix_penalty(lid),
+            Edge::Open => 0,
+            Edge::Id(rid) => self.data.connection(rid, lid),
+        }
+    }
+
+    fn edge_out(&self, right: Edge, rid: u16) -> i32 {
+        match right {
+            Edge::Closed => self.data.connection(rid, 0) + self.data.suffix_penalty(rid),
+            Edge::Open => 0,
+            Edge::Id(lid) => self.data.connection(rid, lid),
+        }
+    }
+
+    /// What a word costs while searching: `Node::search` (the price, with
+    /// the user's earlier choices levelled in — see `level_learned`), less
+    /// `USER_WORD_DISCOUNT` for a word of the user's own dictionaries — so
+    /// that a sentence with it is among the few the lattice names while
+    /// typing, for the ranking to weigh.
+    fn search_cost(node: &Node) -> i32 {
+        let user = node.origin == Origin::User
+            && node.end - node.start >= USER_WORD_CHARS
+            && (!node.topic || node.fresh);
+        node.search - if user { USER_WORD_DISCOUNT } else { 0 }
+    }
+
+    /// The kind of word a node is, for telling which words stand for one
+    /// another in a sentence: anything typed through (2), a dictionary
+    /// word by its part of speech (`kind_of_flags`), any other word one
+    /// that stands by itself (0).
+    /// A noun the user picked for て (手) is not what the particle て is
+    /// "also written as".
+    pub(super) fn kind(&self, node: &Node) -> u8 {
+        match node.origin {
+            Origin::Through => 2,
+            Origin::Kana | Origin::Guess => 0,
+            _ => kind_of_flags(self.data.flags(node.lid)),
+        }
+    }
+
+    /// The words starting at `at`.
+    pub(super) fn words_at(&self, at: usize) -> &[Node] {
+        self.begins.get(at).map_or(&[], Vec::as_slice)
+    }
+
+    /// The `k` cheapest different sentences, cheapest first.
+    pub(super) fn nbest(&self, left: Edge, right: Edge, k: usize) -> Vec<Path> {
+        let n = self.r.len();
+        if n == 0 || k == 0 {
+            return Vec::new();
+        }
+        // Forward: the cheapest way to reach the end of each word.
+        // ends[p] lists (node position, node index) of words ending at p.
+        let mut best: Vec<Vec<i32>> = self
+            .begins
+            .iter()
+            .map(|nodes| vec![i32::MAX; nodes.len()])
+            .collect();
+        let mut ends: Vec<Vec<(usize, usize)>> = vec![Vec::new(); n + 1];
+        for start in 0..n {
+            if start > 0 && ends[start].is_empty() {
+                continue;
+            }
+            // The cheapest arrival per left id, once per id.
+            let mut arrive: HashMap<u16, i32> = HashMap::new();
+            for (at, node) in self.begins[start].iter().enumerate() {
+                let into = *arrive.entry(node.lid).or_insert_with(|| {
+                    if start == 0 {
+                        self.edge_in(left, node.lid)
+                    } else {
+                        ends[start]
+                            .iter()
+                            .map(|&(p, i)| {
+                                best[p][i].saturating_add(
+                                    self.data.connection(self.begins[p][i].rid, node.lid),
+                                )
+                            })
+                            .min()
+                            .unwrap_or(i32::MAX)
+                    }
+                });
+                if into == i32::MAX {
+                    continue;
+                }
+                best[start][at] = into.saturating_add(Self::search_cost(node));
+                ends[node.end].push((start, at));
+            }
+        }
+        if ends[n].is_empty() {
+            return Vec::new();
+        }
+        // Backward A*: `done` is the exact cost from a word (excluded) to
+        // the end, `best` the exact cost up to and including it, so the
+        // first complete paths popped are the cheapest ones.
+        struct Step {
+            node: (usize, usize),
+            next: Option<usize>,
+        }
+        let mut arena: Vec<Step> = Vec::new();
+        let mut heap: BinaryHeap<Reverse<(i32, i32, usize)>> = BinaryHeap::new();
+        for &(p, i) in &ends[n] {
+            let done = self.edge_out(right, self.begins[p][i].rid);
+            arena.push(Step {
+                node: (p, i),
+                next: None,
+            });
+            heap.push(Reverse((
+                best[p][i].saturating_add(done),
+                done,
+                arena.len() - 1,
+            )));
+        }
+        let mut out: Vec<Path> = Vec::new();
+        let mut seen: Vec<String> = Vec::new();
+        let mut pops = 0;
+        while let Some(Reverse((total, done, at))) = heap.pop() {
+            pops += 1;
+            if pops > MAX_POPS {
+                break;
+            }
+            let (p, i) = arena[at].node;
+            let node = &self.begins[p][i];
+            if node.start == 0 {
+                let mut nodes: Vec<Node> = Vec::new();
+                let mut step = Some(at);
+                while let Some(s) = step {
+                    let (p, i) = arena[s].node;
+                    nodes.push(self.begins[p][i].clone());
+                    step = arena[s].next;
+                }
+                let path = Path { cost: total, nodes };
+                let text = path.text();
+                if !seen.contains(&text) {
+                    seen.push(text);
+                    out.push(path);
+                    if out.len() >= k {
+                        break;
+                    }
+                }
+                continue;
+            }
+            let after = done.saturating_add(Self::search_cost(node));
+            for &(pp, pi) in &ends[node.start] {
+                let prev = &self.begins[pp][pi];
+                let done = after.saturating_add(self.data.connection(prev.rid, node.lid));
+                arena.push(Step {
+                    node: (pp, pi),
+                    next: Some(at),
+                });
+                heap.push(Reverse((
+                    best[pp][pi].saturating_add(done),
+                    done,
+                    arena.len() - 1,
+                )));
+            }
+        }
+        // Search costs include the learned discount; report real costs.
+        for path in &mut out {
+            path.cost = self.path_cost(&path.nodes, left, right);
+        }
+        out
+    }
+
+    /// What a sequence of words costs between two edges.
+    pub(super) fn path_cost(&self, nodes: &[Node], left: Edge, right: Edge) -> i32 {
+        let mut cost = 0i32;
+        for (at, node) in nodes.iter().enumerate() {
+            cost = cost.saturating_add(node.price).saturating_add(if at == 0 {
+                self.edge_in(left, node.lid)
+            } else {
+                self.data.connection(nodes[at - 1].rid, node.lid)
+            });
+        }
+        if let Some(last) = nodes.last() {
+            cost = cost.saturating_add(self.edge_out(right, last.rid));
+        }
+        cost
+    }
+
+    /// The cheapest path that spells exactly `surface`. Where no words do,
+    /// a run of the sentence is taken for the kana it must stand for at a
+    /// heavy price (`Origin::Guess`). `None` when the sentence cannot be
+    /// lined up with the reading at all.
+    pub(super) fn price(&self, surface: &str, left: Edge, right: Edge) -> Option<Path> {
+        let s: Vec<char> = surface.chars().map(fold).collect();
+        let raw: Vec<char> = surface.chars().collect();
+        let (n, m) = (self.r.len(), s.len());
+        if n == 0 || m == 0 {
+            return None;
+        }
+        // One state per (reading position, sentence position, right id of
+        // the last word): its cost and where it came from.
+        #[derive(Clone)]
+        struct State {
+            rid: u16,
+            cost: i32,
+            back: Option<(usize, usize)>, // (cell, index in cell)
+            node: Option<Node>,
+        }
+        let cell = |i: usize, j: usize| i * (m + 1) + j;
+        let mut cells: Vec<Vec<State>> = vec![Vec::new(); (n + 1) * (m + 1)];
+        cells[0].push(State {
+            rid: 0,
+            cost: 0,
+            back: None,
+            node: None,
+        });
+        for i in 0..n {
+            for j in 0..m {
+                if cells[cell(i, j)].is_empty() {
+                    continue;
+                }
+                let mut options: Vec<Node> = Vec::new();
+                for node in &self.begins[i] {
+                    let mut at = j;
+                    let mut matches = true;
+                    for c in node.surface.chars() {
+                        if at >= m || s[at] != fold(c) {
+                            matches = false;
+                            break;
+                        }
+                        at += 1;
+                    }
+                    if matches && at > j {
+                        options.push(node.clone());
+                    }
+                }
+                self.guesses(i, j, &s, &raw, &mut options);
+                for node in options {
+                    let width = node.surface.chars().count();
+                    let target = cell(node.end, j + width);
+                    for from in 0..cells[cell(i, j)].len() {
+                        let state = &cells[cell(i, j)][from];
+                        let into = if i == 0 {
+                            self.edge_in(left, node.lid)
+                        } else {
+                            self.data.connection(state.rid, node.lid)
+                        };
+                        let cost = state.cost.saturating_add(into).saturating_add(node.price);
+                        let next = State {
+                            rid: node.rid,
+                            cost,
+                            back: Some((cell(i, j), from)),
+                            node: Some(node.clone()),
+                        };
+                        match cells[target].iter_mut().find(|known| known.rid == node.rid) {
+                            Some(known) => {
+                                if cost < known.cost {
+                                    *known = next;
+                                }
+                            }
+                            None => cells[target].push(next),
+                        }
+                    }
+                }
+            }
+        }
+        let last = cell(n, m);
+        let (at, cost) = cells[last]
+            .iter()
+            .enumerate()
+            .map(|(at, state)| {
+                (
+                    at,
+                    state.cost.saturating_add(self.edge_out(right, state.rid)),
+                )
+            })
+            .min_by_key(|&(_, cost)| cost)?;
+        let mut nodes: Vec<Node> = Vec::new();
+        let mut step = Some((last, at));
+        while let Some((c, i)) = step {
+            let state = &cells[c][i];
+            if let Some(node) = &state.node {
+                nodes.push(node.clone());
+            }
+            step = state.back;
+        }
+        nodes.reverse();
+        Some(Path { cost, nodes })
+    }
+
+    /// Words made up to match the sentence at `j` where the reading is at
+    /// `i`: a katakana word (the kana in katakana), and a run of anything
+    /// that is not hiragana standing for some of the kana ahead.
+    fn guesses(&self, i: usize, j: usize, s: &[char], raw: &[char], out: &mut Vec<Node>) {
+        let noun = self.data.special().noun;
+        let first = s[j];
+        if script(first) == Script::Hira || !is_kana_char(self.r[i]) {
+            return;
+        }
+        let kanji = script(first) == Script::Kanji;
+        let mut end = j + 1;
+        while end < s.len()
+            && script(s[end]) != Script::Hira
+            && (script(s[end]) == Script::Kanji) == kanji
+        {
+            end += 1;
+        }
+        let run: String = raw[j..end].iter().collect();
+        let guess = |reading_end: usize, cost: i32| Node {
+            start: i,
+            end: reading_end,
+            lid: noun,
+            rid: noun,
+            cost,
+            price: cost,
+            surface: run.clone(),
+            origin: Origin::Guess,
+            learned: 0.0,
+            own: false,
+            picked: false,
+            search: 0,
+            fresh: false,
+            topic: false,
+            recut: false,
+            recent: false,
+        };
+        if s[j..end].iter().all(|c| script(*c) == Script::Kata) {
+            let kana: Vec<char> = s[j..end].iter().map(|c| hiragana(*c)).collect();
+            if self.r[i..].starts_with(&kana) {
+                let reading_end = i + kana.len();
+                if !out
+                    .iter()
+                    .any(|known| known.end == reading_end && known.surface == run)
+                {
+                    out.push(guess(reading_end, GUESSED_KATAKANA_COST));
+                }
+            }
+            return;
+        }
+        let most = (i + (end - j) * MAX_GUESSED_KANA_PER_CHAR).min(self.r.len());
+        for reading_end in i + 1..=most {
+            if !is_kana_char(self.r[reading_end - 1]) {
+                break;
+            }
+            let kana = (reading_end - i) as i32;
+            out.push(guess(
+                reading_end,
+                GUESSED_RUN_COST + GUESSED_KANA_COST * kana,
+            ));
+        }
+    }
+
+    /// `path` with its compounds taken apart. The lattice data has
+    /// entries that are several words written as one — a particle and
+    /// the word after it (はいらん: は + いらん), a noun with what
+    /// describes it (会議の資料, 美しい花, もっと時間): priced as one,
+    /// which is what keeps それはいらん from becoming それ入らん — but the
+    /// words in them cannot be phrases of their own. Where the lattice
+    /// has the words apart as well and a phrase would end between them,
+    /// those stand for the entry. (東京特許許可局 stays: no phrase ends
+    /// inside a string of nouns. So does a word that only looks like it
+    /// begins with a particle: デジモン.)
+    pub(super) fn apart(&self, path: &Path) -> Path {
+        let mut nodes = Vec::with_capacity(path.nodes.len());
+        for whole in &path.nodes {
+            let parts = (whole.origin == Origin::Data && whole.end - whole.start >= 2)
+                .then(|| self.parts_of(whole, whole.start, &whole.surface, 0))
+                .flatten()
+                .filter(|parts| {
+                    parts
+                        .windows(2)
+                        .any(|pair| self.phrase_ends(&pair[0], &pair[1]))
+                });
+            match parts {
+                Some(parts) => nodes.extend(parts),
+                None => nodes.push(whole.clone()),
+            }
+        }
+        Path {
+            nodes,
+            cost: path.cost,
+        }
+    }
+
+    /// The words of the lattice data that spell `rest`, the end of the
+    /// compound `whole`, from `at` on — two or more in all, the first
+    /// beginning as `whole` does and the last ending as it does; the
+    /// fewest that do.
+    fn parts_of(&self, whole: &Node, at: usize, rest: &str, depth: usize) -> Option<Vec<Node>> {
+        const MOST_PARTS: usize = 4;
+        let mut words: Vec<&Node> = self
+            .words_at(at)
+            .iter()
+            .filter(|word| {
+                word.origin == Origin::Data
+                    && word.end <= whole.end
+                    && rest.starts_with(word.surface.as_str())
+                    && (depth > 0 || (word.lid == whole.lid && word.end < whole.end))
+            })
+            .collect();
+        words.sort_by_key(|word| (std::cmp::Reverse(word.end), word.cost));
+        let mut best: Option<Vec<Node>> = None;
+        for word in words {
+            let found = if word.end == whole.end {
+                (word.rid == whole.rid && rest == word.surface).then(|| vec![word.clone()])
+            } else if depth + 2 < MOST_PARTS + 1 {
+                self.parts_of(whole, word.end, &rest[word.surface.len()..], depth + 1)
+                    .map(|mut tail| {
+                        tail.insert(0, word.clone());
+                        tail
+                    })
+            } else {
+                None
+            };
+            if let Some(found) = found
+                && best.as_ref().is_none_or(|best| found.len() < best.len())
+            {
+                best = Some(found);
+            }
+        }
+        best
+    }
+
+    /// Whether a phrase (文節) ends between two words that follow each
+    /// other: where the lattice data says one does, and never before a
+    /// particle or an auxiliary. It ends as well — the lattice data, made
+    /// for a converter that leaves 会議の資料 and もっと時間 in one piece,
+    /// does not say so — after a particle and after an adverb, where a
+    /// word that stands on its own follows: each of those is a word to
+    /// pick a spelling for.
+    fn phrase_ends(&self, a: &Node, b: &Node) -> bool {
+        let through = a.origin == Origin::Through || b.origin == Origin::Through;
+        let (before, after) = (self.data.flags(a.rid), self.data.flags(b.lid));
+        let own_word = a.origin == Origin::Data
+            && b.origin != Origin::Kana
+            && after & pos::CONTENT != 0
+            && ((before & pos::FUNCTION != 0 && before & pos::INFLECTS == 0)
+                || self.data.feature(a.rid).starts_with("副詞"));
+        (through || own_word || self.data.is_boundary(a.rid, b.lid))
+            && (after & pos::FUNCTION == 0 || through)
+    }
+
+    /// `path` as phrases (文節), see `phrase_ends`.
+    pub(super) fn phrases(&self, path: &Path) -> Vec<Phrase> {
+        let mut out: Vec<Phrase> = Vec::new();
+        let mut first = 0;
+        for at in 1..=path.nodes.len() {
+            let ends =
+                at == path.nodes.len() || self.phrase_ends(&path.nodes[at - 1], &path.nodes[at]);
+            if ends {
+                out.push(Phrase {
+                    reading: path.nodes[first].start..path.nodes[at - 1].end,
+                    nodes: first..at,
+                    text: path.nodes[first..at]
+                        .iter()
+                        .map(|n| n.surface.as_str())
+                        .collect(),
+                });
+                first = at;
+            }
+        }
+        out
+    }
+}
+
+impl InputMethodEngine {
+    /// `reading` laid out as words, or `None` without the lattice data.
+    pub(super) fn lattice(&self, reading: &str) -> Option<Lattice> {
+        self.lattice_with(reading, true, false)
+    }
+
+    /// [`Self::lattice`], optionally without the learning record (the
+    /// learning-free conversion), and with the counters the user
+    /// dictionaries and the learning record hold for a reading that
+    /// follows a number (`〈数〉さい` → 歳).
+    pub(super) fn lattice_with(
+        &self,
+        reading: &str,
+        use_learning: bool,
+        after_number: bool,
+    ) -> Option<Lattice> {
+        let data = self.dicts.lattice.clone()?;
+        let r: Vec<char> = reading.chars().collect();
+        let special = data.special();
+        let skip_latin = !self.config.alphabet_candidates;
+        let mut begins: Vec<Vec<Node>> = vec![Vec::new(); r.len()];
+        let mut at = 0;
+        while at < r.len() {
+            if !is_kana_char(r[at]) {
+                // Digits, letters and symbols pass through as typed, a
+                // run of one kind as one word.
+                let kind = |c: char| {
+                    if c.is_ascii_digit() || ('０'..='９').contains(&c) {
+                        special.number
+                    } else if c.is_alphabetic() && script(c) == Script::Other {
+                        special.alphabet
+                    } else if script(c) == Script::Kata || script(c) == Script::Kanji {
+                        special.noun
+                    } else {
+                        special.symbol
+                    }
+                };
+                let id = kind(r[at]);
+                let mut end = at + 1;
+                while end < r.len() && !is_kana_char(r[end]) && kind(r[end]) == id {
+                    end += 1;
+                }
+                begins[at].push(Node {
+                    start: at,
+                    end,
+                    lid: id,
+                    rid: id,
+                    cost: 0,
+                    price: 0,
+                    surface: r[at..end].iter().collect(),
+                    origin: Origin::Through,
+                    learned: 0.0,
+                    own: false,
+                    picked: false,
+                    search: 0,
+                    fresh: false,
+                    topic: false,
+                    recut: false,
+                    recent: false,
+                });
+                at = end;
+                continue;
+            }
+            let stop = (at + MAX_WORD_CHARS).min(r.len());
+            let stop = (at..stop).find(|&p| !is_kana_char(r[p])).unwrap_or(stop);
+            let ahead: String = r[at..stop].iter().collect();
+            let chars_of = |bytes: usize| ahead[..bytes].chars().count();
+            let nodes = &mut begins[at];
+            data.common_prefix(&ahead, |bytes, word| {
+                let end = at + chars_of(bytes);
+                // One or two kana for a digit (に → 2, さん → 3): the data
+                // has them at the cost of the number word, but who wants
+                // a digit types the digit — and a model that loses its
+                // way writes exactly this (のに → の2).
+                let digit = end - at <= DIGIT_KANA
+                    && word
+                        .surface
+                        .chars()
+                        .all(|c| c.is_ascii_digit() || ('０'..='９').contains(&c));
+                let cost = word.cost as i32 + if digit { DIGIT_FOR_KANA_COST } else { 0 };
+                nodes.push(Node {
+                    start: at,
+                    end,
+                    lid: word.lid,
+                    rid: word.rid,
+                    cost,
+                    price: cost,
+                    surface: word.surface.to_string(),
+                    origin: Origin::Data,
+                    learned: 0.0,
+                    own: false,
+                    picked: false,
+                    search: 0,
+                    fresh: false,
+                    topic: false,
+                    recut: false,
+                    recent: false,
+                });
+            });
+            let add = |nodes: &mut Vec<Node>, end: usize, surface: &str, cost, origin, id| {
+                // (A symbol is a word only where the user picked it for
+                // the reading: はーと → ♥.)
+                if surface.is_empty()
+                    || (origin != Origin::Learned && !surface.chars().any(char::is_alphanumeric))
+                    || nodes
+                        .iter()
+                        .any(|known| known.end == end && known.surface == surface)
+                {
+                    return false;
+                }
+                nodes.push(Node {
+                    start: at,
+                    end,
+                    lid: id,
+                    rid: id,
+                    cost,
+                    price: cost,
+                    surface: surface.to_string(),
+                    origin,
+                    learned: 0.0,
+                    own: false,
+                    picked: false,
+                    search: 0,
+                    fresh: false,
+                    topic: false,
+                    recut: false,
+                    recent: false,
+                });
+                true
+            };
+            if let Some(user) = self.dicts.user.as_ref() {
+                for found in user.common_prefix_search(&ahead) {
+                    let end = at + found.reading.chars().count();
+                    let read: String = r[at..end].iter().collect();
+                    let mut taken = 0;
+                    for candidate in found.candidates {
+                        if taken >= USER_SPELLINGS {
+                            break;
+                        }
+                        if skip_latin && conversion::is_unwanted_latin(&read, &candidate.surface) {
+                            continue;
+                        }
+                        // A word the lattice data has too keeps its part
+                        // of speech and gets the user's price if cheaper.
+                        if let Some(known) = nodes
+                            .iter_mut()
+                            .find(|n| n.end == end && n.surface == candidate.surface)
+                        {
+                            known.cost = known.cost.min(USER_WORD_COST);
+                            known.price = known.cost;
+                            taken += 1;
+                            continue;
+                        }
+                        if add(
+                            nodes,
+                            end,
+                            &candidate.surface,
+                            USER_WORD_COST,
+                            Origin::User,
+                            special.proper,
+                        ) {
+                            taken += 1;
+                        }
+                    }
+                }
+            }
+            if let Some(system) = self.dicts.system.as_ref() {
+                for found in system.common_prefix_search(&ahead) {
+                    let end = at + found.reading.chars().count();
+                    let read: String = r[at..end].iter().collect();
+                    let mut taken = 0;
+                    for candidate in found.candidates {
+                        if taken >= SYSTEM_SPELLINGS {
+                            break;
+                        }
+                        // (The kana as typed is no spelling to add: the
+                        // system dictionary lists phrases and names in kana
+                        // — なにしてんの, にし — and as words of their own
+                        // they would only hide the words the kana are made
+                        // of.)
+                        if (skip_latin && conversion::is_unwanted_latin(&read, &candidate.surface))
+                            || conversion::misspells(&read, &candidate.surface)
+                            || candidate.surface == read
+                        {
+                            continue;
+                        }
+                        let cost = if candidate.score < prefer::UNKNOWN_WORD_COST {
+                            (candidate.score as i32).max(0)
+                        } else {
+                            SYSTEM_WORD_COST
+                        };
+                        if add(
+                            nodes,
+                            end,
+                            &candidate.surface,
+                            cost,
+                            Origin::System,
+                            special.noun,
+                        ) {
+                            taken += 1;
+                        }
+                    }
+                }
+            }
+            if let Some(cache) = self.learning.as_ref().filter(|_| use_learning) {
+                for end in at + 1..=stop {
+                    let read: String = r[at..end].iter().collect();
+                    for surface in cache.chosen(&read) {
+                        add(
+                            nodes,
+                            end,
+                            &surface,
+                            LEARNED_WORD_COST,
+                            Origin::Learned,
+                            special.noun,
+                        );
+                    }
+                }
+            }
+            if at == 0 && after_number {
+                for end in 1..=stop {
+                    let key: String = prefer::NUMBER_MARK
+                        .chars()
+                        .chain(r[..end].iter().copied())
+                        .collect();
+                    if let Some(found) = self
+                        .dicts
+                        .user
+                        .as_ref()
+                        .and_then(|user| user.exact_match_search(&key))
+                    {
+                        for candidate in found.candidates.iter().take(USER_SPELLINGS) {
+                            match nodes
+                                .iter_mut()
+                                .find(|n| n.end == end && n.surface == candidate.surface)
+                            {
+                                // The lattice data knows it as a counter
+                                // already: only cheaper.
+                                Some(known) => {
+                                    known.cost = known.cost.min(COUNTER_COST);
+                                    known.price = known.cost;
+                                }
+                                None => {
+                                    add(
+                                        nodes,
+                                        end,
+                                        &candidate.surface,
+                                        COUNTER_COST,
+                                        Origin::User,
+                                        special.counter,
+                                    );
+                                }
+                            }
+                        }
+                    }
+                    if let Some(cache) = self.learning.as_ref().filter(|_| use_learning) {
+                        for surface in cache.chosen(&key) {
+                            add(
+                                nodes,
+                                end,
+                                &surface,
+                                COUNTER_COST,
+                                Origin::Learned,
+                                special.counter,
+                            );
+                        }
+                    }
+                }
+            }
+            add(
+                nodes,
+                at + 1,
+                &r[at].to_string(),
+                UNKNOWN_KANA_COST,
+                Origin::Kana,
+                special.noun,
+            );
+            Self::level_kana(&data, nodes);
+            at += 1;
+        }
+        let mut lattice = Lattice { data, r, begins };
+        if use_learning {
+            self.mark_learned(&mut lattice, after_number);
+            Self::mark_recent(&mut lattice);
+        }
+        self.mark_own(&mut lattice);
+        self.mark_topic(&mut lattice);
+        Self::level_learned(&mut lattice);
+        Some(lattice)
+    }
+
+    /// Mark the words of the user's own dictionary — what they registered
+    /// by hand for a reading (`Node::own`) — and weigh them as words they
+    /// picked for it: registering 甚爾 for とうじ says as much as picking
+    /// it from a list, and it was said before the first conversion. Where
+    /// another spelling was picked since, that one is the latest word and
+    /// the registered one counts `OWN_BESIDE_PICK`: both are wanted, and
+    /// the one picked last is shown first. A spelling turned down keeps
+    /// its negative weight.
+    fn mark_own(&self, lattice: &mut Lattice) {
+        /// What a registered word counts beside a later pick of another
+        /// spelling.
+        const OWN_BESIDE_PICK: f32 = 0.5;
+        let Some(own) = self.dicts.own.as_deref() else {
+            return;
+        };
+        let r = lattice.r.clone();
+        let data = lattice.data.clone();
+        for (at, nodes) in lattice.begins.iter_mut().enumerate() {
+            if nodes.is_empty() {
+                continue;
+            }
+            let stop = (at + MAX_WORD_CHARS).min(r.len());
+            let ahead: String = r[at..stop].iter().collect();
+            for found in own.common_prefix_search(&ahead) {
+                let end = at + found.reading.chars().count();
+                let picked = nodes.iter().any(|n| n.end == end && n.learned >= 1.0);
+                // Inside the reading, where the same kana are also a
+                // suffix, a counter or a number (じょう: 状 in 矩形状;
+                // はち: 八 in 十八), the registered word is not what they
+                // are likelier to be: it keeps the weight of any other
+                // dictionary word there, unless it was picked.
+                let leans = at > 0
+                    && nodes.iter().any(|n| {
+                        n.end == end
+                            && n.origin == Origin::Data
+                            && data.flags(n.lid) & (pos::SUFFIX | pos::BOUND | pos::NUMBER) != 0
+                    });
+                for node in nodes.iter_mut().filter(|n| n.end == end) {
+                    if matches!(node.origin, Origin::Through | Origin::Kana)
+                        || data.flags(node.lid) & pos::FUNCTION != 0
+                        || !found.candidates.iter().any(|c| c.surface == node.surface)
+                    {
+                        continue;
+                    }
+                    if leans && node.learned <= 0.0 {
+                        continue;
+                    }
+                    node.own = true;
+                    if node.learned == 0.0 {
+                        node.learned = if picked { OWN_BESIDE_PICK } else { 1.0 };
+                    }
+                }
+            }
+        }
+    }
+
+    /// Mark the nouns written a moment ago (`Node::recent`, see
+    /// `recent`).
+    fn mark_recent(lattice: &mut Lattice) {
+        let words = super::recent::words();
+        if words.is_empty() {
+            return;
+        }
+        let r = lattice.r.clone();
+        let data = lattice.data.clone();
+        for nodes in &mut lattice.begins {
+            for node in nodes.iter_mut() {
+                if !matches!(node.origin, Origin::Data | Origin::System | Origin::User)
+                    || node.is_kana()
+                    || kind_of_flags(data.flags(node.lid)) != 0
+                {
+                    continue;
+                }
+                let read: String = r[node.start..node.end].iter().collect();
+                node.recent = words
+                    .iter()
+                    .any(|(reading, surface)| *reading == read && *surface == node.surface);
+            }
+        }
+    }
+
+    /// Mark the words of what the user writes about — the names and
+    /// terms of a story or a game, from the dictionaries of
+    /// `[conversion] topic_dictionary` (`Node::topic`) — and price them
+    /// `TOPIC_WORD_COST`: as an everyday word of middling frequency.
+    /// じょうご is 漏瑚 to someone who writes about the story it is a name
+    /// in, ahead of the rare 上戸 and 漏斗; ゆき stays 雪, with 由基 next in
+    /// the list. (The model has never read such a name: see
+    /// `vouch_for_user_words`.)
+    fn mark_topic(&self, lattice: &mut Lattice) {
+        let Some(topic) = self.dicts.topic.as_deref() else {
+            return;
+        };
+        let r = lattice.r.clone();
+        let noun = lattice.data.special().noun;
+        for (at, nodes) in lattice.begins.iter_mut().enumerate() {
+            if nodes.is_empty() {
+                continue;
+            }
+            let stop = (at + MAX_WORD_CHARS).min(r.len());
+            let ahead: String = r[at..stop].iter().collect();
+            for found in topic.common_prefix_search(&ahead) {
+                let end = at + found.reading.chars().count();
+                for node in nodes.iter_mut().filter(|n| n.end == end) {
+                    if node.origin == Origin::User
+                        && found.candidates.iter().any(|c| c.surface == node.surface)
+                    {
+                        node.topic = true;
+                        node.cost = TOPIC_WORD_COST;
+                        node.price = TOPIC_WORD_COST;
+                        // (Connected like any noun: a proper noun's
+                        // connections would put it behind again.)
+                        node.lid = noun;
+                        node.rid = noun;
+                    }
+                }
+            }
+        }
+    }
+
+    /// What each word costs while the lattice is searched
+    /// (`Node::search`), and which of the user's words are new to the
+    /// dictionaries (`Node::fresh`).
+    ///
+    /// A choice says which spelling the user wants where a word with that
+    /// reading stands. It does not say that such a word stands wherever
+    /// its kana turn up: someone who picked 量 for りょう has not asked for
+    /// ちりょうして to be ち・量・して. So a picked word is searched at its
+    /// own price, like any word — the lattice names the sentences it
+    /// would name for anybody, and the user's spellings are then put into
+    /// those (`rank::learned_variants`). (Searched cheaper, the picks
+    /// crowded the few sentences named while typing with their own:
+    /// うみにいるかがいる as 生みに入るかが入る, and 海にイルカがいる not
+    /// among them.) A word no dictionary has over its stretch is priced
+    /// as it stands (`LEARNED_WORD_COST`, `USER_WORD_COST`); a spelling
+    /// turned down is dearer by `LEARNED_DISCOUNT`; a word picked before
+    /// against another cut of the kana is cheaper by `RECUT_DISCOUNT`.
+    fn level_learned(lattice: &mut Lattice) {
+        let in_dictionary =
+            |n: &Node| matches!(n.origin, Origin::Data | Origin::System | Origin::User);
+        for nodes in &mut lattice.begins {
+            let facts: Vec<(usize, bool)> =
+                nodes.iter().map(|n| (n.end, in_dictionary(n))).collect();
+            for (at, node) in nodes.iter_mut().enumerate() {
+                node.search = node.price;
+                if node.learned < 0.0 {
+                    node.search += (-node.learned * LEARNED_DISCOUNT as f32) as i32;
+                    continue;
+                }
+                if node.learned > 0.0 || node.origin == Origin::User {
+                    node.fresh = !facts
+                        .iter()
+                        .enumerate()
+                        .any(|(i, (end, known))| i != at && *end == node.end && *known);
+                }
+                if node.recut {
+                    node.search -= RECUT_DISCOUNT;
+                }
+            }
+        }
+    }
+
+    /// The lattice data lists a verb's kana as a word of its own, often a
+    /// cheaper one than any of its kanji (かけ 2231, 掛け 3158, 架け 4957;
+    /// はね 3822, 跳ね 4462): the kana stands for every verb read that
+    /// way, so it is counted as often as all of them together. Left as it
+    /// is, the lattice would argue for kana against every kanji the model
+    /// writes for a verb with namesakes — which is not its business:
+    /// whether a verb is spelled out is for the model and the user to
+    /// say; the lattice is asked which words the kana are. So where a
+    /// verb's kana is cheaper than its kanji, the kanji of the same kind
+    /// of word (the same ids: the same part of speech in the same form,
+    /// so 書け, "write!", has no part in かけ, "hang") come down by the
+    /// difference to the cheapest of them — at most `LEVEL_KANA` (遣り,
+    /// 4703, stays well behind やり, 2254). The kana keeps its cost, so a
+    /// sentence in kana is not dearer than it was against other ways to
+    /// cut the reading.
+    ///
+    /// Only verbs: of a noun, an adverb or an adjective the kana is the
+    /// word itself, and how often it is left in kana is worth knowing
+    /// (よろしく, きれい, たくさん).
+    fn level_kana(data: &LatticeData, nodes: &mut [Node]) {
+        const LEVEL_KANA: i32 = 1000;
+        let kana: Vec<(usize, u16, u16, i32)> = nodes
+            .iter()
+            .filter(|n| {
+                n.origin == Origin::Data && n.is_kana() && data.flags(n.lid) & pos::VERB != 0
+            })
+            .map(|n| (n.end, n.lid, n.rid, n.cost))
+            .collect();
+        for (end, lid, rid, kana_cost) in kana {
+            let same = |n: &Node| {
+                n.origin == Origin::Data
+                    && n.end == end
+                    && n.lid == lid
+                    && n.rid == rid
+                    && prefer::kanji_count(&n.surface) > 0
+            };
+            let Some(cheapest) = nodes.iter().filter(|n| same(n)).map(|n| n.cost).min() else {
+                continue;
+            };
+            let by = (cheapest - kana_cost).clamp(0, LEVEL_KANA);
+            if by == 0 {
+                continue;
+            }
+            for node in nodes.iter_mut().filter(|n| same(n)) {
+                node.price = node.cost - by;
+            }
+        }
+    }
+
+    /// Give every word of the lattice the weight of the user's earlier
+    /// choices (`Node::learned`). A word right after a number is weighed
+    /// as a counter first (`〈数〉さい`).
+    fn mark_learned(&self, lattice: &mut Lattice, after_number: bool) {
+        if self.learning.is_none() {
+            return;
+        }
+        let r = lattice.r.clone();
+        let data = lattice.data.clone();
+        for nodes in &mut lattice.begins {
+            for node in nodes.iter_mut() {
+                if matches!(node.origin, Origin::Through | Origin::Kana) {
+                    continue;
+                }
+                let read: String = r[node.start..node.end].iter().collect();
+                if node.start == 0 && after_number {
+                    let key = format!("{}{read}", prefer::NUMBER_MARK);
+                    node.learned = self.learned_weight(&data, &key, &node.surface, node.lid);
+                    if node.learned != 0.0 {
+                        continue;
+                    }
+                }
+                node.learned = self.learned_weight(&data, &read, &node.surface, node.lid);
+            }
+            // Kana picked over a verb or an adjective turned its stem
+            // down (かれ over 枯れ), and that is all the pick says: the
+            // kana of another kind of word with that reading (かれ, the
+            // pronoun) is not "wanted in kana" for it.
+            let turned_down: Vec<(usize, u8)> = nodes
+                .iter()
+                .filter(|n| {
+                    n.origin == Origin::Data && !n.is_kana() && {
+                        let read: String = r[n.start..n.end].iter().collect();
+                        stem(&read, &n.surface).is_some_and(|(stem_reading, stem_surface)| {
+                            self.learning.as_ref().is_some_and(|cache| {
+                                cache.stem(&stem_reading, &stem_surface) == Some(false)
+                            })
+                        })
+                    }
+                })
+                .map(|n| (n.end, kind_of_flags(data.flags(n.lid))))
+                .collect();
+            for node in nodes.iter_mut() {
+                if node.origin == Origin::Data
+                    && node.is_kana()
+                    && node.learned > 0.0
+                    && turned_down.iter().any(|(end, _)| *end == node.end)
+                    && !turned_down.iter().any(|(end, kind)| {
+                        *end == node.end && *kind == kind_of_flags(data.flags(node.lid))
+                    })
+                {
+                    node.learned = 0.0;
+                }
+            }
+            for node in nodes.iter_mut() {
+                node.picked = node.learned > 0.0;
+                if let Some(cache) = &self.learning
+                    && !matches!(node.origin, Origin::Through | Origin::Kana)
+                {
+                    let read: String = r[node.start..node.end].iter().collect();
+                    node.recut = cache.recuts(&read).contains(&node.surface);
+                }
+            }
+            // Kana picked for a reading once is no longer wanted where the
+            // kanji of the same word were picked since — in whatever form:
+            // that pick is the stem's (a pick of the kana over the kanji
+            // would have turned the stem down).
+            let wanted: Vec<usize> = nodes
+                .iter()
+                .filter(|n| n.learned >= 1.0 && !n.is_kana())
+                .filter(|n| {
+                    let read: String = r[n.start..n.end].iter().collect();
+                    stem(&read, &n.surface).is_some()
+                })
+                .map(|n| n.end)
+                .collect();
+            for node in nodes.iter_mut() {
+                if node.is_kana() && node.learned > 0.0 && wanted.contains(&node.end) {
+                    node.learned = 0.0;
+                }
+            }
+        }
+    }
+
+    /// How much the user wants `surface` for `reading`, from what they
+    /// picked before: 1 for the latest pick for exactly this reading,
+    /// `OLDER_PICK` for the `OLDER_PICKS` before it; for an inflecting
+    /// word, 1 when the kanji of its stem were picked in any form (過ぎる
+    /// → 過ぎた), -1 when the kana was picked over them; 0 when nothing
+    /// was said. Particles and auxiliaries are never weighed: nobody
+    /// picks は.
+    ///
+    /// The older picks count nearly as much as the latest: someone who
+    /// picked 漢字 and, another day, 感じ writes both words, and which
+    /// one a sentence wants is for the model to say — the latest pick is
+    /// only the one to show when the model cannot tell them apart.
+    pub(super) fn learned_weight(
+        &self,
+        data: &LatticeData,
+        reading: &str,
+        surface: &str,
+        lid: u16,
+    ) -> f32 {
+        /// The picks before the latest for a reading.
+        const OLDER_PICK: f32 = 0.8;
+        const OLDER_PICKS: usize = 3;
+        /// Picks of the kana over a verb's kanji from which the kana is
+        /// wanted in all its forms.
+        const HABIT: u32 = 2;
+        let Some(cache) = &self.learning else {
+            return 0.0;
+        };
+        if data.flags(lid) & pos::FUNCTION != 0 {
+            return 0.0;
+        }
+        // What was said about the stem is the latest word on every form
+        // of the verb, this one included.
+        // (Of an inflecting word only: 色いろ is no form of 色んな. And
+        // the stem picked last is the latest word — the others picked
+        // for the same kana count as older picks: つけた is 付けた after
+        // 付け was picked, though 突き was picked before.)
+        if data.flags(lid) & pos::INFLECTS != 0
+            && let Some((stem_reading, stem_surface)) = stem(reading, surface)
+        {
+            match cache.stem(&stem_reading, &stem_surface) {
+                Some(true) => {
+                    return if cache.stems(&stem_reading).first() == Some(&stem_surface) {
+                        1.0
+                    } else {
+                        OLDER_PICK
+                    };
+                }
+                // The kana picked over the kanji once is one more way
+                // the user writes that form (the pick is on record for
+                // the form itself, see `learn_word`), and the kanji is
+                // no longer "wanted in every form" — but it is not
+                // turned down: いっ picked over 行っ once does not make
+                // 会社にいった anything but 行った. Picked `HABIT` times,
+                // the kana is how the user writes the verb.
+                Some(false) if cache.stem_refusals(&stem_reading, &stem_surface) >= HABIT => {
+                    return -1.0;
+                }
+                Some(false) => {}
+                None => {}
+            }
+        }
+        match cache
+            .chosen(reading)
+            .iter()
+            .position(|picked| picked == surface)
+        {
+            Some(0) => 1.0,
+            Some(at) if at <= OLDER_PICKS => OLDER_PICK,
+            _ => 0.0,
+        }
+    }
+}
+
+/// The stem of an inflecting word written with kanji and okurigana: the
+/// reading and the spelling without the kana they end with in common
+/// (すぎる・過ぎる → す・過; かいた・書いた → か・書). `None` for a word
+/// without okurigana, one written in kana, and one whose kanji are not
+/// at its start.
+pub(super) fn stem(reading: &str, surface: &str) -> Option<(String, String)> {
+    let r: Vec<char> = reading.chars().collect();
+    let s: Vec<char> = surface.chars().collect();
+    let mut tail = 0;
+    while tail < r.len()
+        && tail < s.len()
+        && script(s[s.len() - 1 - tail]) == Script::Hira
+        && s[s.len() - 1 - tail] == r[r.len() - 1 - tail]
+    {
+        tail += 1;
+    }
+    let (stem_r, stem_s) = (&r[..r.len() - tail], &s[..s.len() - tail]);
+    if tail == 0
+        || stem_r.is_empty()
+        || stem_s.is_empty()
+        || !stem_s.iter().all(|c| script(*c) == Script::Kanji)
+    {
+        return None;
+    }
+    Some((stem_r.iter().collect(), stem_s.iter().collect()))
+}
+
+#[cfg(test)]
+pub(super) mod test_data {
+    use super::*;
+
+    pub(in crate::core) const NOUN: u16 = 1;
+    pub(in crate::core) const PARTICLE: u16 = 2;
+    pub(in crate::core) const VERB: u16 = 3;
+    pub(in crate::core) const AUX: u16 = 4;
+    pub(in crate::core) const BOUND_VERB: u16 = 5;
+    pub(in crate::core) const ADVERB: u16 = 6;
+    pub(in crate::core) const PROPER: u16 = 10;
+    pub(in crate::core) const SUFFIX: u16 = 11;
+
+    /// A small lattice: nouns, particles, verbs in a few forms.
+    pub(in crate::core) fn tiny(words: &[(&str, u16, i16, &str)]) -> Arc<LatticeData> {
+        let words: Vec<(&str, u16, u16, i16, &str)> = words
+            .iter()
+            .map(|(reading, id, cost, surface)| (*reading, *id, *id, *cost, *surface))
+            .collect();
+        tiny_of(&words)
+    }
+
+    /// `tiny`, of words that may begin as one kind of word and end as
+    /// another (reading, left id, right id, cost, spelling): compounds.
+    pub(in crate::core) fn tiny_of(words: &[(&str, u16, u16, i16, &str)]) -> Arc<LatticeData> {
+        Arc::new(LatticeData::from_tables(
+            &[
+                "BOS/EOS,*,*,*,*,*,*",
+                "名詞,一般,*,*,*,*,*",
+                "助詞,格助詞,一般,*,*,*,*",
+                "動詞,自立,*,*,一段,連用形,*",
+                "助動詞,*,*,*,特殊・タ,基本形,た",
+                "動詞,非自立,*,*,一段,基本形,すぎる",
+                "副詞,一般,*,*,*,*,*",
+                "名詞,数,アラビア数字,*,*,*,*",
+                "記号,一般,*,*,*,*,*",
+                "記号,アルファベット,*,*,*,*,*",
+                "名詞,固有名詞,一般,*,*,*,*",
+                "名詞,接尾,一般,*,*,*,*",
+            ],
+            |rid, lid| match (rid, lid) {
+                // Grammar in miniature: a noun takes a particle, a particle
+                // a verb or a noun, a verb an auxiliary; a noun right
+                // after a noun, or a particle after a particle, is dear.
+                (0, PARTICLE) | (0, AUX) => 3000,
+                (NOUN, PARTICLE) | (PROPER, PARTICLE) => 0,
+                (PARTICLE, VERB) | (PARTICLE, NOUN) | (PARTICLE, ADVERB) => 200,
+                (VERB, AUX) | (VERB, BOUND_VERB) | (NOUN, BOUND_VERB) => 0,
+                (NOUN, NOUN) => 1500,
+                (NOUN, SUFFIX) => 100,
+                (PARTICLE, PARTICLE) => 2500,
+                (VERB, NOUN) => 1200,
+                (_, 0) | (0, _) => 300,
+                _ => 800,
+            },
+            |rid, lid| !matches!(lid, PARTICLE | AUX | BOUND_VERB | SUFFIX) && rid != 0,
+            words,
+        ))
+    }
+}
diff --git a/karukan-im/core/src/core/engine/mod.rs b/karukan-im/core/src/core/engine/mod.rs
index 4330697..4375152 100644
--- a/karukan-im/core/src/core/engine/mod.rs
+++ b/karukan-im/core/src/core/engine/mod.rs
@@ -5,6 +5,7 @@
 
 mod cache;
 mod chunk;
+mod colloc;
 mod conversion;
 mod cursor;
 mod display;
@@ -13,9 +14,18 @@ mod guard;
 mod init;
 mod input;
 mod input_buffer;
+mod inspect;
+mod lattice;
 mod mode;
 mod model;
+mod phrase;
+mod prefer;
+mod rank;
+mod ranked;
+mod recent;
+mod recut;
 mod strategy;
+mod swap;
 mod types;
 
 pub use types::*;
@@ -124,6 +134,17 @@ pub struct InputMethodEngine {
     converters: Converters,
     /// Surrounding text context from the editor (text around cursor)
     surrounding_context: Option<SurroundingContext>,
+    /// What the engine itself has put at the caret since the caret last
+    /// moved: the text it committed and the keys it let through. An
+    /// editor that reports no surrounding text (a terminal, many
+    /// toolkits) would otherwise leave every composition without any
+    /// context at all — the sentence just committed included.
+    /// The user's own words from the learning record (`auto_persona`; see
+    /// `persona_judge`), as of the learning revision in
+    /// `persona_revision`.
+    learned_persona: String,
+    persona_revision: Option<u64>,
+    own_context: prefer::OwnContext,
     /// Engine configuration
     config: EngineConfig,
     /// Conversion timing and adaptive model metrics
@@ -148,9 +169,15 @@ pub struct InputMethodEngine {
     /// Shifted along with edits (`edit_with_chunk_breaks`) and cleared when
     /// the composition ends.
     chunk_breaks: Vec<usize>,
+    /// Where a chunk that reached the length cap ends on a word instead
+    /// (see `chunk::word_cut`), by the chunk's reading. `None`: nowhere.
+    word_cuts: std::cell::RefCell<std::collections::HashMap<String, Option<usize>>>,
     /// LRU cache of model conversion results keyed by reading + lctx +
     /// strategy. Content-addressed, so it survives commits and resets.
     conversion_cache: ConversionCache,
+    /// Model log-probabilities already computed (see `prefer`): what the
+    /// model thinks of a surface it did not necessarily propose.
+    score_cache: prefer::ScoreCache,
     /// Suppresses the auto-suggest model call while a conversion detours
     /// through the composing path and throws the render away. Owned by
     /// `in_composing`, which sets and clears it around the one call.
@@ -159,6 +186,14 @@ pub struct InputMethodEngine {
     /// selects. The Conversion state owns its own list; this covers the
     /// Composing state, which renders candidates without holding them.
     shown_suggestions: CandidateList,
+    /// The conversion Space last built with the lattice (see `ranked`);
+    /// gone when the composition ends.
+    rank_memo: Option<ranked::RankMemo>,
+    /// The conversion taken apart into phrases (see `phrase`), while it
+    /// is being edited phrase by phrase.
+    phrase_edit: Option<phrase::PhraseEdit>,
+    /// What live conversion ranked, kept between keystrokes.
+    live_ranks: ranked::LiveRanks,
     /// Dictionaries (system, user)
     dicts: Dictionaries,
     /// Learning cache (user conversion history)
@@ -173,6 +208,10 @@ pub struct InputMethodEngine {
 impl InputMethodEngine {
     /// Create a new IME engine
     pub fn new() -> Self {
+        // (A test starts with nothing "written a moment ago", whichever
+        // test ran before it on the same thread.)
+        #[cfg(test)]
+        recent::clear();
         Self {
             state: InputState::Empty,
             converters: Converters {
@@ -191,9 +230,17 @@ impl InputMethodEngine {
             live: LiveConversion::default(),
             chunks: Vec::new(),
             chunk_breaks: Vec::new(),
+            word_cuts: Default::default(),
             conversion_cache: ConversionCache::default(),
+            score_cache: prefer::ScoreCache::default(),
+            own_context: prefer::OwnContext::default(),
+            learned_persona: String::new(),
+            persona_revision: None,
             suppress_suggest: false,
             shown_suggestions: CandidateList::default(),
+            rank_memo: None,
+            phrase_edit: None,
+            live_ranks: ranked::LiveRanks::default(),
             dicts: Dictionaries::default(),
             learning: None,
             model_loading: None,
@@ -285,6 +332,7 @@ impl InputMethodEngine {
         self.mode = ModeState::default();
         self.clear_composition();
         self.metrics = ConversionMetrics::default();
+        self.own_context.clear();
     }
 
     /// Drop all composition-scoped state in one place: the input buffer, the
@@ -297,6 +345,8 @@ impl InputMethodEngine {
         self.chunks.clear();
         self.chunk_breaks.clear();
         self.shown_suggestions = CandidateList::default();
+        self.rank_memo = None;
+        self.phrase_edit = None;
     }
 
     /// End the composition: clear the buffer, live display, and chunks,
@@ -326,6 +376,11 @@ impl InputMethodEngine {
     /// Consumed even with nothing to select, so the chord never leaks to the
     /// application.
     pub(super) fn select_shown_candidate(&mut self, digit: usize) -> EngineResult {
+        // A conversion taken apart into phrases: the list on screen is the
+        // focused phrase's, and picking from it commits nothing.
+        if self.phrase_edit.is_some() && matches!(self.state, InputState::Conversion { .. }) {
+            return self.pick_phrase_candidate(digit);
+        }
         let Some(candidates) = self.shown_candidates_mut() else {
             return EngineResult::not_consumed();
         };
@@ -377,6 +432,7 @@ impl InputMethodEngine {
     /// Update state to Composing with the current preedit, returning it.
     /// Automatically uses live conversion display when `live_text()` is non-empty.
     fn set_composing_state(&mut self) -> Preedit {
+        self.phrase_edit = None;
         let preedit = self.build_composing_preedit();
         self.state = InputState::Composing {
             preedit: preedit.clone(),
@@ -596,7 +652,9 @@ impl InputMethodEngine {
 
     /// Process a key event
     pub fn process_key(&mut self, key: &KeyEvent) -> EngineResult {
+        self.refresh_persona();
         let result = self.dispatch_key(key);
+        self.own_context.follow(key, &result);
         self.hide_candidate_window(result)
     }
 
@@ -630,6 +688,15 @@ impl InputMethodEngine {
             return EngineResult::not_consumed();
         }
 
+        // 無変換: switch the kana type of the composition (bare press only,
+        // like 変換 — a modified chord may be an app or fcitx5 shortcut)
+        if key.keysym == Keysym::MUHENKAN
+            && !key.modifiers.any()
+            && let Some(result) = self.switch_kana_type()
+        {
+            return result;
+        }
+
         // Ctrl+Shift+L: toggle live conversion (works in all states)
         if key.modifiers.control_key
             && key.modifiers.shift_key
@@ -638,13 +705,8 @@ impl InputMethodEngine {
             return self.toggle_live_conversion();
         }
 
-        // Ctrl+Shift+V: toggle the verbose aux line (works in all states)
-        if key.modifiers.control_key
-            && key.modifiers.shift_key
-            && (key.keysym == Keysym::KEY_V || key.keysym == Keysym::KEY_V_UPPER)
-        {
-            return self.toggle_verbose();
-        }
+        // (Ctrl+Shift+V is the terminal's paste: it is no shortcut of the
+        // engine's. The aux line's details are `[display] verbose`.)
 
         // Reset adaptive model flag when starting a new word (first key in Empty state)
         if matches!(self.state, InputState::Empty) {
@@ -711,8 +773,9 @@ impl InputMethodEngine {
         let text = match &self.state {
             InputState::Empty => String::new(),
             InputState::Composing { .. } => {
+                // Not learned: nobody chose this text (see `commit_composing`).
                 let (reading, text) = self.resolve_composing_commit();
-                self.record_learning(&reading, &text);
+                self.remember_recent(&reading, &text);
                 self.end_composition();
                 text
             }
diff --git a/karukan-im/core/src/core/engine/mode.rs b/karukan-im/core/src/core/engine/mode.rs
index f9bade7..0e2168f 100644
--- a/karukan-im/core/src/core/engine/mode.rs
+++ b/karukan-im/core/src/core/engine/mode.rs
@@ -64,24 +64,161 @@ impl InputMethodEngine {
         EngineResult::consumed().with_action(aux)
     }
 
-    /// Ctrl+Shift+V: turn the aux line's debug details on or off. The next
-    /// render picks it up, so no state has to be rebuilt here.
-    pub(super) fn toggle_verbose(&mut self) -> EngineResult {
-        self.config.verbose = !self.config.verbose;
-        let mode = if self.config.verbose { "ON" } else { "OFF" };
-        debug!("Verbose display toggled: {}", mode);
-        // Re-render the line the user is looking at, so the change shows now
-        // rather than on the next keystroke. Nothing is being typed in the
-        // Empty state, so there the toggle reports itself instead.
-        let aux = match &self.state {
+    /// 無変換: switch what the composition is written in — ひらがな →
+    /// カタカナ → the English word → ひらがな. From the composition it
+    /// goes to ひらがな where live conversion shows something else, and
+    /// on to カタカナ where the hiragana is what is on screen already; a
+    /// selection that is none of the three (kanji) goes to ひらがな. The
+    /// English word is the dictionaries' word in Latin letters for
+    /// exactly this reading (あっぷる → Apple); a reading without one
+    /// goes from カタカナ back to ひらがな. The candidate window stays
+    /// closed, as in MS-IME; Space reopens it, Enter or typing commits.
+    /// `None` when there is nothing to switch (Empty state, emoji queries).
+    pub(super) fn switch_kana_type(&mut self) -> Option<EngineResult> {
+        if self.mode.current() == InputMode::Emoji {
+            return None;
+        }
+        // A conversion taken apart into phrases: the focused phrase only.
+        if self.phrase_edit.is_some() && matches!(self.state, InputState::Conversion { .. }) {
+            return Some(self.switch_phrase_kana());
+        }
+        let (reading, selected) = match &self.state {
+            InputState::Empty => return None,
+            InputState::Composing { .. } => {
+                let shown = self.live_text_with_pending();
+                let result = self.start_conversion(LearningLookup::Use);
+                let InputState::Conversion { reading, .. } = &self.state else {
+                    return Some(result);
+                };
+                // What was on screen: the live conversion's text, or the
+                // hiragana as typed.
+                let shown = if shown.is_empty() {
+                    reading.clone()
+                } else {
+                    shown
+                };
+                (reading.clone(), shown)
+            }
             InputState::Conversion {
                 reading,
                 candidates,
                 ..
-            } => self.format_aux_conversion(reading, candidates),
-            InputState::Composing { .. } => self.format_aux_suggest(),
-            InputState::Empty => format!("詳細表示: {mode}"),
+            } => (
+                reading.clone(),
+                candidates.selected_text().unwrap_or_default().to_string(),
+            ),
+        };
+        let text = self.next_written_form(&reading, &selected);
+        Some(self.focus_written_form(text))
+    }
+
+    /// What 無変換 turns `selected`, a spelling of `reading`, into (see
+    /// `switch_kana_type`).
+    pub(super) fn next_written_form(&mut self, reading: &str, selected: &str) -> String {
+        let hiragana = reading.to_string();
+        let katakana = karukan_engine::hiragana_to_katakana(reading);
+        if selected == hiragana && katakana != hiragana {
+            katakana
+        } else if selected == katakana {
+            self.english_word(reading).unwrap_or(hiragana)
+        } else {
+            hiragana
+        }
+    }
+
+    /// The word in Latin letters for exactly `reading`, written the way
+    /// it is written: the spellings the dictionaries have for it (the
+    /// user's first), and for a spelling all in capitals its ordinary
+    /// forms too (RUST: Rust, rust) — the one the model thinks likeliest
+    /// after the text before the caret. A spelling of more than
+    /// `ACRONYM_CHARS` letters all in capitals is `SHOUTING` behind: the
+    /// dictionaries list DISCODE ahead of Discord, and nobody means that
+    /// (AI and PC are what they are). Half-width before full-width.
+    /// Without a model: the first spelling that is not all capitals.
+    fn english_word(&mut self, reading: &str) -> Option<String> {
+        const ACRONYM_CHARS: usize = 3;
+        const SHOUTING: f32 = 4.0;
+        const SPELLINGS: usize = 12;
+        let mut found: Vec<String> = Vec::new();
+        for dict in [self.dicts.user.as_deref(), self.dicts.system.as_deref()]
+            .into_iter()
+            .flatten()
+        {
+            if let Some(hit) = dict.exact_match_search(reading) {
+                for text in hit.candidates.iter().map(|c| c.surface.as_str()) {
+                    if conversion::is_latin_only(text)
+                        && text.chars().any(|c| c.is_ascii_alphabetic())
+                        && !found.iter().any(|known| known == text)
+                    {
+                        found.push(text.to_string());
+                    }
+                }
+            }
+        }
+        if found.iter().any(|text| text.is_ascii()) {
+            found.retain(|text| text.is_ascii());
+        }
+        found.truncate(SPELLINGS);
+        let shouts = |text: &str| {
+            let letters = text.chars().filter(|c| c.is_alphabetic()).count();
+            letters > ACRONYM_CHARS && !text.chars().any(char::is_lowercase)
+        };
+        for text in found.clone() {
+            if shouts(&text) && text.is_ascii() {
+                let lower = text.to_ascii_lowercase();
+                let mut capital = lower.clone();
+                if let Some(first) = capital.get_mut(0..1) {
+                    first.make_ascii_uppercase();
+                }
+                for form in [capital, lower] {
+                    if !found.contains(&form) {
+                        found.push(form);
+                    }
+                }
+            }
+        }
+        if found.is_empty() {
+            return None;
+        }
+        let lctx = self.truncate_context_for_api();
+        let asked: Vec<&str> = found.iter().map(String::as_str).collect();
+        let scores = self.model_scores_from(ModelRole::Main, reading, &lctx, &asked);
+        let rank = |at: usize| -> f32 {
+            let model = scores.as_ref().map_or(0.0, |scores| scores[at]);
+            // (The dictionaries' order breaks a tie.)
+            model - if shouts(&found[at]) { SHOUTING } else { 0.0 } - at as f32 * 0.01
+        };
+        (0..found.len())
+            .max_by(|a, b| rank(*a).total_cmp(&rank(*b)))
+            .map(|at| found[at].clone())
+    }
+
+    /// Select `text` in the conversion's list, adding it when the list
+    /// does not offer it.
+    fn focus_written_form(&mut self, text: String) -> EngineResult {
+        let InputState::Conversion {
+            preedit,
+            candidates,
+            reading,
+            ..
+        } = &mut self.state
+        else {
+            return EngineResult::consumed();
         };
-        EngineResult::consumed().with_action(EngineAction::UpdateAuxText(aux))
+        let index = match candidates.candidates().iter().position(|c| c.text == text) {
+            Some(index) => index,
+            None => {
+                let mut candidate = Candidate::with_reading(text.clone(), reading.clone());
+                candidate.source = Some(CandidateSource::Fallback);
+                candidates.push(candidate);
+                candidates.len() - 1
+            }
+        };
+        candidates.set_cursor(index);
+        *preedit = Preedit::with_text_highlighted(&text);
+        EngineResult::consumed()
+            .with_action(EngineAction::UpdatePreedit(preedit.clone()))
+            .with_action(EngineAction::HideCandidates)
+            .with_action(EngineAction::HideAuxText)
     }
 }
diff --git a/karukan-im/core/src/core/engine/model.rs b/karukan-im/core/src/core/engine/model.rs
index f42c7b7..e4e32cb 100644
--- a/karukan-im/core/src/core/engine/model.rs
+++ b/karukan-im/core/src/core/engine/model.rs
@@ -348,6 +348,21 @@ impl InputMethodEngine {
     /// the cost stays bounded however long the reading grows. An empty
     /// result means "the model produced nothing"; a candidate equal to the
     /// reading is a real answer (kana-only words convert to themselves).
+    /// How Space splits `reading` for the model: the text already converted
+    /// on the chunk grid before the beamed span, the span's reading (empty
+    /// when the reading ends outside Japanese) and the span's left context.
+    /// Live conversion converts that same span with that same context, so
+    /// what is preferred for it (see `prefer`) agrees between the two.
+    pub(super) fn span_parts(&mut self, reading: &str) -> (String, String, String) {
+        let base_ctx = self.truncate_context_for_api();
+        let chars: Vec<char> = reading.chars().collect();
+        let span_start = self.beam_span_start(&chars);
+        let prefix = self.convert_on_chunk_grid(&chars[..span_start], &base_ctx);
+        let span: String = chars[span_start..].iter().collect();
+        let lctx = self.lctx_for(&base_ctx, &prefix);
+        (prefix, span, lctx)
+    }
+
     pub(super) fn model_candidates(&mut self, reading: &str, num_candidates: usize) -> Vec<String> {
         if !karukan_engine::contains_kana(reading) {
             return Vec::new();
diff --git a/karukan-im/core/src/core/engine/phrase.rs b/karukan-im/core/src/core/engine/phrase.rs
new file mode 100644
index 0000000..edaf2bc
--- /dev/null
+++ b/karukan-im/core/src/core/engine/phrase.rs
@@ -0,0 +1,680 @@
+//! Converting phrase by phrase.
+//!
+//! Space converts the whole reading and lists whole sentences. In a long
+//! sentence that is the wrong tool for fixing one word: the list cannot
+//! hold every combination of every word's spellings. So the conversion
+//! can be taken apart into its phrases (文節 — a word with the particles
+//! and endings that hang on it), the way Windows' and Mozc's conversion
+//! works:
+//!
+//! * ← → move from phrase to phrase (the first ← goes to the last phrase,
+//!   the first → to the first), Home/End jump to the ends;
+//! * Space / ↓ / Tab and Shift+Space / ↑ step through the focused
+//!   phrase's own candidates, Ctrl+1–9 picks one;
+//! * Shift+← Shift+→ make the focused phrase one kana shorter or longer;
+//!   what follows it is converted again;
+//! * Enter commits everything, a printable key commits and starts the
+//!   next composition (`commit_on_input`), Esc and Backspace go back to
+//!   the reading.
+//!
+//! The phrases come from the lattice (`Lattice::phrases`), each chunk of
+//! the reading cut on its own, and each phrase's candidates from the same
+//! ranking Space uses, run on the phrase's reading with everything left
+//! of it as its context. What is picked is learned word by word.
+
+use karukan_engine::lattice::pos;
+
+use super::lattice::{Edge, Origin, Path};
+use super::rank::{Purpose, word_before};
+use super::*;
+use crate::core::preedit::{AttributeType, PreeditSegment};
+
+/// One phrase of the conversion.
+pub(in crate::core) struct PhraseItem {
+    pub reading: String,
+    pub text: String,
+    /// What the conversion had put for this reading; empty for a phrase
+    /// the user made by moving a boundary.
+    pub shown: String,
+    /// Built when the phrase is first focused.
+    pub candidates: Option<CandidateList>,
+}
+
+/// A conversion taken apart into phrases.
+pub(in crate::core) struct PhraseEdit {
+    pub items: Vec<PhraseItem>,
+    pub focus: usize,
+    /// The editor's text left of the composition.
+    pub base: String,
+}
+
+impl PhraseEdit {
+    pub(super) fn text(&self) -> String {
+        self.items.iter().map(|item| item.text.as_str()).collect()
+    }
+
+    fn text_before(&self, at: usize) -> String {
+        self.items[..at]
+            .iter()
+            .map(|item| item.text.as_str())
+            .collect()
+    }
+}
+
+/// Where the focus goes when the phrases are entered.
+#[derive(Clone, Copy, PartialEq, Eq)]
+pub(super) enum Enter {
+    First,
+    Last,
+}
+
+/// Model answers asked for per phrase.
+const PHRASE_BEAMS: usize = 3;
+
+impl InputMethodEngine {
+    /// `text` (a conversion of `reading` after `lctx`) as phrases. One
+    /// phrase holding everything when the lattice cannot line the two up.
+    fn phrases_of(
+        &self,
+        reading: &str,
+        text: &str,
+        lctx: &str,
+        last: bool,
+        starts_phrase: bool,
+    ) -> Vec<PhraseItem> {
+        let whole = || {
+            vec![PhraseItem {
+                reading: reading.to_string(),
+                text: text.to_string(),
+                shown: text.to_string(),
+                candidates: None,
+            }]
+        };
+        if !conversion::has_kana(reading) {
+            return whole();
+        }
+        let after_number = lctx.chars().next_back().is_some_and(|c| c.is_ascii_digit());
+        let Some(lattice) = self.lattice_with(reading, true, after_number) else {
+            return whole();
+        };
+        let right = if last { Edge::Closed } else { Edge::Open };
+        let left = if starts_phrase {
+            Edge::Closed
+        } else {
+            self.left_edge(lctx)
+        };
+        let Some(path) = lattice.price(text, left, right) else {
+            return whole();
+        };
+        let path = lattice.apart(&path);
+        let mut items: Vec<PhraseItem> = Vec::new();
+        for phrase in lattice.phrases(&path) {
+            let read: String = lattice.r[phrase.reading.clone()].iter().collect();
+            // A mark (、。！) goes with the phrase before it.
+            let mark = !phrase.text.chars().any(char::is_alphanumeric);
+            match items.last_mut() {
+                Some(prev) if mark => {
+                    prev.reading.push_str(&read);
+                    prev.text.push_str(&phrase.text);
+                    prev.shown.push_str(&phrase.text);
+                }
+                _ => items.push(PhraseItem {
+                    reading: read,
+                    shown: phrase.text.clone(),
+                    text: phrase.text,
+                    candidates: None,
+                }),
+            }
+        }
+        if items.is_empty() { whole() } else { items }
+    }
+
+    /// Take the selected candidate of the conversion apart into phrases.
+    /// `None` when there is nothing to take apart: no lattice data, a
+    /// narrowed source view, or a candidate for another reading (a
+    /// predictive one).
+    fn start_phrases(&mut self, enter: Enter) -> Option<EngineResult> {
+        self.dicts.lattice.as_ref()?;
+        let (reading, text) = match &self.state {
+            InputState::Conversion {
+                candidates,
+                reading,
+                filter: None,
+                ..
+            } => {
+                let selected = candidates.selected()?;
+                if selected.reading.as_deref().is_some_and(|r| r != reading) {
+                    return None;
+                }
+                (reading.clone(), selected.text.clone())
+            }
+            _ => return None,
+        };
+        if self.mode.current() == InputMode::Emoji || conversion::is_character_query(&reading) {
+            return None;
+        }
+        let base = self.truncate_context_for_api();
+        let chars: Vec<char> = reading.chars().collect();
+        // Chunk by chunk, as the reading was converted: the text of the
+        // chunks before the last is what the grid has for them.
+        let span_start = self.beam_span_start(&chars);
+        let grid = self.convert_chunks(&chars[..span_start], &base);
+        let prefix: String = grid.iter().map(|c| c.converted.as_str()).collect();
+        let mut items: Vec<PhraseItem> = Vec::new();
+        match text.strip_prefix(prefix.as_str()) {
+            Some(tail) => {
+                let mut before = String::new();
+                for chunk in &grid {
+                    let lctx = self.lctx_for(&base, &before);
+                    items.extend(self.phrases_of(
+                        &chunk.reading,
+                        &chunk.converted,
+                        &lctx,
+                        false,
+                        false,
+                    ));
+                    before.push_str(&chunk.converted);
+                }
+                let span: String = chars[span_start..].iter().collect();
+                let lctx = self.lctx_for(&base, &before);
+                items.extend(self.phrases_of(&span, tail, &lctx, true, false));
+            }
+            // The candidate is not the grid's text plus a tail (a
+            // dictionary word for the whole reading): cut it as a whole.
+            None => items.extend(self.phrases_of(&reading, &text, &base, true, false)),
+        }
+        // A chunk that is only marks (the 。 after a chunk that already
+        // holds a 、) goes with the phrase before it, like a mark inside a
+        // chunk.
+        let mut merged: Vec<PhraseItem> = Vec::with_capacity(items.len());
+        for item in items {
+            match merged.last_mut() {
+                Some(prev) if !item.text.chars().any(char::is_alphanumeric) => {
+                    prev.reading.push_str(&item.reading);
+                    prev.text.push_str(&item.text);
+                    prev.shown.push_str(&item.shown);
+                }
+                _ => merged.push(item),
+            }
+        }
+        let items = merged;
+        if items.is_empty() {
+            return None;
+        }
+        let focus = match enter {
+            Enter::First => 0,
+            Enter::Last => items.len() - 1,
+        };
+        self.phrase_edit = Some(PhraseEdit { items, focus, base });
+        Some(self.show_phrases())
+    }
+
+    /// The candidates of the phrase at `at`: what it has now first, then
+    /// the ranking of its reading in its context, the dictionaries' words
+    /// for exactly its reading, the kana, and the rewriter's variants.
+    fn phrase_candidates(&mut self, at: usize) -> CandidateList {
+        let Some(edit) = &self.phrase_edit else {
+            return CandidateList::default();
+        };
+        let item = &edit.items[at];
+        let (reading, current) = (item.reading.clone(), item.text.clone());
+        let last = at + 1 == edit.items.len();
+        let lctx = self.lctx_for(&edit.base, &edit.text_before(at));
+        // The phrases after it, as they stand: their words are near this
+        // one's (see `colloc`).
+        let rctx: String = edit.items[at + 1..]
+            .iter()
+            .map(|item| item.text.as_str())
+            .collect();
+        let candidate = |text: String, source: CandidateSource| Candidate {
+            text,
+            reading: Some(reading.clone()),
+            source: Some(source),
+            description: None,
+        };
+        let mut out: Vec<Candidate> = vec![candidate(current, CandidateSource::Model)];
+        if conversion::has_kana(&reading) {
+            let chosen: Vec<String> = self
+                .learning
+                .as_ref()
+                .map(|cache| cache.chosen(&reading))
+                .unwrap_or_default();
+            let beams =
+                self.run_kana_kanji_conversion(&reading, &lctx, PHRASE_BEAMS, Budget::Space);
+            match self.rank_between(
+                &reading,
+                &lctx,
+                &rctx,
+                &beams,
+                Purpose::Phrase {
+                    first: at == 0,
+                    last,
+                },
+                ModelRole::Main,
+                true,
+            ) {
+                Some(ranking) => {
+                    for ranked in Self::listed_for_phrase(&ranking) {
+                        let source = if chosen.contains(&ranked.text) {
+                            CandidateSource::Learning
+                        } else if beams.contains(&ranked.text) {
+                            CandidateSource::Model
+                        } else {
+                            CandidateSource::Dictionary
+                        };
+                        out.push(candidate(ranked.text.clone(), source));
+                    }
+                }
+                None => out.extend(
+                    beams
+                        .into_iter()
+                        .map(|text| candidate(text, CandidateSource::Model)),
+                ),
+            }
+            for text in chosen {
+                out.push(candidate(text, CandidateSource::Learning));
+            }
+        }
+        let hits = self.search_dictionaries(
+            &reading,
+            "",
+            usize::MAX,
+            0,
+            conversion::MIN_PREDICTIVE_PREFIX_CHARS,
+            None,
+        );
+        for ac in hits.exact {
+            if ac.text.chars().any(char::is_alphanumeric) {
+                out.push(ac.into_candidate(&reading));
+            }
+        }
+        out.push(candidate(reading.clone(), CandidateSource::Fallback));
+        out.push(candidate(
+            karukan_engine::hiragana_to_katakana(&reading),
+            CandidateSource::Fallback,
+        ));
+        for (variant, description) in self.rewriter_variants(&reading) {
+            out.push(Candidate {
+                text: variant,
+                reading: Some(reading.clone()),
+                source: Some(CandidateSource::Rewriter),
+                description,
+            });
+        }
+        // The first entry is what the phrase has now and must stay first
+        // and selected; later duplicates of it fall away.
+        let mut seen: HashSet<String> = HashSet::new();
+        out.retain(|c| seen.insert(c.text.clone()));
+        self.settle_candidates(out)
+    }
+
+    /// Draw the phrases: the text with the focused phrase highlighted,
+    /// the caret at its start (the candidate window opens there), and the
+    /// focused phrase's candidates.
+    pub(super) fn show_phrases(&mut self) -> EngineResult {
+        let Some(focus) = self.phrase_edit.as_ref().map(|edit| edit.focus) else {
+            return EngineResult::consumed();
+        };
+        if self
+            .phrase_edit
+            .as_ref()
+            .is_some_and(|edit| edit.items[focus].candidates.is_none())
+        {
+            let list = self.phrase_candidates(focus);
+            if let Some(edit) = &mut self.phrase_edit {
+                edit.items[focus].candidates = Some(list);
+            }
+        }
+        let Some(edit) = &self.phrase_edit else {
+            return EngineResult::consumed();
+        };
+        let before = edit.text_before(focus);
+        let after: String = edit.items[focus + 1..]
+            .iter()
+            .map(|item| item.text.as_str())
+            .collect();
+        let caret = before.chars().count();
+        let mut segments: Vec<PreeditSegment> = Vec::new();
+        if !before.is_empty() {
+            segments.push(PreeditSegment::new(before, AttributeType::Underline));
+        }
+        segments.push(PreeditSegment::highlighted(edit.items[focus].text.clone()));
+        if !after.is_empty() {
+            segments.push(PreeditSegment::new(after, AttributeType::Underline));
+        }
+        let preedit = Preedit::from_segments(segments, caret);
+        let candidates = edit.items[focus].candidates.clone().unwrap_or_default();
+        let page = if candidates.total_pages() > 1 {
+            format!(
+                " ({}/{})",
+                candidates.current_page() + 1,
+                candidates.total_pages()
+            )
+        } else {
+            String::new()
+        };
+        let source = candidates
+            .selected()
+            .and_then(Candidate::source_label)
+            .map(|label| format!(" | {label}"))
+            .unwrap_or_default();
+        let aux = format!(
+            "{}[文節 {}/{}]{page} {}{source}",
+            self.mode_indicator(),
+            focus + 1,
+            edit.items.len(),
+            edit.items[focus].reading,
+        );
+        if let InputState::Conversion {
+            preedit: shown,
+            candidates: listed,
+            ..
+        } = &mut self.state
+        {
+            *shown = preedit.clone();
+            *listed = candidates.clone();
+        }
+        EngineResult::consumed()
+            .with_action(EngineAction::UpdatePreedit(preedit))
+            .with_action(EngineAction::ShowCandidates(candidates))
+            .with_action(EngineAction::UpdateAuxText(aux))
+    }
+
+    /// Step through the focused phrase's candidates.
+    fn step_phrase(&mut self, op: impl FnOnce(&mut CandidateList) -> bool) -> EngineResult {
+        if let Some(edit) = &mut self.phrase_edit {
+            let item = &mut edit.items[edit.focus];
+            if let Some(candidates) = &mut item.candidates {
+                op(candidates);
+                if let Some(text) = candidates.selected_text() {
+                    item.text = text.to_string();
+                }
+            }
+        }
+        self.show_phrases()
+    }
+
+    /// 無変換 on the focused phrase: ひらがな → カタカナ → the English
+    /// word → ひらがな, a spelling that is none of them going to ひらがな
+    /// (see `switch_kana_type`).
+    pub(super) fn switch_phrase_kana(&mut self) -> EngineResult {
+        let focused = self.phrase_edit.as_ref().map(|edit| {
+            let item = &edit.items[edit.focus];
+            (item.reading.clone(), item.text.clone())
+        });
+        let next = focused.map(|(reading, text)| self.next_written_form(&reading, &text));
+        if let (Some(edit), Some(text)) = (&mut self.phrase_edit, next) {
+            let item = &mut edit.items[edit.focus];
+            if let Some(candidates) = &mut item.candidates {
+                let index = match candidates.candidates().iter().position(|c| c.text == text) {
+                    Some(index) => index,
+                    None => {
+                        let mut candidate =
+                            Candidate::with_reading(text.clone(), item.reading.clone());
+                        candidate.source = Some(CandidateSource::Fallback);
+                        candidates.push(candidate);
+                        candidates.len() - 1
+                    }
+                };
+                candidates.set_cursor(index);
+            }
+            item.text = text;
+        }
+        self.show_phrases()
+    }
+
+    /// Move the end of the focused phrase by one kana: `grow` takes the
+    /// next kana in, otherwise the last one is given up. The focused
+    /// phrase and everything after it are converted again for their new
+    /// readings.
+    fn resize_phrase(&mut self, grow: bool) -> EngineResult {
+        let Some(edit) = self.phrase_edit.take() else {
+            return EngineResult::consumed();
+        };
+        let focus = edit.focus;
+        let mut reading: Vec<char> = edit.items[focus].reading.chars().collect();
+        let mut rest: Vec<char> = edit.items[focus + 1..]
+            .iter()
+            .flat_map(|item| item.reading.chars())
+            .collect();
+        if grow {
+            if rest.is_empty() {
+                self.phrase_edit = Some(edit);
+                return self.show_phrases();
+            }
+            reading.push(rest.remove(0));
+        } else {
+            if reading.len() <= 1 {
+                self.phrase_edit = Some(edit);
+                return self.show_phrases();
+            }
+            rest.insert(0, reading.pop().unwrap_or_default());
+        }
+        let PhraseEdit {
+            mut items, base, ..
+        } = edit;
+        items.truncate(focus);
+        let before: String = items.iter().map(|item| item.text.as_str()).collect();
+        let reading: String = reading.into_iter().collect();
+        let rest: String = rest.into_iter().collect();
+        // The focused phrase: the best conversion of its new reading.
+        let lctx = self.lctx_for(&base, &before);
+        let text = self.best_for(&reading, &lctx, focus == 0, rest.is_empty());
+        items.push(PhraseItem {
+            reading,
+            text: text.clone(),
+            shown: String::new(),
+            candidates: None,
+        });
+        // What follows: converted again as a whole and cut into phrases.
+        if !rest.is_empty() {
+            let lctx = self.lctx_for(&base, &format!("{before}{text}"));
+            let converted = self.best_for(&rest, &lctx, false, true);
+            let mut following = self.phrases_of(&rest, &converted, &lctx, true, true);
+            for item in &mut following {
+                item.shown = String::new();
+            }
+            items.extend(following);
+        }
+        self.phrase_edit = Some(PhraseEdit { items, focus, base });
+        self.show_phrases()
+    }
+
+    /// The leader of the ranking for `reading` after `lctx`; the reading
+    /// itself when nothing can be ranked.
+    fn best_for(&mut self, reading: &str, lctx: &str, first: bool, last: bool) -> String {
+        if !conversion::has_kana(reading) {
+            return reading.to_string();
+        }
+        let beams = self.run_kana_kanji_conversion(reading, lctx, 1, Budget::Space);
+        self.rank(
+            reading,
+            lctx,
+            &beams,
+            Purpose::Phrase { first, last },
+            ModelRole::Main,
+            true,
+        )
+        .and_then(|ranking| ranking.list.first().map(|leader| leader.text.clone()))
+        .or_else(|| beams.into_iter().next())
+        .unwrap_or_else(|| reading.to_string())
+    }
+
+    /// The keys of the phrase-by-phrase conversion. `None` for a key it
+    /// leaves to the conversion's own handling.
+    pub(super) fn process_key_phrases(&mut self, key: &KeyEvent) -> Option<EngineResult> {
+        let shift = key.modifiers.shift_key;
+        let control = key.modifiers.control_key;
+        if self.phrase_edit.is_none() {
+            // Not taken apart yet: the arrows do it. Without the lattice
+            // data (or where there is nothing to take apart) they do what
+            // they did before: drop back to the reading.
+            if control || !matches!(self.state, InputState::Conversion { .. }) {
+                return None;
+            }
+            let entered = match key.keysym {
+                Keysym::RIGHT => self.start_phrases(Enter::First),
+                Keysym::LEFT => self.start_phrases(Enter::Last),
+                _ => return None,
+            }?;
+            return Some(match key.keysym {
+                // Shift+arrow resizes right away.
+                Keysym::RIGHT if shift => self.resize_phrase(true),
+                Keysym::LEFT if shift => self.resize_phrase(false),
+                _ => entered,
+            });
+        }
+        let count = self.phrase_edit.as_ref().map_or(0, |edit| edit.items.len());
+        let focus_to = |engine: &mut Self, to: usize| {
+            if let Some(edit) = &mut engine.phrase_edit {
+                edit.focus = to.min(count.saturating_sub(1));
+            }
+            engine.show_phrases()
+        };
+        let focus = self.phrase_edit.as_ref().map_or(0, |edit| edit.focus);
+        let result = match key.keysym {
+            Keysym::RIGHT if shift => self.resize_phrase(true),
+            Keysym::LEFT if shift => self.resize_phrase(false),
+            Keysym::RIGHT => focus_to(self, focus + 1),
+            Keysym::LEFT => focus_to(self, focus.saturating_sub(1)),
+            Keysym::HOME => focus_to(self, 0),
+            Keysym::END => focus_to(self, count),
+            Keysym::KEY_F | Keysym::KEY_F_UPPER if control => focus_to(self, focus + 1),
+            Keysym::KEY_B | Keysym::KEY_B_UPPER if control => {
+                focus_to(self, focus.saturating_sub(1))
+            }
+            Keysym::KEY_A | Keysym::KEY_A_UPPER if control => focus_to(self, 0),
+            Keysym::KEY_E | Keysym::KEY_E_UPPER if control => focus_to(self, count),
+            Keysym::ISO_LEFT_TAB | Keysym::UP => self.step_phrase(CandidateList::move_prev),
+            Keysym::TAB | Keysym::SPACE if shift => self.step_phrase(CandidateList::move_prev),
+            Keysym::SPACE | Keysym::DOWN | Keysym::TAB => {
+                self.step_phrase(CandidateList::move_next)
+            }
+            Keysym::KEY_N | Keysym::KEY_N_UPPER if control => {
+                self.step_phrase(CandidateList::move_next)
+            }
+            Keysym::KEY_P | Keysym::KEY_P_UPPER if control => {
+                self.step_phrase(CandidateList::move_prev)
+            }
+            Keysym::PAGE_DOWN => self.step_phrase(CandidateList::next_page),
+            Keysym::PAGE_UP => self.step_phrase(CandidateList::prev_page),
+            // Ctrl+Backspace / Ctrl+Delete: forget what was learned for
+            // the focused phrase's words.
+            Keysym::DELETE | Keysym::BACKSPACE if control => self.forget_phrase(),
+            // Enter, Esc, Backspace (and their Ctrl+M, Ctrl+H twins), a
+            // printable key: the conversion's own handling, which commits
+            // or cancels the whole thing.
+            Keysym::RETURN | Keysym::ESCAPE | Keysym::BACKSPACE if !control => return None,
+            Keysym::KEY_M | Keysym::KEY_M_UPPER | Keysym::KEY_H | Keysym::KEY_H_UPPER
+                if control =>
+            {
+                return None;
+            }
+            _ => {
+                if control && let Some(digit) = key.keysym.digit_value() {
+                    return Some(self.pick_phrase_candidate(digit));
+                }
+                if key.to_char().is_some() && !control {
+                    return None;
+                }
+                // Anything else would act on a list that is the focused
+                // phrase's, not the conversion's: a no-op.
+                EngineResult::consumed()
+            }
+        };
+        Some(result)
+    }
+
+    /// Forget what the learning record holds for the focused phrase as it
+    /// stands — the pick for its reading and for each of its words — and
+    /// list its candidates again without it.
+    fn forget_phrase(&mut self) -> EngineResult {
+        let Some((at, reading, text)) = self.phrase_edit.as_ref().map(|edit| {
+            let item = &edit.items[edit.focus];
+            (edit.focus, item.reading.clone(), item.text.clone())
+        }) else {
+            return EngineResult::consumed();
+        };
+        let mut forgotten = self
+            .learning
+            .as_mut()
+            .is_some_and(|cache| cache.remove_suggestion(&reading, &text));
+        if let Some(lattice) = self.lattice(&reading)
+            && let Some(path) = lattice.price(&text, Edge::Open, Edge::Open)
+        {
+            forgotten |= self.forget_words(&lattice, &path);
+        }
+        if forgotten && let Some(edit) = &mut self.phrase_edit {
+            edit.items[at].candidates = None;
+        }
+        self.show_phrases()
+    }
+
+    /// Ctrl+digit, or a click on the candidate window: pick the numbered
+    /// candidate of the page for the focused phrase. Nothing is committed.
+    pub(super) fn pick_phrase_candidate(&mut self, digit: usize) -> EngineResult {
+        self.step_phrase(|candidates| candidates.select_on_page(digit).is_some())
+    }
+
+    /// What committing the phrases teaches: for every phrase the user
+    /// changed, the words they chose.
+    pub(super) fn learn_phrases(&mut self, edit: &PhraseEdit) {
+        if self.learning.is_none() {
+            return;
+        }
+        let mut before = String::new();
+        for (at, item) in edit.items.iter().enumerate() {
+            let lctx = self.lctx_for(&edit.base, &before);
+            before.push_str(&item.text);
+            if item.text == item.shown || !conversion::has_kana(&item.reading) {
+                continue;
+            }
+            let last = at + 1 == edit.items.len();
+            let right = if last { Edge::Closed } else { Edge::Open };
+            let left = if at == 0 {
+                self.left_edge(&lctx)
+            } else {
+                Edge::Closed
+            };
+            let after_number = lctx.chars().next_back().is_some_and(|c| c.is_ascii_digit());
+            let Some(lattice) = self.lattice_with(&item.reading, true, after_number) else {
+                continue;
+            };
+            let word = word_before(&lctx);
+            match lattice.price(&item.text, left, right) {
+                Some(chosen) if Self::is_real(&chosen) => {
+                    // Against what the conversion had put there; for a
+                    // phrase the user cut themselves, every word counts.
+                    let shown = lattice
+                        .price(&item.shown, left, right)
+                        .filter(|_| !item.shown.is_empty())
+                        .unwrap_or(Path {
+                            cost: 0,
+                            nodes: Vec::new(),
+                        });
+                    self.learn_difference(&lattice, &shown, &chosen, &word);
+                }
+                // Not words (a symbol, an emoji, a spelling of the
+                // user's own): remembered for the phrase's reading as it
+                // stands.
+                _ => {
+                    let particle_free = lattice.nbest(left, right, 1).first().is_some_and(|path| {
+                        path.nodes
+                            .iter()
+                            .all(|n| lattice.data.flags(n.lid) & pos::FUNCTION == 0)
+                    });
+                    if particle_free {
+                        self.learn_word(&item.reading, &item.text, &word, None, false);
+                    }
+                }
+            }
+        }
+    }
+
+    /// Whether a path is made of words (no long made-up stretch).
+    fn is_real(path: &Path) -> bool {
+        path.nodes
+            .iter()
+            .all(|n| n.origin != Origin::Guess || n.end - n.start <= 8)
+    }
+}
diff --git a/karukan-im/core/src/core/engine/prefer.rs b/karukan-im/core/src/core/engine/prefer.rs
new file mode 100644
index 0000000..a78ef78
--- /dev/null
+++ b/karukan-im/core/src/core/engine/prefer.rs
@@ -0,0 +1,1800 @@
+//! What the user prefers, judged in context.
+//!
+//! Learning records what was chosen for a reading, never where: さい → 再
+//! says nothing about 「18さい」. Putting the learned surface first no
+//! matter what makes it wrong exactly where the text around it decides
+//! the word, and leaving it out of live conversion makes it useless while
+//! typing. Here the model is asked to judge: its log-probability for the
+//! learned surface and for its own answer, once with the text on the left
+//! and once without. Learning is the preference *without* context, so it
+//! wins unless the context itself argues against it — unless the model's
+//! margin for its own answer grows by more than a threshold once the
+//! context is there (18|さい: 再 loses 3 nats to 才; 今日は|みみ: ミミ loses
+//! nothing).
+//!
+//! The same judgement puts a learned word inside a sentence
+//! (耳が好きです → ミミが好きです) when the sentence's word lines up with
+//! the reading, stands on its own, and is one of the dictionary's
+//! spellings for it. After a number, the user dictionaries' counter
+//! entries (`〈数〉さい` → 歳) are preferred over the model's 才.
+//!
+//! Live conversion and Space both go through here, so what is shown while
+//! typing is what Space puts first.
+
+use std::collections::HashMap;
+
+use super::*;
+
+/// Largest growth of the model's margin against a learned surface that
+/// still counts as "the context does not object": for a whole reading,
+/// and for one word inside a sentence (where a name in katakana is
+/// always a little less expected than a common noun).
+const CONTEXT_SHIFT_MAX: f32 = 2.0;
+const SENTENCE_SHIFT_MAX: f32 = 3.0;
+/// Whatever the growth, a learned surface this far behind the model's own
+/// answer in context is not what was meant. (A persona that pushes the
+/// model towards kanji widens the margin even without context, which
+/// makes the growth alone look small.)
+const CONTEXT_GAP_MAX: f32 = 5.5;
+/// How far the learned spelling of a word the model left in hiragana may
+/// fall behind the model's sentence (くだ再ね for くださいね is far beyond it).
+const KANA_GAP_MAX: f32 = 4.0;
+/// A beam or a respelling of one word this far behind the model's best
+/// sentence is not offered at all.
+pub(super) const SWAP_GAP_MAX: f32 = 7.0;
+/// Learned surfaces judged per reading.
+const MAX_LEARNED_JUDGED: usize = 3;
+/// Learned words tried, and replaced, inside one sentence.
+const MAX_WORDS_TRIED: usize = 4;
+const MAX_WORDS_REPLACED: usize = 2;
+/// Reading length of a learned word looked for inside a sentence.
+const MIN_INNER_WORD_CHARS: usize = 2;
+const MAX_INNER_WORD_CHARS: usize = 12;
+/// Reading chars one kanji may stand for when aligning (承る = うけたまわ).
+const MAX_KANJI_READING_CHARS: usize = 8;
+/// Word alternatives (`word_alternatives`): reading length of a word,
+/// spellings taken per word and dictionary, and sentences offered in all.
+const MAX_ALTERNATIVE_WORD_CHARS: usize = 8;
+const ALTERNATIVES_PER_WORD: usize = 24;
+const MAX_ALTERNATIVES: usize = 48;
+/// A respelling of a word the model itself wrote as a word (花に → 鼻に)
+/// is a real homophone: kept much further down than a beam or a guess at
+/// a word in a run of hiragana (`SWAP_GAP_MAX`).
+pub(super) const WORD_GAP_MAX: f32 = 14.0;
+/// Word frequency (`order_by_model`): the dictionary cost a word is given
+/// at most, the cost of the bare kana when the dictionary has no entry
+/// for it, and the lead a more common word needs over the model's answer.
+pub(super) const MAX_WORD_COST: f32 = 9000.0;
+pub(super) const KANA_WORD_COST: f32 = 6000.0;
+pub(super) const PRIOR_MARGIN: f32 = 0.1;
+/// What the unconverted kana loses (nats) when a kanji word is the
+/// commoner spelling of a bare reading.
+pub(super) const KANA_BIAS: f32 = 3.5;
+/// A kanji word counts as the commoner spelling up to this much above the
+/// kana's own cost: わたし (0) and 私 (263) are as good as tied.
+pub(super) const NEAR_TIE_COST: f32 = 300.0;
+/// Common kanji spellings (`common_kanji`). A word the model left in
+/// hiragana gives way to a kanji spelling when the frequency data has
+/// that spelling as a frequent word about as common as the kana (いろんな
+/// 1603, 色んな 1817), the word is long enough to be no particle or
+/// formal noun (もの, こと, ため), the model does not mind the kanji for
+/// the bare word, and the sentence does not fall this far behind. For the
+/// very commonest words (私 263) the frequency data alone is trusted, and
+/// further (わたしは学生です is 3.5 ahead of 私は学生です).
+const MIN_COMMON_WORD_CHARS: usize = 3;
+const COMMON_WORD_COST: f32 = 2500.0;
+const BARE_KANJI_GAP: f32 = 0.75;
+const COMMON_KANJI_MARGIN: f32 = 2.5;
+const TOP_WORD_COST: f32 = 500.0;
+const TOP_KANJI_MARGIN: f32 = 4.0;
+/// Dictionary scores from here up are ranks, not frequency costs.
+pub(super) const UNKNOWN_WORD_COST: f32 = 20000.0;
+/// こそあど words and the question words written like them. Their kanji
+/// (何処, 其れ, 此の, 何故) are in the frequency data as if they were as
+/// common as the kana, which they are not: the kana stays unless chosen.
+const KOSOADO: &[&str] = &[
+    "これ",
+    "それ",
+    "あれ",
+    "どれ",
+    "ここ",
+    "そこ",
+    "あそこ",
+    "どこ",
+    "こちら",
+    "そちら",
+    "あちら",
+    "どちら",
+    "こっち",
+    "そっち",
+    "あっち",
+    "どっち",
+    "この",
+    "その",
+    "あの",
+    "どの",
+    "こう",
+    "そう",
+    "ああ",
+    "どう",
+    "こんな",
+    "そんな",
+    "あんな",
+    "どんな",
+    "いつ",
+    "なぜ",
+    "どなた",
+    "いずれ",
+    "いくつ",
+    "いくら",
+    "どうして",
+    "どうも",
+    "どうぞ",
+    "これら",
+    "それら",
+    "ここら",
+    "そこら",
+    "どこか",
+    "いつか",
+    "なにか",
+    "だれか",
+    "いつも",
+    "どこも",
+];
+
+/// The system dictionary lists kana that is a function word — a particle,
+/// an auxiliary, a formal noun (から, ます, こと) — under this mark and the
+/// kana. Their homophones' costs say nothing about how the kana is used.
+pub(super) const KANA_MARK: &str = "〈仮名〉";
+/// The mark conjugated forms are listed under (see `inflections`).
+pub(super) const INFLECTION_MARK: &str = "〈活〉";
+/// A commoner homophone (`may_lead`): where the model can hardly tell two
+/// spellings apart (within `TIE_MARGIN`), a word this much cheaper in the
+/// frequency data — some fifty times as frequent — leads
+/// (返還制度が悪い → 変換精度が悪い).
+const COMMONER_COST_GAIN: f32 = 2000.0;
+const TIE_MARGIN: f32 = 1.0;
+/// Compounds (`compound_alternatives`): kanji in a run taken for two
+/// dictionary words, the dearest word tried as a part, the pairs offered
+/// per compound, and the runs and reading length looked at.
+const COMPOUND_KANJI: std::ops::RangeInclusive<usize> = 4..=6;
+const COMPOUND_PART_COST: f32 = 6500.0;
+const COMPOUND_PAIRS: usize = 6;
+const MAX_COMPOUND_RUNS: usize = 3;
+const MAX_COMPOUND_READING_CHARS: usize = 40;
+/// A kanji compound the model made up for a reading (螺旋岩) gives way to
+/// one a dictionary has under exactly that reading (螺旋丸) when the model
+/// itself keeps the dictionary's within this margin. Only for readings
+/// this long: short ones are too ambiguous for the dictionary to settle.
+pub(super) const ATTESTED_MARGIN: f32 = 3.5;
+pub(super) const MIN_ATTESTED_READING_CHARS: usize = 4;
+/// Dictionary words tried in place of an English answer (`japanese_instead`).
+const MAX_JAPANESE_INSTEAD: usize = 8;
+/// How much is scored for one Space: about this many characters of
+/// alternatives in all, so a short reading gets up to `MAX_SCORED` of
+/// them and a 60-character one `MIN_SCORED`.
+pub(super) const SCORE_BUDGET_CHARS: usize = 1200;
+pub(super) const MIN_SCORED: usize = 16;
+pub(super) const MAX_SCORED: usize = 96;
+/// Characters of the user's own words that make the learned persona
+/// (`auto_persona`).
+const AUTO_PERSONA_CHARS: usize = 30;
+/// The persona's say (`persona_judge`): how many of the first answers it
+/// judges, how much it must move one towards the lead, how far ahead of
+/// the leader it must put it, and how far behind the leader that one may
+/// be without it.
+const PERSONA_JUDGED: usize = 8;
+/// Respellings of kana tried per keystroke in live conversion (`styled`).
+const MAX_STYLED: usize = 6;
+const PERSONA_GAIN: f32 = 4.0;
+const PERSONA_LEAD: f32 = 1.0;
+const PERSONA_PLAIN_MARGIN: f32 = 2.5;
+/// Another cut of the reading that holds a word the user chose before
+/// leads when the model keeps it within this of its best answer.
+pub(super) const LEARNED_RECUT_MARGIN: f32 = 4.0;
+/// A kanji spelling this much dearer than the kana is rare enough for
+/// `kanji_preference` to leave the kana alone (see `kana_usual`).
+const KANA_USUAL_COST: f32 = 1500.0;
+/// A respelling the model scores this much above its own first answer
+/// goes ahead of it.
+pub(super) const ADOPT_MARGIN: f32 = 1.0;
+/// Rounds of respelling the other words once one respelling was adopted.
+pub(super) const MAX_RESPELL_ROUNDS: usize = 2;
+/// Longest counter reading looked for at the start of a sentence.
+const MAX_COUNTER_CHARS: usize = 8;
+/// User-dictionary readings for counters after a number: `〈数〉さい`.
+pub(super) const NUMBER_MARK: &str = "〈数〉";
+/// Entries kept in the score cache before it is emptied.
+const SCORE_CACHE_CAPACITY: usize = 8192;
+
+/// Cache of model log-probabilities, keyed by the model, the reading, the
+/// left context fed to the model (persona included) and the surface.
+#[derive(Default)]
+pub(in crate::core) struct ScoreCache {
+    entries: HashMap<(ModelRole, String, String, String), f32>,
+}
+
+impl ScoreCache {
+    fn get(&self, model: ModelRole, reading: &str, lctx: &str, surface: &str) -> Option<f32> {
+        self.entries
+            .get(&(
+                model,
+                reading.to_string(),
+                lctx.to_string(),
+                surface.to_string(),
+            ))
+            .copied()
+    }
+
+    pub(in crate::core) fn insert(
+        &mut self,
+        model: ModelRole,
+        reading: &str,
+        lctx: &str,
+        surface: &str,
+        score: f32,
+    ) {
+        if self.entries.len() >= SCORE_CACHE_CAPACITY {
+            self.entries.clear();
+        }
+        self.entries.insert(
+            (
+                model,
+                reading.to_string(),
+                lctx.to_string(),
+                surface.to_string(),
+            ),
+            score,
+        );
+    }
+}
+
+/// How long the engine's own record of the text before the caret is
+/// trusted after the last key.
+const OWN_CONTEXT_TTL: std::time::Duration = std::time::Duration::from_secs(300);
+/// Characters of it kept.
+const OWN_CONTEXT_CHARS: usize = 80;
+
+/// The text the engine knows to be right before the caret because it put
+/// it there (see `InputMethodEngine::own_context`).
+#[derive(Default)]
+pub(in crate::core) struct OwnContext {
+    text: String,
+    at: Option<std::time::Instant>,
+}
+
+impl OwnContext {
+    pub(in crate::core) fn clear(&mut self) {
+        self.text.clear();
+        self.at = None;
+    }
+
+    /// The recorded text, unless it has gone stale.
+    pub(super) fn text(&self) -> &str {
+        match self.at {
+            Some(at) if at.elapsed() <= OWN_CONTEXT_TTL => &self.text,
+            _ => "",
+        }
+    }
+
+    fn push(&mut self, text: &str) {
+        if self.text().is_empty() {
+            self.text.clear();
+        }
+        // Context is the current line only, as with the editor's report.
+        match text.rsplit_once('\n') {
+            Some((_, after)) => {
+                self.text.clear();
+                self.text.push_str(after);
+            }
+            None => self.text.push_str(text),
+        }
+        self.text = keep_last_chars(&self.text, OWN_CONTEXT_CHARS);
+        self.at = Some(std::time::Instant::now());
+    }
+
+    /// Follow one key: committed text and characters let through to the
+    /// editor extend the record, Backspace shortens it, and any other key
+    /// the editor gets (Enter, arrows, Tab, a shortcut) may have moved
+    /// the caret or changed the text, so the record is dropped.
+    pub(in crate::core) fn follow(&mut self, key: &KeyEvent, result: &EngineResult) {
+        for action in &result.actions {
+            if let EngineAction::Commit(text) = action {
+                self.push(text);
+            }
+        }
+        if result.consumed || !key.is_press || key.keysym.is_modifier() {
+            return;
+        }
+        if key.keysym == Keysym::BACKSPACE && !key.modifiers.control_key {
+            self.text.pop();
+        } else if let Some(c) = key.to_char().filter(|_| key.is_printable_press()) {
+            self.push(&c.to_string());
+        } else {
+            self.clear();
+        }
+    }
+}
+
+/// One word of a sentence respelled (see `word_alternatives`).
+#[derive(Clone)]
+pub(super) struct WordAlternative {
+    /// The whole sentence with the word respelled.
+    pub text: String,
+    /// Whether the sentence had left the word in hiragana.
+    pub kana: bool,
+    /// The word's reading and its new spelling.
+    pub word: String,
+    pub surface: String,
+    /// The spelling's frequency cost when it is a frequent kanji word
+    /// about as common as the kana the sentence has (see `common_kanji`).
+    pub near_tie: Option<f32>,
+    /// How much cheaper the new spelling is than the one it replaces in
+    /// the frequency data (0 when the data does not have both).
+    pub gain: f32,
+    /// Whether the word is one that is as good as always left in kana
+    /// (ありがとう, ございます): `kanji_preference` leaves those alone.
+    pub kana_usual: bool,
+}
+
+/// A sentence with one word respelled (see `replace_aligned`).
+pub(super) struct Respelled {
+    pub text: String,
+    /// Whether the sentence had left the word in hiragana.
+    pub kana: bool,
+    /// How the sentence had spelled it.
+    pub was: String,
+}
+
+/// What a learned word inside a sentence leads to.
+#[derive(Default)]
+pub(super) struct SentenceLearning {
+    /// The sentence with the learned words the context accepts.
+    pub accepted: Option<String>,
+    /// Sentences with a learned word the context argues against: worth a
+    /// place in the list, not the first one.
+    pub alternatives: Vec<String>,
+}
+
+impl InputMethodEngine {
+    /// Brings `learned_persona` up to date with the learning record: the
+    /// words the user chose before, the most used and the latest (see
+    /// `LearningCache::persona_words`).
+    pub(super) fn refresh_persona(&mut self) {
+        if !self.config.auto_persona {
+            return;
+        }
+        let Some(cache) = &self.learning else {
+            return;
+        };
+        let revision = cache.revision();
+        if self.persona_revision == Some(revision) {
+            return;
+        }
+        self.persona_revision = Some(revision);
+        let words = cache.persona_words(AUTO_PERSONA_CHARS).join(" ");
+        self.learned_persona = karukan_engine::normalize_nfkc(&words);
+    }
+
+    /// Of `texts` (conversions of `reading` with nothing on its left, the
+    /// leader first), the one the user's own words speak for, if any.
+    ///
+    /// Read as text that came before, the learned persona tells the model
+    /// what this user writes about and how: after 出来る and 色んな, たぶん
+    /// is likelier 多分; after 銀行 and 残高, こうざ is 口座. So one choice
+    /// bears on every conversion after it, not only on its own reading.
+    /// But text that was never there also pulls at words it has nothing to
+    /// do with (黒き蝶 → 黒き調), so it does not write the sentence: it
+    /// only judges between answers the model came up with on its own, and
+    /// takes the lead from the first only for one that the persona makes
+    /// clearly likelier than the first (`PERSONA_LEAD`) and moves a long
+    /// way towards the lead (`PERSONA_GAIN`: what counts is what the
+    /// persona changes — a small move is as often chance as meaning), and
+    /// that was behind the first without it, but not far
+    /// (`PERSONA_PLAIN_MARGIN`; what the model scored above the first was
+    /// put behind it on purpose). With real text on the left the persona
+    /// has no say: that text is the better witness.
+    pub(super) fn persona_judge(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        texts: &[&str],
+        judge: ModelRole,
+    ) -> Option<String> {
+        // (Kana the other rules left as typed — これ, おはよう — is not the
+        // persona's to convert.)
+        if self.learned_persona.is_empty()
+            || !lctx.trim().is_empty()
+            || texts.len() < 2
+            || texts[0] == reading
+        {
+            return None;
+        }
+        let texts = &texts[..texts.len().min(PERSONA_JUDGED)];
+        let plain = self.model_scores_from(judge, reading, lctx, texts)?;
+        let persona = self.learned_persona.clone();
+        let with = self.model_scores_from(judge, reading, &persona, texts)?;
+        (1..texts.len())
+            .filter(|&at| {
+                let shift = (with[at] - with[0]) - (plain[at] - plain[0]);
+                shift >= PERSONA_GAIN
+                    && with[at] >= with[0] + PERSONA_LEAD
+                    && plain[at] <= plain[0]
+                    && plain[at] >= plain[0] - PERSONA_PLAIN_MARGIN
+            })
+            .max_by(|&a, &b| with[a].total_cmp(&with[b]))
+            .map(|at| texts[at].to_string())
+    }
+
+    /// The left context exactly as the model receives it (the persona is
+    /// prepended, as in `run_kana_kanji_conversion`).
+    fn scoring_lctx(&self, api_context: &str) -> String {
+        if self.config.persona.is_empty() {
+            api_context.to_string()
+        } else {
+            format!("{} {}", self.config.persona, api_context)
+        }
+    }
+
+    /// The model's log-probability of each of `surfaces` as the conversion
+    /// of `reading` after `api_context`. `None` when no model can say
+    /// (still loading, or the call failed) and the cache does not hold
+    /// them all.
+    pub(super) fn model_scores(
+        &mut self,
+        reading: &str,
+        api_context: &str,
+        surfaces: &[&str],
+    ) -> Option<Vec<f32>> {
+        self.model_scores_from(ModelRole::Main, reading, api_context, surfaces)
+    }
+
+    /// [`Self::model_scores`] from a given model. Live conversion on a
+    /// machine too slow for the main model judges its sentences with the
+    /// light one — the model that wrote them.
+    pub(super) fn model_scores_from(
+        &mut self,
+        model: ModelRole,
+        reading: &str,
+        api_context: &str,
+        surfaces: &[&str],
+    ) -> Option<Vec<f32>> {
+        let lctx = self.scoring_lctx(api_context);
+        let missing: Vec<&str> = surfaces
+            .iter()
+            .copied()
+            .filter(|s| self.score_cache.get(model, reading, &lctx, s).is_none())
+            .collect();
+        if !missing.is_empty() {
+            // A model resting after it overran its time budget (see
+            // `guard`) is not asked to judge either.
+            if self.guard.is_resting(model, std::time::Instant::now()) {
+                return None;
+            }
+            let converter = match model {
+                ModelRole::Main => self.converters.kanji.as_ref(),
+                ModelRole::Light => self.converters.light_kanji.as_ref(),
+            }?;
+            let scores = converter.score(reading, &lctx, &missing).ok()?;
+            for (surface, score) in missing.iter().zip(scores) {
+                self.score_cache
+                    .insert(model, reading, &lctx, surface, score);
+            }
+        }
+        surfaces
+            .iter()
+            .map(|s| self.score_cache.get(model, reading, &lctx, s))
+            .collect()
+    }
+
+    /// The model's single best conversion of `reading` after `api_context`.
+    fn model_best(&mut self, reading: &str, api_context: &str) -> Option<String> {
+        self.run_kana_kanji_conversion(reading, api_context, 1, Budget::Space)
+            .into_iter()
+            .next()
+    }
+
+    /// Learned surfaces for exactly `reading`, best first.
+    fn learned_surfaces(&self, reading: &str) -> Vec<String> {
+        let Some(cache) = &self.learning else {
+            return Vec::new();
+        };
+        let drop_latin = !self.config.alphabet_candidates && conversion::has_kana(reading);
+        cache
+            .preferred(reading)
+            .into_iter()
+            .map(|(surface, _)| surface)
+            .filter(|s| !(drop_latin && conversion::is_latin_only(s)))
+            .take(MAX_LEARNED_JUDGED)
+            .collect()
+    }
+
+    /// The learned surface to use for `reading` after `lctx`, if the
+    /// context does not argue against it. `model_top` is the model's best
+    /// answer with that context when the caller already has it.
+    pub(super) fn learned_pick(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        model_top: Option<&str>,
+    ) -> Option<String> {
+        // What was chosen after a number before is the choice after this
+        // one: such choices are kept apart (`learning_key`), so 18歳 never
+        // changes a bare さい, nor the other way round.
+        if ends_with_digit(lctx)
+            && let Some(surface) = self
+                .learned_surfaces(&format!("{NUMBER_MARK}{reading}"))
+                .into_iter()
+                .next()
+        {
+            return Some(surface);
+        }
+        let learned = self.learned_surfaces(reading);
+        let first = learned.first()?.clone();
+        // No text on the left: the learned choice is all there is to go by.
+        if lctx.trim().is_empty() {
+            return Some(first);
+        }
+        let Some(top) = model_top
+            .map(str::to_string)
+            .or_else(|| self.model_best(reading, lctx))
+        else {
+            return Some(first);
+        };
+        if first == top {
+            return Some(first);
+        }
+        let Some(bare_top) = self.model_best(reading, "") else {
+            return Some(first);
+        };
+        let with_ctx: Vec<&str> = std::iter::once(top.as_str())
+            .chain(learned.iter().map(String::as_str))
+            .collect();
+        let bare: Vec<&str> = std::iter::once(bare_top.as_str())
+            .chain(learned.iter().map(String::as_str))
+            .collect();
+        let (Some(with_ctx), Some(bare)) = (
+            self.model_scores(reading, lctx, &with_ctx),
+            self.model_scores(reading, "", &bare),
+        ) else {
+            return Some(first);
+        };
+        learned
+            .iter()
+            .enumerate()
+            .find(|(i, surface)| {
+                let gap = with_ctx[0] - with_ctx[i + 1];
+                let shift = gap - (bare[0] - bare[i + 1]);
+                **surface == top || (shift <= CONTEXT_SHIFT_MAX && gap <= CONTEXT_GAP_MAX)
+            })
+            .map(|(_, surface)| surface.clone())
+    }
+
+    /// After a number, the user dictionaries' counter for `reading`
+    /// (`〈数〉さい` → 歳). Several entries (かい → 回, 階) are left to the
+    /// model to choose between.
+    pub(super) fn counter_pick(&mut self, reading: &str, lctx: &str) -> Option<String> {
+        if !ends_with_digit(lctx) {
+            return None;
+        }
+        let surfaces: Vec<String> = self
+            .dicts
+            .user
+            .as_ref()?
+            .exact_match_search(&format!("{NUMBER_MARK}{reading}"))?
+            .candidates
+            .iter()
+            .map(|c| c.surface.clone())
+            .collect();
+        let first = surfaces.first()?.clone();
+        if surfaces.len() == 1 {
+            return Some(first);
+        }
+        let refs: Vec<&str> = surfaces.iter().map(String::as_str).collect();
+        let Some(scores) = self.model_scores(reading, lctx, &refs) else {
+            return Some(first);
+        };
+        scores
+            .iter()
+            .enumerate()
+            .max_by(|a, b| a.1.total_cmp(b.1))
+            .map(|(i, _)| surfaces[i].clone())
+    }
+
+    /// The surface to put first for the whole of `reading` after `lctx`:
+    /// what was learned, when the context allows it, else a counter after
+    /// a number. `use_learning` is off for the learning-free conversion.
+    pub(super) fn preferred_surface(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        model_top: Option<&str>,
+        use_learning: bool,
+    ) -> Option<(String, CandidateSource)> {
+        if use_learning && let Some(surface) = self.learned_pick(reading, lctx, model_top) {
+            return Some((surface, CandidateSource::Learning));
+        }
+        self.counter_pick(reading, lctx)
+            .map(|surface| (surface, CandidateSource::UserDictionary))
+    }
+
+    /// A choice teaches the word, not only the phrase: when what was
+    /// picked for `reading` is the model's own sentence with one word
+    /// spelled another way (いろんな単語 → 色んな単語), that word is learned
+    /// too (いろんな → 色んな), and serves in every other sentence —
+    /// judged there by the context, like all learning.
+    pub(super) fn learn_word_choice(&mut self, reading: &str, chosen: &str) {
+        if self.learning.is_none() || conversion::is_character_query(reading) {
+            return;
+        }
+        let (prefix, span, lctx) = self.span_parts(reading);
+        let Some(chosen) = chosen.strip_prefix(prefix.as_str()) else {
+            return;
+        };
+        let Some(model) = self.model_best(&span, &lctx) else {
+            return;
+        };
+        // Another spelling of a word was put first unasked and the model's
+        // own was picked: that is the choice for the word.
+        let (_, respelled) = self.unasked_pick(&span, &lctx, model.clone(), ModelRole::Main);
+        if let Some(cache) = &mut self.learning {
+            for (word, surface) in respelled {
+                if chosen.contains(word.as_str()) && !chosen.contains(surface.as_str()) {
+                    cache.record_chosen(&word, &word);
+                }
+            }
+        }
+        if model == chosen {
+            return;
+        }
+        let picked = self
+            .word_alternatives(&span, &model, false)
+            .into_iter()
+            .find(|alternative| alternative.text == chosen);
+        if let (Some(picked), Some(cache)) = (&picked, &mut self.learning) {
+            cache.record_chosen(&picked.word, &picked.surface);
+        }
+        // Another cut of the reading was picked (ここで履物を脱ぐ): its
+        // words are the choice, each for its own reading.
+        if picked.is_none()
+            && let Some(recut) = self
+                .lattice_alternatives(&span, &model, true)
+                .into_iter()
+                .find(|recut| recut.text == chosen)
+            && let Some(cache) = &mut self.learning
+        {
+            for (word, surface) in &recut.words {
+                cache.record_chosen(word, surface);
+            }
+        }
+    }
+
+    /// Live conversion's text for one chunk: `model` (the model's
+    /// conversion of `reading` after `lctx`) unless something is preferred
+    /// — for the whole chunk, or for a learned word inside it.
+    pub(super) fn apply_preferences(&mut self, reading: &str, lctx: &str, model: String) -> String {
+        if conversion::is_character_query(reading) {
+            return model;
+        }
+        // With the lattice data: what Space would put first, from the
+        // same ranking (see `rank`).
+        if let Some(ranked) = self.live_ranked(reading, lctx, &model) {
+            return ranked;
+        }
+        if let Some((surface, _)) = self.preferred_surface(reading, lctx, Some(&model), true) {
+            return surface;
+        }
+        // A bare word: the commoner dictionary word may lead, exactly as
+        // Space will have it (ぼく → 僕, わたし → 私).
+        if let Some(word) = self.bare_word_pick(reading, lctx, &model) {
+            return word;
+        }
+        // Judging a word inside a sentence is one more model pass per
+        // keystroke: where live conversion has fallen back to the light
+        // model for speed, the light model judges too.
+        let judge =
+            if self.metrics.adaptive_use_light_model && self.converters.light_kanji.is_some() {
+                ModelRole::Light
+            } else {
+                ModelRole::Main
+            };
+        let sentence = self
+            .respell_sentence(reading, lctx, &model, true, judge)
+            .accepted
+            .unwrap_or(model);
+        let sentence = self.unasked_pick(reading, lctx, sentence, judge).0;
+        self.styled(reading, lctx, sentence, judge)
+    }
+
+    /// `sentence` with a word it left in kana written in kanji, where
+    /// `kanji_preference` or the learned persona asks for it — what Space
+    /// would put first, so that live conversion shows the same. Only the
+    /// respellings of kana are tried here: scoring every homophone on
+    /// every keystroke would cost too much.
+    fn styled(&mut self, reading: &str, lctx: &str, sentence: String, judge: ModelRole) -> String {
+        let margin = self.config.kanji_preference;
+        if (margin <= 0.0 && self.learned_persona.is_empty())
+            || conversion::is_character_query(reading)
+        {
+            return sentence;
+        }
+        let mut current = sentence;
+        for _ in 0..MAX_RESPELL_ROUNDS {
+            let options: Vec<String> = self
+                .word_alternatives(reading, &current, true)
+                .into_iter()
+                .filter(|alternative| {
+                    alternative.kana
+                        && !alternative.kana_usual
+                        && kanji_count(&alternative.surface) > 0
+                })
+                .map(|alternative| alternative.text)
+                .take(MAX_STYLED)
+                .collect();
+            if options.is_empty() {
+                break;
+            }
+            let texts: Vec<&str> = std::iter::once(current.as_str())
+                .chain(options.iter().map(String::as_str))
+                .collect();
+            let Some(scores) = self.model_scores_from(judge, reading, lctx, &texts) else {
+                break;
+            };
+            let preferred = (1..texts.len())
+                .filter(|&at| margin > 0.0 && scores[at] >= scores[0] - margin)
+                .max_by(|&a, &b| scores[a].total_cmp(&scores[b]))
+                .map(|at| texts[at].to_string());
+            let Some(next) = preferred.or_else(|| self.persona_judge(reading, lctx, &texts, judge))
+            else {
+                break;
+            };
+            current = next;
+        }
+        current
+    }
+
+    /// What to show for a kana `reading` the model answered in English
+    /// (あっぷでーと → Update) when `alphabet_candidates` is off: the
+    /// katakana, the kana as typed, or a dictionary word for exactly this
+    /// reading — whichever the model finds likeliest. The kana as typed
+    /// when no model can say.
+    pub(super) fn japanese_instead(&mut self, reading: &str, lctx: &str) -> String {
+        let mut options = vec![
+            karukan_engine::hiragana_to_katakana(reading),
+            reading.to_string(),
+        ];
+        for dict in [self.dicts.user.as_deref(), self.dicts.system.as_deref()]
+            .into_iter()
+            .flatten()
+        {
+            if let Some(found) = dict.exact_match_search(reading) {
+                for candidate in found.candidates.iter().take(MAX_JAPANESE_INSTEAD) {
+                    let surface = &candidate.surface;
+                    if !conversion::is_unwanted_latin(reading, surface)
+                        && surface.chars().any(char::is_alphanumeric)
+                        && !options.contains(surface)
+                    {
+                        options.push(surface.clone());
+                    }
+                }
+            }
+        }
+        let texts: Vec<&str> = options.iter().map(String::as_str).collect();
+        let Some(scores) = self.model_scores(reading, lctx, &texts) else {
+            return reading.to_string();
+        };
+        let best = scores
+            .iter()
+            .enumerate()
+            .max_by(|a, b| a.1.total_cmp(b.1))
+            .map_or(1, |(at, _)| at);
+        options.swap_remove(best)
+    }
+
+    /// The system-dictionary word that should lead for a reading that is
+    /// one word with nothing on its left, when it beats `model` (see
+    /// `order_by_model`).
+    fn bare_word_pick(&mut self, reading: &str, lctx: &str, model: &str) -> Option<String> {
+        if !lctx.trim().is_empty() || self.config.word_prior <= 0.0 {
+            return None;
+        }
+        let drop_latin = !self.config.alphabet_candidates && conversion::has_kana(reading);
+        let exact: Vec<AnnotatedCandidate> = self
+            .dicts
+            .system
+            .as_ref()?
+            .exact_match_search(reading)?
+            .candidates
+            .iter()
+            .filter(|c| {
+                c.surface.chars().any(char::is_alphanumeric)
+                    && !(drop_latin && conversion::is_latin_only(&c.surface))
+            })
+            .map(|c| AnnotatedCandidate::new(c.surface.clone(), CandidateSource::Dictionary))
+            .collect();
+        let (ordered, ahead) = self.order_by_model(reading, lctx, exact, Some(model));
+        ahead
+            .then(|| ordered.into_iter().next().map(|c| c.text))
+            .flatten()
+    }
+
+    /// `sentence` (the model's conversion of `reading` after `lctx`) with
+    /// what is preferred inside it: a counter right after a number, then
+    /// learned words.
+    pub(super) fn respell_sentence(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        sentence: &str,
+        use_learning: bool,
+        judge: ModelRole,
+    ) -> SentenceLearning {
+        let counted = self.counter_in_sentence(reading, lctx, sentence);
+        let base = counted.as_deref().unwrap_or(sentence);
+        let mut result = if use_learning {
+            self.learned_in_sentence(reading, lctx, base, judge)
+        } else {
+            SentenceLearning::default()
+        };
+        if result.accepted.is_none() {
+            result.accepted = counted;
+        }
+        result
+    }
+
+    /// After a number, a counter that opens a longer reading
+    /// (18|さいのとき): the model's 才の時 becomes 歳の時. Only counters
+    /// with a single spelling, and only where the sentence's first word
+    /// is certain to be that counter (see `replace_aligned`).
+    fn counter_in_sentence(&self, reading: &str, lctx: &str, sentence: &str) -> Option<String> {
+        if !ends_with_digit(lctx) {
+            return None;
+        }
+        let user = self.dicts.user.as_ref()?;
+        let r: Vec<char> = reading.chars().collect();
+        for len in (1..r.len().min(MAX_COUNTER_CHARS + 1)).rev() {
+            let word: String = r[..len].iter().collect();
+            let Some(found) = user.exact_match_search(&format!("{NUMBER_MARK}{word}")) else {
+                continue;
+            };
+            let [counter] = found.candidates else {
+                continue;
+            };
+            if sentence.starts_with(counter.surface.as_str()) {
+                return None;
+            }
+            if let Some(respelled) =
+                self.replace_aligned(&r, 0..len, &counter.surface, sentence, true)
+            {
+                return Some(respelled.text);
+            }
+        }
+        None
+    }
+
+    /// Learned words inside `sentence`, the model's conversion of
+    /// `reading` after `lctx`. A word is replaced only when it is certain
+    /// which part of the sentence it is: the sentence spells it with one
+    /// of the dictionary's surfaces for that reading (or in katakana), the
+    /// text on both sides lines up with the rest of the reading, and the
+    /// word does not run on into a neighbour of the same script (最 in 最高
+    /// is not さい on its own). The `judge` model then decides as for a
+    /// whole reading.
+    fn learned_in_sentence(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        sentence: &str,
+        judge: ModelRole,
+    ) -> SentenceLearning {
+        let mut result = SentenceLearning::default();
+        let r: Vec<char> = reading.chars().collect();
+        if self.learning.is_none() || r.len() <= MIN_INNER_WORD_CHARS {
+            return result;
+        }
+
+        // Learned words whose reading occurs in the reading, strongest first.
+        let mut words: Vec<(usize, usize, String, f64)> = Vec::new();
+        if let Some(cache) = &self.learning {
+            for start in 0..r.len() {
+                let longest = MAX_INNER_WORD_CHARS.min(r.len() - start);
+                for len in MIN_INNER_WORD_CHARS..=longest {
+                    if len == r.len() {
+                        continue;
+                    }
+                    let word: String = r[start..start + len].iter().collect();
+                    if let Some((surface, score)) = cache.preferred(&word).into_iter().next() {
+                        words.push((start, len, surface, score));
+                    }
+                }
+            }
+        }
+        words.sort_by(|a, b| b.3.total_cmp(&a.3));
+        words.truncate(MAX_WORDS_TRIED);
+
+        let mut current = sentence.to_string();
+        let mut replaced = 0;
+        for (start, len, learned, _) in words {
+            if replaced >= MAX_WORDS_REPLACED {
+                break;
+            }
+            let word: String = r[start..start + len].iter().collect();
+            let Some(Respelled {
+                text: candidate,
+                kana,
+                ..
+            }) = self.replace_aligned(&r, start..start + len, &learned, &current, true)
+            else {
+                continue;
+            };
+            // A word the model left in hiragana (わたしは) has no rival
+            // spelling in the sentence: writing it the learned way (私は) is
+            // a matter of notation, judged by how far it falls behind alone.
+            if kana {
+                match self.model_scores_from(
+                    judge,
+                    reading,
+                    lctx,
+                    &[current.as_str(), candidate.as_str()],
+                ) {
+                    Some(scores) if scores[0] - scores[1] <= KANA_GAP_MAX => {
+                        current = candidate;
+                        replaced += 1;
+                    }
+                    _ => result.alternatives.push(candidate),
+                }
+                continue;
+            }
+            // Learning that only repeats the model's own default tells
+            // nothing the model did not weigh when it chose otherwise here.
+            let Some(bare_top) = self.model_best(&word, "") else {
+                result.alternatives.push(candidate);
+                continue;
+            };
+            if bare_top == learned {
+                continue;
+            }
+            let (Some(with_ctx), Some(bare)) = (
+                self.model_scores_from(
+                    judge,
+                    reading,
+                    lctx,
+                    &[current.as_str(), candidate.as_str()],
+                ),
+                self.model_scores_from(judge, &word, "", &[bare_top.as_str(), learned.as_str()]),
+            ) else {
+                result.alternatives.push(candidate);
+                continue;
+            };
+            let gap = with_ctx[0] - with_ctx[1];
+            let shift = gap - (bare[0] - bare[1]);
+            if shift <= SENTENCE_SHIFT_MAX && gap <= CONTEXT_GAP_MAX {
+                current = candidate;
+                replaced += 1;
+            } else {
+                result.alternatives.push(candidate);
+            }
+        }
+        if current != sentence {
+            result.accepted = Some(current);
+        }
+        result
+    }
+
+    /// Every sentence that respells one word of `sentence` (the model's
+    /// conversion of `reading`) the way a dictionary spells it. The
+    /// reading is gone through word by word — the longest dictionary word
+    /// at each position that can be located in the sentence for certain
+    /// (see `replace_aligned`) — and each word gets all its dictionary
+    /// spellings: はなに offers 鼻に, 華に, 洟に next to 花に. The second
+    /// field tells whether the sentence had left the word in hiragana.
+    /// The words share one budget, taken in turns, so a long sentence
+    /// still gets every word's first spellings. The model then ranks the
+    /// lot (`rank_by_model`).
+    pub(super) fn word_alternatives(
+        &self,
+        reading: &str,
+        sentence: &str,
+        skip_latin: bool,
+    ) -> Vec<WordAlternative> {
+        let r: Vec<char> = reading.chars().collect();
+        let mut words: Vec<Vec<WordAlternative>> = Vec::new();
+        let mut start = 0;
+        while start < r.len() {
+            let longest = MAX_ALTERNATIVE_WORD_CHARS.min(r.len() - start);
+            let mut advance = 1;
+            // Once a longer stretch of kana has been taken for a word, the
+            // shorter ones are only tried as conjugated forms.
+            let mut forms_only = false;
+            for len in (MIN_INNER_WORD_CHARS..=longest).rev() {
+                if len == r.len() {
+                    continue;
+                }
+                let word: String = r[start..start + len].iter().collect();
+                let mut surfaces: Vec<String> = Vec::new();
+                let dicts = if forms_only {
+                    [None, None]
+                } else {
+                    [self.dicts.user.as_deref(), self.dicts.system.as_deref()]
+                };
+                for dict in dicts.into_iter().flatten() {
+                    if let Some(found) = dict.exact_match_search(&word) {
+                        surfaces.extend(
+                            found
+                                .candidates
+                                .iter()
+                                .map(|c| c.surface.clone())
+                                .filter(|s| {
+                                    swap::is_word(s)
+                                        && !(skip_latin && conversion::is_latin_only(s))
+                                })
+                                .take(ALTERNATIVES_PER_WORD),
+                        );
+                    }
+                }
+                // Before more of the reading, the stretch may be a
+                // conjugated form (はなせ|ない).
+                if start + len < r.len() {
+                    for form in self.inflections(&word) {
+                        if !surfaces.contains(&form) {
+                            surfaces.push(form);
+                        }
+                    }
+                }
+                let mut texts: Vec<WordAlternative> = Vec::new();
+                for surface in surfaces {
+                    let Some(Respelled { text, kana, was }) =
+                        self.replace_aligned(&r, start..start + len, &surface, sentence, false)
+                    else {
+                        continue;
+                    };
+                    if texts.iter().any(|t| t.text == text) {
+                        continue;
+                    }
+                    // Proof of a word boundary is asked only where the
+                    // spelling may lead unasked.
+                    let near_tie =
+                        self.near_tie_cost(&word, &surface)
+                            .filter(|_| kana)
+                            .filter(|_| {
+                                self.replace_aligned(
+                                    &r,
+                                    start..start + len,
+                                    &surface,
+                                    sentence,
+                                    true,
+                                )
+                                .is_some_and(|strict| strict.text == text)
+                            });
+                    // A commoner homophone is one kanji word for another (返還 →
+                    // 変換): kana and katakana are notation, not homophones.
+                    let gain = match (self.word_cost(&word, &was), self.word_cost(&word, &surface))
+                    {
+                        (Some(old), Some(new))
+                            if kanji_count(&was) > 0 && kanji_count(&surface) > 0 =>
+                        {
+                            old - new
+                        }
+                        _ => 0.0,
+                    };
+                    let kana_usual = kana && self.kana_usual(&word, &surface);
+                    texts.push(WordAlternative {
+                        text,
+                        kana,
+                        word: word.clone(),
+                        surface,
+                        near_tie,
+                        gain,
+                        kana_usual,
+                    });
+                }
+                // The longest word here: shorter ones are parts of it.
+                // The search goes on behind it only when it is a word for
+                // certain. Kana that merely happens to read like one (は|で
+                // of それはできない as 派手) must not hide the word that
+                // begins inside it (できない).
+                if !texts.is_empty() {
+                    // Kana does not say which word it is: かいた may be the
+                    // place 頴田, and it may be 書い|た. The verb is looked
+                    // for inside it all the same.
+                    if texts.iter().all(|found| found.kana) && !forms_only {
+                        forms_only = true;
+                        // Kana that begins with a particle is likelier the
+                        // particle and another word (相談に|のった, not the
+                        // name にの): the word behind it is looked for too.
+                        let certain = !r[start..start + 1].iter().any(|c| PARTICLES.contains(c))
+                            && texts.iter().any(|found| {
+                                self.replace_aligned(
+                                    &r,
+                                    start..start + len,
+                                    &found.surface,
+                                    sentence,
+                                    true,
+                                )
+                                .is_some()
+                            });
+                        words.push(texts);
+                        if certain {
+                            advance = len;
+                        }
+                        continue;
+                    }
+                    if forms_only {
+                        words.push(texts);
+                        break;
+                    }
+                    let certain = texts.iter().any(|found| {
+                        !found.kana
+                            || self
+                                .replace_aligned(
+                                    &r,
+                                    start..start + len,
+                                    &found.surface,
+                                    sentence,
+                                    true,
+                                )
+                                .is_some()
+                    });
+                    words.push(texts);
+                    if certain {
+                        advance = len;
+                    }
+                    break;
+                }
+            }
+            start += advance;
+        }
+        words.extend(self.compound_alternatives(&r, sentence));
+        // A sentence reached both ways (the pair is itself a dictionary
+        // word) keeps what the pair knows about it.
+        let mut gains: HashMap<&str, f32> = HashMap::new();
+        for alternative in words.iter().flatten() {
+            let gain = gains.entry(alternative.text.as_str()).or_insert(0.0);
+            *gain = gain.max(alternative.gain);
+        }
+        let gains: HashMap<String, f32> = gains
+            .into_iter()
+            .map(|(text, gain)| (text.to_string(), gain))
+            .collect();
+        // In turns: every word's first spelling, then every word's second…
+        let mut out: Vec<WordAlternative> = Vec::new();
+        let longest = words.iter().map(Vec::len).max().unwrap_or(0);
+        for rank in 0..longest {
+            for word in &words {
+                if let Some(text) = word.get(rank)
+                    && !out.iter().any(|t| t.text == text.text)
+                {
+                    let mut alternative = text.clone();
+                    alternative.gain = gains.get(&text.text).copied().unwrap_or(text.gain);
+                    out.push(alternative);
+                    if out.len() >= MAX_ALTERNATIVES {
+                        return out;
+                    }
+                }
+            }
+        }
+        out
+    }
+
+    /// The conjugated forms of verbs and adjectives that read `word`
+    /// (はなせ: 話せ, 離せ, 放せ), commonest first. The system dictionary
+    /// lists them under a mark, apart from the words: 書い is nothing to
+    /// offer for かい, but inside かいて it is what 描い competes with.
+    pub(super) fn inflections(&self, word: &str) -> Vec<String> {
+        self.dicts
+            .system
+            .as_ref()
+            .and_then(|system| system.exact_match_search(&format!("{INFLECTION_MARK}{word}")))
+            .map(|found| {
+                found
+                    .candidates
+                    .iter()
+                    .take(ALTERNATIVES_PER_WORD)
+                    .map(|c| c.surface.clone())
+                    .collect()
+            })
+            .unwrap_or_default()
+    }
+
+    /// Whether `reading` is a word that stays in kana unless the user
+    /// chooses otherwise: a こそあど word, or kana the system dictionary
+    /// marks as a function word.
+    pub(super) fn stays_kana(&self, reading: &str) -> bool {
+        KOSOADO.contains(&reading)
+            || self.dicts.system.as_ref().is_some_and(|system| {
+                system
+                    .exact_match_search(&format!("{KANA_MARK}{reading}"))
+                    .is_some()
+            })
+    }
+
+    /// Whether `word` is as good as always left in kana rather than
+    /// written `surface`: a こそあど word, or one whose kana — as a word
+    /// or as a function word, whichever is commoner — the frequency data
+    /// has as far commoner than that spelling (ありがとう 646, 有難う 2392;
+    /// ございます 0, 御座います). (できる is a function word too, but
+    /// 出来る is not far behind it: that one is a matter of taste.)
+    pub(super) fn kana_usual(&self, word: &str, surface: &str) -> bool {
+        if KOSOADO.contains(&word) {
+            return true;
+        }
+        let function = self
+            .dicts
+            .system
+            .as_ref()
+            .and_then(|system| system.exact_match_search(&format!("{KANA_MARK}{word}")))
+            .and_then(|mark| mark.candidates.first().map(|c| c.score));
+        let kana = match (self.word_cost(word, word), function) {
+            (Some(a), Some(b)) => Some(a.min(b)),
+            (a, b) => a.or(b),
+        };
+        // The spelling as a word, or as a conjugated form (でき of できる:
+        // 出来 the noun is rare, 出来 of 出来る is not).
+        let form = self
+            .dicts
+            .system
+            .as_ref()
+            .and_then(|system| system.exact_match_search(&format!("{INFLECTION_MARK}{word}")))
+            .and_then(|forms| {
+                forms
+                    .candidates
+                    .iter()
+                    .find(|c| c.surface == surface)
+                    .map(|c| c.score)
+            });
+        let kanji = match (self.word_cost(word, surface), form) {
+            (Some(a), Some(b)) => Some(a.min(b)),
+            (a, b) => a.or(b),
+        };
+        match (kana, kanji) {
+            (Some(kana), Some(kanji)) => kanji > kana + KANA_USUAL_COST,
+            // A spelling the data does not have: rare for a function word
+            // (下さい), no evidence otherwise (出来るだけ is simply missing).
+            (Some(_), None) => function.is_some(),
+            _ => false,
+        }
+    }
+
+    /// The frequency cost of `surface` when it is a frequent kanji word
+    /// about as common as `word` left in kana.
+    fn near_tie_cost(&self, word: &str, surface: &str) -> Option<f32> {
+        if self.config.word_prior <= 0.0
+            || word.chars().count() < MIN_COMMON_WORD_CHARS
+            || kanji_count(surface) == 0
+            || self.stays_kana(word)
+        {
+            return None;
+        }
+        let (kana, kanji) = (self.word_cost(word, word)?, self.word_cost(word, surface)?);
+        (kanji <= kana + NEAR_TIE_COST && kanji <= COMMON_WORD_COST).then_some(kanji)
+    }
+
+    /// The frequency cost of `surface` as a spelling of `word`, where the
+    /// system dictionary carries one.
+    fn word_cost(&self, word: &str, surface: &str) -> Option<f32> {
+        if self.config.word_prior <= 0.0 {
+            return None;
+        }
+        self.dicts
+            .system
+            .as_ref()?
+            .exact_match_search(word)?
+            .candidates
+            .iter()
+            .find(|c| c.surface == surface)
+            .map(|c| c.score)
+            .filter(|cost| *cost < UNKNOWN_WORD_COST)
+    }
+
+    /// A run of kanji the model wrote as two dictionary words (返還|制度):
+    /// the other pairs of words with those two readings (変換|精度),
+    /// commonest pair first. One word of such a run cannot be told from
+    /// part of a longer word (see `stands_alone`), so the pair is
+    /// respelled as a whole — and two homophones that only make sense
+    /// together are found at all.
+    fn compound_alternatives(&self, r: &[char], sentence: &str) -> Vec<Vec<WordAlternative>> {
+        let mut out = Vec::new();
+        if self.config.word_prior <= 0.0 || r.len() > MAX_COMPOUND_READING_CHARS {
+            return out;
+        }
+        let Some(system) = self.dicts.system.as_ref() else {
+            return out;
+        };
+        // Kanji words for a reading with their costs, commonest first.
+        let words = |reading: &[char]| -> Vec<(String, f32)> {
+            let reading: String = reading.iter().collect();
+            let mut found: Vec<(String, f32)> = system
+                .exact_match_search(&reading)
+                .map(|found| {
+                    found
+                        .candidates
+                        .iter()
+                        .filter(|c| {
+                            c.score < UNKNOWN_WORD_COST
+                                && c.surface.chars().all(|ch| script(ch) == Script::Kanji)
+                        })
+                        .map(|c| (c.surface.clone(), c.score))
+                        .collect()
+                })
+                .unwrap_or_default();
+            found.sort_by(|a, b| a.1.total_cmp(&b.1));
+            found
+        };
+        let s: Vec<char> = sentence.chars().collect();
+        let mut runs = 0;
+        let mut from = 0;
+        while from < s.len() && runs < MAX_COMPOUND_RUNS {
+            if script(s[from]) != Script::Kanji {
+                from += 1;
+                continue;
+            }
+            let to = (from..s.len())
+                .find(|&i| script(s[i]) != Script::Kanji)
+                .unwrap_or(s.len());
+            let (run, before, after) = (&s[from..to], &s[..from], &s[to..]);
+            from = to;
+            if !COMPOUND_KANJI.contains(&run.len()) {
+                continue;
+            }
+            runs += 1;
+            // Where the run's reading can begin and end.
+            let starts: Vec<usize> = (before.len()..=r.len())
+                .filter(|&a| aligns(before, &r[..a]))
+                .take(2)
+                .collect();
+            let ends: Vec<usize> = (0..=r.len().saturating_sub(after.len()))
+                .rev()
+                .filter(|&b| aligns(after, &r[b..]))
+                .take(2)
+                .collect();
+            let mut pairs: Vec<WordAlternative> = Vec::new();
+            for &a in &starts {
+                for &b in &ends {
+                    if b < a + run.len() || b - a > MAX_ALTERNATIVE_WORD_CHARS * 2 {
+                        continue;
+                    }
+                    for cut in 2..=run.len() - 2 {
+                        let (first, second): (String, String) =
+                            (run[..cut].iter().collect(), run[cut..].iter().collect());
+                        for middle in a + 2..=b - 2 {
+                            let heads = words(&r[a..middle]);
+                            let Some(head_cost) = heads.iter().find(|w| w.0 == first).map(|w| w.1)
+                            else {
+                                continue;
+                            };
+                            let tails = words(&r[middle..b]);
+                            let Some(tail_cost) = tails.iter().find(|w| w.0 == second).map(|w| w.1)
+                            else {
+                                continue;
+                            };
+                            let was = head_cost + tail_cost;
+                            let mut found: Vec<(f32, String)> = Vec::new();
+                            for (head, head_cost) in &heads {
+                                for (tail, tail_cost) in &tails {
+                                    if head_cost.max(*tail_cost) <= COMPOUND_PART_COST
+                                        && (head != &first || tail != &second)
+                                    {
+                                        found
+                                            .push((head_cost + tail_cost, format!("{head}{tail}")));
+                                    }
+                                }
+                            }
+                            found.sort_by(|x, y| x.0.total_cmp(&y.0));
+                            for (cost, surface) in found.into_iter().take(COMPOUND_PAIRS) {
+                                let mut text: String = before.iter().collect();
+                                text.push_str(&surface);
+                                text.extend(after.iter());
+                                if !pairs.iter().any(|p| p.text == text) {
+                                    pairs.push(WordAlternative {
+                                        text,
+                                        kana: false,
+                                        word: r[a..b].iter().collect(),
+                                        surface,
+                                        near_tie: None,
+                                        gain: was - cost,
+                                        kana_usual: false,
+                                    });
+                                }
+                            }
+                        }
+                    }
+                }
+            }
+            if !pairs.is_empty() {
+                pairs.sort_by(|x, y| y.gain.total_cmp(&x.gain));
+                pairs.truncate(COMPOUND_PAIRS);
+                out.push(pairs);
+            }
+        }
+        out
+    }
+
+    /// Of `alternatives` (see `word_alternatives`), the sentences that may
+    /// take the lead unasked, with how far each may fall behind the
+    /// model's best and still do so: one that writes a word in its common
+    /// kanji spelling, and one with a much commoner homophone where the
+    /// model sees next to no difference. What the user has chosen for a
+    /// word — either way — is left to learning.
+    pub(super) fn may_lead(
+        &mut self,
+        alternatives: &[WordAlternative],
+        judge: ModelRole,
+    ) -> Vec<(WordAlternative, f32)> {
+        let mut out = Vec::new();
+        for alternative in alternatives {
+            if alternative.near_tie.is_none() && alternative.gain < COMMONER_COST_GAIN {
+                continue;
+            }
+            if self
+                .learning
+                .as_ref()
+                .is_some_and(|cache| !cache.preferred(&alternative.word).is_empty())
+            {
+                continue;
+            }
+            let margin = match alternative.near_tie {
+                None => TIE_MARGIN,
+                Some(cost) if cost <= TOP_WORD_COST => TOP_KANJI_MARGIN,
+                Some(_) => {
+                    let (word, surface) = (alternative.word.as_str(), alternative.surface.as_str());
+                    match self.model_scores_from(judge, word, "", &[word, surface]) {
+                        Some(bare) if bare[0] - bare[1] <= BARE_KANJI_GAP => COMMON_KANJI_MARGIN,
+                        _ => continue,
+                    }
+                }
+            };
+            out.push((alternative.clone(), margin));
+        }
+        out
+    }
+
+    /// `sentence` (a conversion of `reading` after `lctx`) with the words
+    /// that may lead unasked (see `may_lead`) respelled where the model
+    /// lets them (いろんな単語 → 色んな単語), and those words.
+    pub(super) fn unasked_pick(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        sentence: String,
+        judge: ModelRole,
+    ) -> (String, Vec<(String, String)>) {
+        let mut current = sentence;
+        let mut respelled = Vec::new();
+        let mut ceiling = f32::NEG_INFINITY;
+        if self.config.word_prior <= 0.0 || conversion::is_character_query(reading) {
+            return (current, respelled);
+        }
+        for _ in 0..MAX_RESPELL_ROUNDS {
+            let alternatives = self.word_alternatives(reading, &current, true);
+            let options = self.may_lead(&alternatives, judge);
+            if options.is_empty() {
+                break;
+            }
+            let texts: Vec<&str> = std::iter::once(current.as_str())
+                .chain(
+                    options
+                        .iter()
+                        .map(|(alternative, _)| alternative.text.as_str()),
+                )
+                .collect();
+            let Some(scores) = self.model_scores_from(judge, reading, lctx, &texts) else {
+                break;
+            };
+            ceiling = ceiling.max(scores[0]);
+            let Some(((alternative, _), _)) = options
+                .iter()
+                .zip(&scores[1..])
+                .filter(|((_, margin), score)| **score >= ceiling - margin)
+                .max_by(|a, b| a.1.total_cmp(b.1))
+            else {
+                break;
+            };
+            respelled.push((alternative.word.clone(), alternative.surface.clone()));
+            current = alternative.text.clone();
+        }
+        (current, respelled)
+    }
+
+    /// `sentence` with the word read `r[span]` respelled as `learned`, when
+    /// that word can be located for certain, and whether the sentence had
+    /// left it in hiragana. `strict` asks, for such a word, that a word can
+    /// begin there (see `starts_a_word`).
+    fn replace_aligned(
+        &self,
+        r: &[char],
+        span: std::ops::Range<usize>,
+        learned: &str,
+        sentence: &str,
+        strict: bool,
+    ) -> Option<Respelled> {
+        let word: String = r[span.clone()].iter().collect();
+        let word = word.as_str();
+        let katakana = karukan_engine::hiragana_to_katakana(word);
+        let mut spellings: Vec<String> = vec![katakana, word.to_string()];
+        for dict in [self.dicts.user.as_deref(), self.dicts.system.as_deref()]
+            .into_iter()
+            .flatten()
+        {
+            if let Some(found) = dict.exact_match_search(word) {
+                spellings.extend(found.candidates.iter().map(|c| c.surface.clone()));
+            }
+        }
+        // A conjugated form (離せ) stands in for another form of the same
+        // reading (話せ) or for the kana, never for a word (花背), and only
+        // where the conjugation goes on in hiragana (話せ|ない, not 買い|物).
+        let forms = if span.end < r.len() && !spellings.iter().any(|s| s == learned) {
+            self.inflections(word)
+        } else {
+            Vec::new()
+        };
+        let inflected = forms.iter().any(|form| form == learned);
+        if inflected {
+            spellings = forms;
+            spellings.push(word.to_string());
+        }
+        let s: Vec<char> = sentence.chars().collect();
+        let learned_chars: Vec<char> = learned.chars().collect();
+        // Longer spellings first: 砂狼シロコ before シロコ.
+        spellings.sort_by_key(|w| std::cmp::Reverse(w.chars().count()));
+        spellings.dedup();
+        for spelling in spellings {
+            let w: Vec<char> = spelling.chars().collect();
+            // Left in hiragana, the word is only where the reading says it
+            // is, and only where a word can begin (after わたしは, not
+            // inside ください).
+            let kana = w.iter().all(|&c| script(c) == Script::Hira);
+            if w.is_empty() || w.len() > s.len() || w == learned_chars || (kana && spelling != word)
+            {
+                continue;
+            }
+            for at in 0..=s.len().saturating_sub(w.len()) {
+                if s[at..at + w.len()] != w[..] {
+                    continue;
+                }
+                let (before, after) = (&s[..at], &s[at + w.len()..]);
+                let alone = if kana {
+                    // Listing alternatives (`strict` off) needs no proof of
+                    // a word boundary: the model's score sorts out まだ出来ない
+                    // from くだ再ね. Replacing on its own does.
+                    // (A conjugated form for kana always does: かい is
+                    // 書い only where a verb can begin, not in いつかいく.)
+                    (!strict && !inflected) || starts_a_word(before, &w, true)
+                } else {
+                    stands_alone(before, &w, after)
+                };
+                let goes_on =
+                    !inflected || after.first().is_some_and(|c| script(*c) == Script::Hira);
+                if alone
+                    && goes_on
+                    && aligns(before, &r[..span.start])
+                    && aligns(after, &r[span.end..])
+                {
+                    let mut text: String = before.iter().collect();
+                    text.push_str(learned);
+                    text.extend(after.iter());
+                    return Some(Respelled {
+                        text,
+                        kana,
+                        was: spelling,
+                    });
+                }
+            }
+        }
+        // Spelled as no dictionary has the word: a run of kanji that reads
+        // exactly as the word does is the word all the same (the model's
+        // 返還制度 for へんかんせいど, to be written 変換精度 as learned).
+        if learned.chars().all(|c| script(c) == Script::Kanji) {
+            let mut at = 0;
+            while at < s.len() {
+                if script(s[at]) != Script::Kanji {
+                    at += 1;
+                    continue;
+                }
+                let end = (at..s.len())
+                    .find(|&i| script(s[i]) != Script::Kanji)
+                    .unwrap_or(s.len());
+                let (before, run, after) = (&s[..at], &s[at..end], &s[end..]);
+                at = end;
+                if run.len() >= 2
+                    && run != &learned_chars[..]
+                    && aligns(run, &r[span.clone()])
+                    && aligns(before, &r[..span.start])
+                    && aligns(after, &r[span.end..])
+                {
+                    let mut text: String = before.iter().collect();
+                    text.push_str(learned);
+                    text.extend(after.iter());
+                    return Some(Respelled {
+                        text,
+                        kana: false,
+                        was: run.iter().collect(),
+                    });
+                }
+            }
+        }
+        None
+    }
+}
+
+/// Kanji in `text`: what the kanji preference compares.
+pub(super) fn kanji_count(text: &str) -> usize {
+    text.chars().filter(|&c| script(c) == Script::Kanji).count()
+}
+
+fn is_digit(c: char) -> bool {
+    c.is_ascii_digit() || ('０'..='９').contains(&c)
+}
+
+fn ends_with_digit(text: &str) -> bool {
+    text.chars().next_back().is_some_and(is_digit)
+}
+
+/// The key and surface a commit is learned under. A choice made right
+/// after a number is a counter (18歳, 3回): it is kept under
+/// `〈数〉` + reading, without the number, so it serves every number and
+/// leaves the bare reading alone.
+pub(super) fn learning_key(reading: &str, surface: &str, lctx: &str) -> (String, String) {
+    if let Some((digits, rest)) = split_number(reading)
+        && let Some(tail) = surface.strip_prefix(digits)
+        && !tail.is_empty()
+    {
+        return (format!("{NUMBER_MARK}{rest}"), tail.to_string());
+    }
+    if ends_with_digit(lctx) && !reading.starts_with(NUMBER_MARK) {
+        return (format!("{NUMBER_MARK}{reading}"), surface.to_string());
+    }
+    (reading.to_string(), surface.to_string())
+}
+
+/// The leading run of digits of `reading` and the rest, when both are
+/// there and the rest holds no further digit: 18さい → (18, さい).
+pub(super) fn split_number(reading: &str) -> Option<(&str, &str)> {
+    let end = reading
+        .char_indices()
+        .find(|&(_, c)| !is_digit(c))
+        .map(|(i, _)| i)?;
+    let (digits, rest) = reading.split_at(end);
+    (!digits.is_empty() && !rest.chars().any(is_digit)).then_some((digits, rest))
+}
+
+#[derive(Clone, Copy, PartialEq, Eq)]
+pub(super) enum Script {
+    Hira,
+    Kata,
+    Kanji,
+    Other,
+}
+
+pub(super) fn script(c: char) -> Script {
+    match c {
+        '\u{3041}'..='\u{309F}' => Script::Hira,
+        '\u{30A1}'..='\u{30FA}' | '\u{30FC}'..='\u{30FF}' | '\u{FF66}'..='\u{FF9F}' => Script::Kata,
+        '\u{4E00}'..='\u{9FFF}'
+        | '\u{3400}'..='\u{4DBF}'
+        | '\u{F900}'..='\u{FAFF}'
+        | '々'
+        | '〆' => Script::Kanji,
+        _ => Script::Other,
+    }
+}
+
+/// The one-letter particles a word may follow.
+const PARTICLES: &[char] = &['は', 'が', 'を', 'に', 'で', 'と', 'も', 'の', 'へ'];
+
+/// Whether a word spelled `w` can begin right after `before`: not in the
+/// middle of a kanji or katakana run (後|輩 is one word), and in hiragana
+/// only at the start or — with `after_particle` — after a particle
+/// (それで|わたしは, not くだ|さい). Word swaps do without the particles:
+/// で|きていない would let 着て in.
+pub(super) fn starts_a_word(before: &[char], w: &[char], after_particle: bool) -> bool {
+    let (Some(&prev), Some(&first)) = (before.last(), w.first()) else {
+        return true;
+    };
+    match (script(prev), script(first)) {
+        (Script::Kanji, Script::Kanji) | (Script::Kata, Script::Kata) => false,
+        (Script::Other, Script::Other) => !(prev.is_alphanumeric() && first.is_alphanumeric()),
+        (Script::Hira, Script::Hira) => after_particle && PARTICLES.contains(&prev),
+        _ => true,
+    }
+}
+
+/// Whether `w` is a word of its own between `before` and `after`: it must
+/// not continue a kanji or katakana run on either side (最|高, スーパー|マン),
+/// nor sit against letters or digits.
+fn stands_alone(before: &[char], w: &[char], after: &[char]) -> bool {
+    let joins = |a: char, b: char| match (script(a), script(b)) {
+        (Script::Kanji, Script::Kanji) | (Script::Kata, Script::Kata) => true,
+        (Script::Other, Script::Other) => a.is_alphanumeric() && b.is_alphanumeric(),
+        _ => false,
+    };
+    let left = before
+        .last()
+        .zip(w.first())
+        .is_some_and(|(&a, &b)| joins(a, b));
+    let right = w
+        .last()
+        .zip(after.first())
+        .is_some_and(|(&a, &b)| joins(a, b));
+    !left && !right
+}
+
+/// Whether `text` can be read as exactly `reading`: kana must match the
+/// reading letter for letter, a kanji stands for one or more reading
+/// chars, anything else matches itself or up to a few reading chars.
+pub(super) fn aligns(text: &[char], reading: &[char]) -> bool {
+    fn go(text: &[char], reading: &[char], memo: &mut HashMap<(usize, usize), bool>) -> bool {
+        let Some((&c, rest)) = text.split_first() else {
+            return reading.is_empty();
+        };
+        let key = (text.len(), reading.len());
+        if let Some(&known) = memo.get(&key) {
+            return known;
+        }
+        let kana = match script(c) {
+            Script::Hira => Some(c),
+            Script::Kata if c != 'ー' => karukan_engine::katakana_to_hiragana(&c.to_string())
+                .chars()
+                .next(),
+            Script::Kata => Some(c),
+            _ => None,
+        };
+        let ok = match kana {
+            Some(k) => reading.first() == Some(&k) && go(rest, &reading[1..], memo),
+            None => {
+                let literal = reading.first() == Some(&c) && go(rest, &reading[1..], memo);
+                let (min, max) = if script(c) == Script::Kanji {
+                    (1, MAX_KANJI_READING_CHARS)
+                } else {
+                    (0, 3)
+                };
+                literal || (min..=max.min(reading.len())).any(|n| go(rest, &reading[n..], memo))
+            }
+        };
+        memo.insert(key, ok);
+        ok
+    }
+    go(text, reading, &mut HashMap::new())
+}
+
+#[cfg(test)]
+mod tests {
+    use super::*;
+
+    fn chars(s: &str) -> Vec<char> {
+        s.chars().collect()
+    }
+
+    #[test]
+    fn alignment_follows_kana_and_lets_kanji_stretch() {
+        assert!(aligns(&chars("が好きです"), &chars("がすきです")));
+        assert!(aligns(&chars("その"), &chars("その")));
+        assert!(aligns(&chars("スーパー"), &chars("すーぱー")));
+        assert!(aligns(&chars(""), &chars("")));
+        assert!(!aligns(&chars("が好きです"), &chars("をすきです")));
+        assert!(!aligns(&chars("好"), &chars("")));
+        assert!(!aligns(&chars(""), &chars("す")));
+    }
+
+    #[test]
+    fn a_word_inside_a_compound_does_not_stand_alone() {
+        assert!(!stands_alone(&chars(""), &chars("最"), &chars("高")));
+        assert!(!stands_alone(&chars("再"), &chars("入学"), &chars("")));
+        assert!(!stands_alone(
+            &chars("スーパー"),
+            &chars("マン"),
+            &chars("")
+        ));
+        assert!(stands_alone(&chars(""), &chars("耳"), &chars("が好き")));
+        assert!(stands_alone(&chars("その"), &chars("際"), &chars("は")));
+        assert!(stands_alone(&chars("、"), &chars("耳"), &chars("。")));
+    }
+
+    #[test]
+    fn number_split() {
+        assert_eq!(split_number("18さい"), Some(("18", "さい")));
+        assert_eq!(split_number("１８さい"), Some(("１８", "さい")));
+        assert_eq!(split_number("さい"), None);
+        assert_eq!(split_number("18"), None);
+        assert_eq!(split_number("18さい2"), None);
+    }
+}
diff --git a/karukan-im/core/src/core/engine/rank.rs b/karukan-im/core/src/core/engine/rank.rs
new file mode 100644
index 0000000..0840acb
--- /dev/null
+++ b/karukan-im/core/src/core/engine/rank.rs
@@ -0,0 +1,1820 @@
+//! Ranking sentences with the model, the lattice and the user's record
+//! together.
+//!
+//! Each of the three knows something the others do not:
+//!
+//! * the **model** scores a whole sentence in its context (how likely is
+//!   this text as the conversion of this reading after this text) — it
+//!   tells 漢字が読めない from 感じが読めない;
+//! * the **lattice** prices a sentence as words in a grammatical order —
+//!   it tells 漢字と打ちたいのに from 漢字倒置帯の2, which the model
+//!   happens to like;
+//! * the **learning record** knows what this user picked before.
+//!
+//! A sentence's rank is the sum, in nats (natural-log units, the unit of
+//! the model's log-probability):
+//!
+//! ```text
+//! model score
+//!   − lattice weight · (cost − cheapest cost) / 500
+//!   + what the user picked before (LEARNED, AFTER, USER_WORD per word)
+//!   + collocation · what the words around say for a word with namesakes
+//! ```
+//!
+//! The last term is the collocation data's (see `colloc`): counted from
+//! real text, it tells 厚い本 from 熱い本 where the model shrugs.
+//!
+//! The lattice's costs are −500·ln(p), hence the division. How much it
+//! counts depends on how much the model has to go on (`lattice_weight`):
+//! a few kana without any text before them tell the model little, and
+//! there the lattice's knowledge of which word is common steadies it
+//! (the everyday case while chatting); a long reading after a sentence
+//! of context is where the model knows better than any word frequency —
+//! the homophone the context asks for. The weights are what scored best
+//! over seven hundred test sentences.
+//!
+//! The candidates are the model's own beams, the lattice's cheapest
+//! sentences, and the leader with each of its words respelled.
+
+use std::collections::HashMap;
+
+use karukan_engine::lattice::{LatticeData, pos};
+
+use super::colloc::Around;
+use super::lattice::{Edge, Lattice, Node, Origin, Path};
+use super::prefer::{self, Script, script};
+use super::*;
+
+/// How much the lattice's price counts against the model's score: from
+/// `SHORT_WEIGHT` for up to `SHORT_CHARS` characters to go on (the
+/// reading, plus half the text right before it) down to `LONG_WEIGHT`
+/// from `LONG_CHARS` on (see the module comment). The text before counts
+/// up to `NEAR_CHARS`: what was written further back tells the model
+/// what the talk is about, not how to cut a short reading into words.
+const SHORT_WEIGHT: f32 = 0.5;
+const LONG_WEIGHT: f32 = 0.2;
+const SHORT_CHARS: f32 = 10.0;
+const LONG_CHARS: f32 = 20.0;
+const NEAR_CHARS: usize = 10;
+
+/// The lattice's weight for a reading of `reading` characters after
+/// `lctx` characters of text.
+fn lattice_weight(reading: usize, lctx: usize) -> f32 {
+    let known = reading as f32 + lctx.min(NEAR_CHARS) as f32 / 2.0;
+    let t = ((known - SHORT_CHARS) / (LONG_CHARS - SHORT_CHARS)).clamp(0.0, 1.0);
+    SHORT_WEIGHT + (LONG_WEIGHT - SHORT_WEIGHT) * t
+}
+/// What a sentence that begins with a particle is marked down by where
+/// nothing stands before it: nobody begins to write with は, を or に.
+/// The model does not know where the text begins (はちじにあう: は知事に会う,
+/// 4 nats ahead of 八時に会う).
+const LEADING_PARTICLE: f32 = 4.0;
+/// A sentence that does not line up with the reading at all (the model
+/// dropped or invented kana).
+const UNALIGNED: f32 = 12.0;
+/// What the user picked before: for the reading itself (scaled by
+/// `Node::learned`), and for the reading right after the same word.
+pub(super) const LEARNED: f32 = 8.0;
+const AFTER: f32 = 8.0;
+/// A word picked before in the same place against another cut of the
+/// kana (see `user_score`).
+const RECUT: f32 = 8.0;
+/// A noun written a moment ago, among the other spellings of its kind
+/// over the same stretch (see `recent`): less than any pick.
+const RECENT: f32 = 3.0;
+/// The same for a picked word that is one of several everyday words with
+/// its reading (漢字 beside 感じ, 機会 beside 機械): each of those is at
+/// most `EVERYDAY_COST` dear in the lattice data. Picking one of them
+/// says less than picking a name or a spelling the engine would never
+/// have come to by itself: the other word is still the one meant where
+/// the sentence asks for it (いい感じ), and that the model sees — by 7
+/// to 14 where the sentence is clear, by less than 5 where it could be
+/// either (漢字に全然ならない), in the sentences this was measured on.
+const LEARNED_HOMOPHONE: f32 = 5.0;
+pub(super) const EVERYDAY_COST: i32 = 5000;
+/// A word of the user's own dictionaries, with a reading this long.
+const USER_WORD: f32 = 3.0;
+const MIN_USER_WORD_CHARS: usize = 3;
+/// The lattice's cheapest sentences taken as candidates: for Space, and
+/// per keystroke while typing.
+const SPACE_PATHS: usize = 14;
+const LIVE_PATHS: usize = 2;
+/// While typing, a short reading is where the lattice's cheapest
+/// sentences are furthest from what is meant (なにしに: 何市に, 何師に and
+/// only then 何しに) and where asking the model about one more costs
+/// least: `LIVE_SCORED_CHARS` characters' worth of sentences are taken,
+/// `LIVE_PATHS` to `MAX_LIVE_PATHS`.
+const MAX_LIVE_PATHS: usize = 5;
+const LIVE_SCORED_CHARS: usize = 32;
+fn live_paths(reading: usize) -> usize {
+    (LIVE_SCORED_CHARS / reading.max(1)).clamp(LIVE_PATHS, MAX_LIVE_PATHS)
+}
+/// Respellings of one word of the leader taken as candidates, and rounds
+/// of respelling after the leader changed.
+const RESPELLINGS_PER_WORD: usize = 5;
+const RESPELL_ROUNDS: usize = 2;
+/// Sentences behind the leader whose kana words' kanji twins are taken
+/// as candidates too (Space only).
+const TWINNED_OTHERS: usize = 3;
+/// How far behind the leader a sentence may be and still be listed: any
+/// sentence, and the leader with one word respelled (see `listed`).
+const LIST_GAP: f32 = 8.0;
+const RESPELLING_GAP: f32 = 10.0;
+const PHRASE_RESPELLING_GAP: f32 = 16.0;
+/// `kanji_preference`: a kana word's kanji spelling counts as "the same
+/// word in kanji" when it is the same kind of word and at most this much
+/// dearer (過ぎる 1 / すぎる 0, 出来る 804 / できる 0; not 有難う, 何故).
+const KANJI_TWIN_COST: i32 = 1000;
+/// Kanji spellings that are never put in place of kana unasked, whatever
+/// the frequency data says of them: the words they begin are written in
+/// kana in present-day Japanese (ない, ある, いる, ございます, ありがとう,
+/// これ, それ, どこ, いつ, なぜ, また, なお, あなた). The frequency data
+/// lists 無い and 何処 as if they were as common as the kana.
+const OLD_KANJI: &[&str] = &[
+    "無", "有", "御", "居", "在", "為", "迄", "此", "其", "之", "斯", "或", "又", "尚", "且", "但",
+    "何処", "何時", "何故", "何方", "何れ", "如何", "貴方", "貴女", "一寸", "矢張", "兎",
+];
+/// Whether a spelling is one nobody writes any more (`OLD_KANJI`).
+pub(super) fn is_old_kanji(surface: &str) -> bool {
+    OLD_KANJI.iter().any(|old| surface.starts_with(old))
+}
+
+/// The kanji that begin the second half of a compound verb as it is
+/// commonly written (食べ過ぎる, 読み始める, 降り続ける, 食べ終わる,
+/// 書き直す, 言い出す, 考え込む, 使い切る, 話し合う, あり得る, やり抜く,
+/// やり尽くす, 走り回る, 書き上げる, やり損ねる, 困り果てる, やり通す,
+/// 読み返す): `kanji_preference` may write these in kanji. The other
+/// verbs that lean on a stem are left to the user's own picks — the
+/// polite ones above all (お待ちください, お願いいたします, ご覧いただく).
+const COMPOUND_KANJI: &str = "過始続終直出込切合得抜尽回上損果通返";
+/// Words respelled in kanji per conversion by `kanji_preference`.
+const MAX_KANJI_SWAPS: usize = 6;
+
+/// What a conversion is for: Space (everything is weighed and listed) or
+/// a keystroke of live conversion (only the text on screen matters, and
+/// it must be quick).
+#[derive(Clone, Copy, PartialEq, Eq, Debug)]
+pub(super) enum Purpose {
+    Space,
+    Live,
+    /// One phrase of a conversion taken apart (see `phrase`): weighed
+    /// like Space. `first` and `last` say whether the input begins and
+    /// ends with it; a phrase in the middle begins where a phrase begins
+    /// (not with a particle) and ends on unknown text.
+    Phrase {
+        first: bool,
+        last: bool,
+    },
+}
+
+/// How a sentence is cut into words, and what kind each is (see
+/// `InputMethodEngine::weigh`, `Lattice::kind`).
+type Family = Vec<(usize, usize, u8)>;
+
+/// A ranked sentence.
+#[derive(Clone, Debug)]
+pub(super) struct Ranked {
+    pub text: String,
+    /// The sum the list is ordered by.
+    pub score: f32,
+    /// The model's log-probability, when it was asked and could say.
+    pub model: Option<f32>,
+    /// The lattice's words for the sentence, when it lines up.
+    pub path: Option<Path>,
+    /// What the lattice and the learning record add (see the module
+    /// comment).
+    pub prior: f32,
+    pub user: f32,
+    /// What the collocation data adds (see `colloc`).
+    pub colloc: f32,
+    /// The sentence's standing without the learning record: the model,
+    /// the lattice and the collocation data.
+    pub base: f32,
+}
+
+/// The outcome of ranking one reading.
+pub(super) struct Ranking {
+    pub lattice: Lattice,
+    pub left: Edge,
+    pub right: Edge,
+    /// Best first.
+    pub list: Vec<Ranked>,
+}
+
+fn is_digit(c: char) -> bool {
+    c.is_ascii_digit() || ('０'..='９').contains(&c)
+}
+
+/// The word a conversion follows, for `LearningCache::record_after`: the
+/// last run of kanji, katakana, letters or digits (`#`) of `lctx` when at
+/// most two hiragana (a particle) come after it, else the hiragana it ends
+/// with. Empty at the start of a sentence.
+pub(super) fn word_before(lctx: &str) -> String {
+    /// Characters of a word kept as the key.
+    const MAX_KEY_CHARS: usize = 12;
+    let chars: Vec<char> = lctx.trim_end().chars().collect();
+    let Some(&last) = chars.last() else {
+        return String::new();
+    };
+    let class = |c: char| -> u8 {
+        if is_digit(c) {
+            1
+        } else if script(c) == Script::Kanji {
+            2
+        } else if script(c) == Script::Kata {
+            3
+        } else if c.is_alphanumeric() && script(c) == Script::Other {
+            4
+        } else if script(c) == Script::Hira {
+            5
+        } else {
+            0
+        }
+    };
+    if class(last) == 0 {
+        return String::new();
+    }
+    let mut end = chars.len();
+    if class(last) == 5 {
+        let mut start = end;
+        while start > 0 && class(chars[start - 1]) == 5 {
+            start -= 1;
+        }
+        let kana = end - start;
+        if kana <= 2 && start > 0 && !matches!(class(chars[start - 1]), 0 | 5) {
+            end = start;
+        } else {
+            return chars[end - kana.min(4)..end].iter().collect();
+        }
+    }
+    let kind = class(chars[end - 1]);
+    let mut start = end;
+    while start > 0 && class(chars[start - 1]) == kind && end - start < MAX_KEY_CHARS {
+        start -= 1;
+    }
+    if kind == 1 {
+        "#".to_string()
+    } else {
+        chars[start..end].iter().collect()
+    }
+}
+
+/// The key a word of a path is remembered under as "the word before".
+fn word_key(node: &Node) -> String {
+    if node.surface.chars().all(is_digit) {
+        "#".to_string()
+    } else {
+        node.surface.clone()
+    }
+}
+
+impl InputMethodEngine {
+    /// What stands left of a reading converted after `lctx`.
+    pub(super) fn left_edge(&self, lctx: &str) -> Edge {
+        let Some(data) = self.dicts.lattice.as_ref() else {
+            return Edge::Open;
+        };
+        match lctx.trim_end_matches([' ', '\u{3000}']).chars().next_back() {
+            None => Edge::Closed,
+            Some(c) => match script(c) {
+                Script::Hira => Edge::Open,
+                Script::Kanji | Script::Kata => Edge::Id(data.special().noun),
+                Script::Other if is_digit(c) => Edge::Id(data.special().number),
+                Script::Other if c.is_alphanumeric() => Edge::Id(data.special().noun),
+                Script::Other => Edge::Closed,
+            },
+        }
+    }
+
+    /// Whether a word of a path is one the learning record speaks about
+    /// and a word before another can be: not a particle, an auxiliary or
+    /// a symbol.
+    fn is_word(lattice: &Lattice, node: &Node) -> bool {
+        match node.origin {
+            Origin::Kana => false,
+            Origin::Through => node.surface.chars().any(char::is_alphanumeric),
+            _ => lattice.data.flags(node.lid) & (pos::FUNCTION | pos::SYMBOL) == 0,
+        }
+    }
+
+    /// Whether a sentence begins with a particle and has a word that is
+    /// not the kana as typed (see `LEADING_PARTICLE`). Kana left as typed
+    /// is no sentence yet: な, typed so far, is not to become 名 for
+    /// beginning with a particle. With `auxiliaries`, an auxiliary there
+    /// counts too (な・西・に).
+    fn begins_with_particle(lattice: &Lattice, path: &Path, auxiliaries: bool) -> bool {
+        let as_typed = |n: &Node| {
+            n.surface
+                .chars()
+                .eq(lattice.r[n.start..n.end].iter().copied())
+        };
+        path.nodes.first().is_some_and(|first| {
+            let flags = lattice.data.flags(first.lid);
+            first.origin == Origin::Data
+                && flags & pos::FUNCTION != 0
+                && (auxiliaries || flags & pos::INFLECTS == 0)
+        }) && !path.nodes.iter().all(as_typed)
+    }
+
+    /// Whether a word is an everyday word written with kanji that shares
+    /// its reading with another such word (see `LEARNED_HOMOPHONE`).
+    pub(super) fn has_everyday_namesake(lattice: &Lattice, node: &Node) -> bool {
+        let everyday = |n: &Node| {
+            n.origin == Origin::Data
+                && n.cost <= EVERYDAY_COST
+                && prefer::kanji_count(&n.surface) > 0
+        };
+        // (A word the user registered by hand is theirs, however common
+        // the lattice data thinks it: 乗 for じょう.)
+        !node.own
+            && everyday(node)
+            && lattice.words_at(node.start).iter().any(|other| {
+                other.end == node.end && other.surface != node.surface && everyday(other)
+            })
+    }
+
+    /// What the learning record adds to a sentence: every word the user
+    /// picked before for its reading, every word picked before right
+    /// after the same word, and the words of their own dictionaries.
+    ///
+    /// Two sums. The first is for the words that have other dictionary
+    /// words over the same stretch — spellings the user prefers: it counts
+    /// only among sentences cut into the same words (see `weigh`). The
+    /// second is for the words no dictionary has (`Node::fresh`): those
+    /// the user taught, and they count against any other way to read the
+    /// kana.
+    fn user_score(&self, lattice: &Lattice, path: &Path, before: &str) -> (f32, f32) {
+        let (mut inside, mut across) = (0.0, 0.0);
+        let mut prev = before.to_string();
+        for node in &path.nodes {
+            if !Self::is_word(lattice, node) {
+                continue;
+            }
+            // (An older pick counts like an everyday namesake: the
+            // latest one is the word to show unless the sentence says
+            // otherwise — a name picked last week does not hold against
+            // the word picked today.)
+            let mut score = node.learned
+                * if node.learned > 0.0
+                    && (node.learned < 1.0 || Self::has_everyday_namesake(lattice, node))
+                {
+                    LEARNED_HOMOPHONE
+                } else {
+                    LEARNED
+                };
+            // Against the kana a picked word keeps its full weight: to
+            // write a word in kanji or not is a habit, whatever the
+            // sentence (もの → 物 holds against もの by `LEARNED`, against
+            // 者 by `LEARNED_HOMOPHONE`).
+            if node.learned == 0.0 && node.is_kana() {
+                score -= lattice
+                    .words_at(node.start)
+                    .iter()
+                    .filter(|other| {
+                        other.end == node.end
+                            && other.learned > 0.0
+                            && lattice.kind(other) == lattice.kind(node)
+                            && Self::has_everyday_namesake(lattice, other)
+                    })
+                    .map(|other| other.learned * (LEARNED - LEARNED_HOMOPHONE))
+                    .fold(0.0, f32::max);
+            }
+            let reading: String = lattice.r[node.start..node.end].iter().collect();
+            // What was picked right after the same word is a pick for
+            // this very place: it counts whatever kind of word the
+            // conversion would have put there (矩形・状, the suffix,
+            // picked as 矩形・乗).
+            let picked_here = self.learning.as_ref().is_some_and(|cache| {
+                node.origin != Origin::Through
+                    && cache.after(&prev, &reading).as_deref() == Some(node.surface.as_str())
+            });
+            if picked_here {
+                score += AFTER;
+            }
+            if node.origin == Origin::User
+                && node.end - node.start >= MIN_USER_WORD_CHARS
+                && (!node.topic || node.fresh)
+            {
+                score += USER_WORD;
+            }
+            // Written a moment ago (see `recent`), and nothing picked.
+            if node.recent && node.learned == 0.0 {
+                score += RECENT;
+            }
+            if node.fresh || picked_here {
+                across += score;
+            } else {
+                inside += score;
+            }
+            // Picked here before against another cut of the kana (see
+            // `LearningCache::record_recut`): that there is a word here
+            // is what the pick said, and it counts against the other
+            // cuts.
+            if let Some(cache) = &self.learning
+                && node.origin != Origin::Through
+                && cache.recut(&prev, &reading).as_deref() == Some(node.surface.as_str())
+            {
+                across += RECUT;
+            }
+            prev = word_key(node);
+        }
+        (inside, across)
+    }
+
+    /// The sentences of `path` with the user's spellings in them, for the
+    /// model to be asked about: every word that has a spelling of the
+    /// same kind over the same stretch which the user picked (and which
+    /// is the latest pick there, or the one picked after the word before
+    /// it) written that way.
+    ///
+    /// First the sentence with every such word respelled; then, where
+    /// there are several, the sentences with one of them each — one bad
+    /// fit (an everyday word that is not the one meant here) must not
+    /// take the others down with it. `LEARNED_VARIANTS` at most.
+    fn learned_variants(&self, lattice: &Lattice, path: &Path, before: &str) -> Vec<String> {
+        const LEARNED_VARIANTS: usize = 3;
+        // (A word written a moment ago is such a spelling too.)
+        let wanted = |n: &Node| {
+            if n.learned == 0.0 && n.recent {
+                super::lattice::RECENT_WEIGHT
+            } else {
+                n.learned
+            }
+        };
+        let mut prev = before.to_string();
+        // (which word, the spelling)
+        let mut swaps: Vec<(usize, &Node)> = Vec::new();
+        for (at, node) in path.nodes.iter().enumerate() {
+            if !Self::is_word(lattice, node) {
+                continue;
+            }
+            let reading: String = lattice.r[node.start..node.end].iter().collect();
+            let after = self
+                .learning
+                .as_ref()
+                .and_then(|cache| cache.after(&prev, &reading));
+            let best = lattice
+                .words_at(node.start)
+                .iter()
+                // (For a spelling the user turned down, the kana of the
+                // same word is the one wanted.)
+                .filter(|other| {
+                    other.end == node.end
+                        && lattice.kind(other) == lattice.kind(node)
+                        && (wanted(other) > 0.0
+                            || (node.learned < 0.0
+                                && other.learned == 0.0
+                                && other.origin == Origin::Data
+                                && other.is_kana()))
+                })
+                .max_by(|a, b| {
+                    let key = |n: &Node| {
+                        (
+                            after.as_deref() == Some(n.surface.as_str()),
+                            (wanted(n) * 100.0) as i32,
+                        )
+                    };
+                    key(a).cmp(&key(b))
+                });
+            if let Some(best) = best
+                && best.surface != node.surface
+                && wanted(node) < wanted(best)
+            {
+                swaps.push((at, best));
+                prev = word_key(best);
+            } else {
+                prev = word_key(node);
+            }
+        }
+        let spell = |chosen: &[(usize, &Node)]| -> String {
+            path.nodes
+                .iter()
+                .enumerate()
+                .map(|(i, n)| {
+                    chosen
+                        .iter()
+                        .find(|(at, _)| *at == i)
+                        .map_or(n.surface.as_str(), |(_, other)| other.surface.as_str())
+                })
+                .collect()
+        };
+        let mut out = Vec::new();
+        if swaps.is_empty() {
+            return out;
+        }
+        out.push(spell(&swaps));
+        if swaps.len() > 1 {
+            for swap in &swaps {
+                if out.len() >= LEARNED_VARIANTS {
+                    break;
+                }
+                out.push(spell(std::slice::from_ref(swap)));
+            }
+        }
+        out
+    }
+
+    /// `path` with each word that is the user's own (`is_spoken_for`) written as the cheapest other word of its
+    /// kind over the same stretch: the sentence the model is asked about
+    /// in its place. `None` when no word of the path is, or one of them
+    /// has no such other word.
+    fn without_own_words(lattice: &Lattice, path: &Path) -> Option<String> {
+        let mut any = false;
+        let mut text = String::new();
+        for node in &path.nodes {
+            if !Self::is_spoken_for(lattice, node) || node.fresh {
+                text.push_str(&node.surface);
+                continue;
+            }
+            let other = lattice
+                .words_at(node.start)
+                .iter()
+                .filter(|other| {
+                    other.end == node.end
+                        && lattice.kind(other) == lattice.kind(node)
+                        && !Self::is_spoken_for(lattice, other)
+                        && other.learned >= 0.0
+                        && matches!(other.origin, Origin::Data | Origin::System)
+                })
+                .min_by_key(|other| other.price)?;
+            text.push_str(&other.surface);
+            any = true;
+        }
+        any.then_some(text)
+    }
+
+    /// Whether the model's opinion of a word's spelling is no evidence:
+    /// a word the user registered by hand, a name of what they write
+    /// about, or a picked word that is not one of the lattice data's
+    /// (a name, a symbol, a spelling of their own), or the kana when
+    /// that is the latest pick for the reading (the word left as typed
+    /// is no spelling the model could be right about). A word of the
+    /// lattice data that was picked is one the model has read: 隙 picked
+    /// for すき, こっちが好き is still for the model to say — and for the
+    /// words around: 明日は雨が降る, whatever was picked for あめ.
+    fn is_spoken_for(lattice: &Lattice, node: &Node) -> bool {
+        Self::is_word(lattice, node)
+            && (node.own
+                || node.topic
+                || (node.learned > 0.0 && node.origin != Origin::Data)
+                || (node.learned >= 1.0 && node.is_kana()))
+    }
+
+    /// The leader with one word respelled, for each of its words: the
+    /// cheapest other spellings the lattice has for the same stretch of
+    /// the reading.
+    fn respellings(&self, lattice: &Lattice, leader: &Path) -> Vec<String> {
+        let mut out = Vec::new();
+        for (at, node) in leader.nodes.iter().enumerate() {
+            if matches!(node.origin, Origin::Through | Origin::Kana) {
+                continue;
+            }
+            let mut others: Vec<&Node> = lattice
+                .words_at(node.start)
+                .iter()
+                .filter(|other| {
+                    other.end == node.end
+                        && other.surface != node.surface
+                        && other.origin != Origin::Kana
+                })
+                .collect();
+            others.sort_by_key(|other| other.cost - (other.learned * 8000.0) as i32);
+            let mut seen: Vec<&str> = Vec::new();
+            for other in others {
+                if seen.contains(&other.surface.as_str()) {
+                    continue;
+                }
+                seen.push(&other.surface);
+                let text: String = leader
+                    .nodes
+                    .iter()
+                    .enumerate()
+                    .map(|(i, n)| {
+                        if i == at {
+                            other.surface.as_str()
+                        } else {
+                            n.surface.as_str()
+                        }
+                    })
+                    .collect();
+                out.push(text);
+                if seen.len() >= RESPELLINGS_PER_WORD {
+                    break;
+                }
+            }
+        }
+        out
+    }
+
+    /// The kanji spelling that may take the place of a word the sentence
+    /// has in kana, and how far behind the model may put the sentence
+    /// with it: the cheapest spelling with kanji that is the same kind of
+    /// word, about as common as the kana, and not one the user turned
+    /// down.
+    ///
+    /// * A word that stands on its own and is common in kanji leads even
+    ///   unasked: within `COMMON_MARGIN` (いろんな → 色んな), the very
+    ///   commonest and those commoner in kanji than in kana within
+    ///   `TOP_MARGIN` (わたし → 私, なに → 何).
+    /// * `kanji_preference` is the user's own margin for every other word
+    ///   that stands on its own (できる → 出来る, きれい → 綺麗).
+    /// * Never a particle or an auxiliary (まで → 迄), nor a word that
+    ///   leans on another — a formal noun (こと, もの, ため) or an
+    ///   auxiliary verb or adjective (ていく, てくる, てください,
+    ///   てほしい): those are kana by convention, and written in kanji
+    ///   only by those who picked the kanji once (which is then remembered
+    ///   for every form, see `learned_weight`). Nor the kanji of
+    ///   `OLD_KANJI`, nor kana the user picked.
+    /// * The second half of a compound verb is the exception among the
+    ///   words that lean on another: 〜すぎる, 〜はじめる, 〜なおす right
+    ///   after a verb's stem, an adjective's or a noun (`prev`), not after
+    ///   て. Those are written both ways (食べ過ぎる, 読み始める), so
+    ///   `kanji_preference` is asked: the kanji of `COMPOUND_KANJI`.
+    ///
+    /// Up to `TWINS` spellings are named, the cheapest first: which of
+    /// them it is (もの: 物 or 者) the model says.
+    fn kanji_twins<'a>(
+        &self,
+        lattice: &'a Lattice,
+        node: &Node,
+        prev: Option<&Node>,
+        left: Edge,
+    ) -> Vec<(&'a Node, f32)> {
+        const TWINS: usize = 3;
+        /// How much dearer than the cheapest a spelling may be and still
+        /// be asked about.
+        const TWIN_SPREAD: i32 = 1500;
+        let data = &lattice.data;
+        let flags = data.flags(node.lid);
+        // An auxiliary cannot begin the input: kana the lattice took for
+        // one there (やすかった as 〜やすい) is the word that stands on its
+        // own (安かった), and that is the twin to look for.
+        // (A formal noun there — こと, もの, とき — is itself, in kana.)
+        let stands = flags & pos::BOUND != 0
+            && flags & pos::INFLECTS != 0
+            && node.start == 0
+            && left == Edge::Closed;
+        // The second half of a compound verb: a verb that leans on the
+        // stem right before it.
+        let compound = flags & pos::BOUND != 0
+            && !stands
+            && self.config.kanji_preference > 0.0
+            && data.feature(node.lid).starts_with("動詞,")
+            && prev.is_some_and(|prev| {
+                data.flags(prev.rid) & (pos::VERB | pos::ADJECTIVE | pos::NOUN) != 0
+            });
+        if node.origin != Origin::Data
+            || !node.is_kana()
+            || node.learned > 0.0
+            || flags & (pos::FUNCTION | pos::SYMBOL) != 0
+            || (flags & pos::BOUND != 0 && !stands && !compound)
+        {
+            return Vec::new();
+        }
+        let kind = |id: u16| -> String {
+            data.feature(id)
+                .split(',')
+                .take(if stands { 1 } else { 2 })
+                .collect::<Vec<_>>()
+                .join(",")
+        };
+        let wanted = kind(node.lid);
+        let mut twins: Vec<&Node> = lattice
+            .words_at(node.start)
+            .iter()
+            .filter(|twin| {
+                twin.end == node.end
+                    && twin.origin == Origin::Data
+                    && twin.learned >= 0.0
+                    && prefer::kanji_count(&twin.surface) > 0
+                    && (twin.cost - node.cost <= KANJI_TWIN_COST || stands)
+                    && kind(twin.lid) == wanted
+                    && (!stands || data.flags(twin.lid) & pos::CONTENT != 0)
+                    && !is_old_kanji(&twin.surface)
+                    && (!compound
+                        || twin
+                            .surface
+                            .chars()
+                            .next()
+                            .is_some_and(|c| COMPOUND_KANJI.contains(c)))
+            })
+            .collect();
+        twins.sort_by_key(|twin| twin.cost);
+        twins.dedup_by(|b, a| a.surface == b.surface);
+        twins.truncate(TWINS);
+        if let Some(cheapest) = twins.first().map(|twin| twin.cost) {
+            twins.retain(|twin| twin.cost - cheapest <= TWIN_SPREAD);
+        }
+        // Each with its own margin. One without a margin is named too,
+        // beside one that has it: the words around may hand it the
+        // other's (see `prefer_kanji`).
+        let twins: Vec<(&Node, f32)> = twins
+            .into_iter()
+            .map(|twin| (twin, self.twin_margin(data, node, twin, flags, stands)))
+            .collect();
+        if twins.iter().all(|(_, margin)| *margin <= 0.0) {
+            return Vec::new();
+        }
+        twins
+    }
+
+    /// How far behind the model may put a sentence with `twin` in place
+    /// of the kana `node` (see `kanji_twins`).
+    fn twin_margin(
+        &self,
+        data: &LatticeData,
+        node: &Node,
+        twin: &Node,
+        flags: u16,
+        stands: bool,
+    ) -> f32 {
+        /// Unasked: the dearest twin, the shortest reading, and the
+        /// margins.
+        const COMMON_COST: i32 = 2500;
+        const TOP_COST: i32 = 500;
+        const MIN_COMMON_CHARS: usize = 3;
+        const COMMON_MARGIN: f32 = 2.5;
+        const TOP_MARGIN: f32 = 4.0;
+        /// How much cheaper than the kana a twin is that is "the usual
+        /// spelling" whatever its length.
+        const COMMONER_BY: i32 = 1000;
+        let flags = if stands { data.flags(twin.lid) } else { flags };
+        let unasked = if flags & pos::CONTENT == 0 {
+            0.0
+        } else if node.cost - twin.cost >= COMMONER_BY {
+            // The kanji is the usual spelling and the kana the rare one
+            // (なに 2121 / 何 1094, わたし 2474 / 私 1263, あした 4339 /
+            // 明日 3087). The model writes such a word in kana after some
+            // sentences and in kanji after others, by 5 to 7 nats, for no
+            // reason a reader could name: `kanji_preference` is asked on
+            // top, for the same word to be written the same way.
+            return TOP_MARGIN + self.config.kanji_preference;
+        } else if node.end - node.start >= MIN_COMMON_CHARS {
+            match twin.cost {
+                // (As above: わたし 0 / 私 263 are both among the commonest
+                // words there are.)
+                cost if cost <= TOP_COST => return TOP_MARGIN + self.config.kanji_preference,
+                cost if cost <= COMMON_COST => COMMON_MARGIN,
+                _ => 0.0,
+            }
+        } else {
+            0.0
+        };
+        unasked.max(self.config.kanji_preference)
+    }
+
+    /// Rank the conversions of `reading` after `lctx`: the model's own
+    /// answers `beams` (best first; may be empty), the lattice's cheapest
+    /// sentences and the leader's respellings. `None` without the lattice
+    /// data.
+    pub(super) fn rank(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        beams: &[String],
+        purpose: Purpose,
+        judge: ModelRole,
+        use_learning: bool,
+    ) -> Option<Ranking> {
+        self.rank_between(reading, lctx, "", beams, purpose, judge, use_learning)
+    }
+
+    /// `rank`, for a reading with known text after it as well (`rctx`:
+    /// the phrases that follow the one being converted). Its words are
+    /// near the reading's last words, as those of `lctx` are near its
+    /// first (see `colloc`): あつい before 本 is 厚い.
+    #[allow(clippy::too_many_arguments)]
+    pub(super) fn rank_between(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        rctx: &str,
+        beams: &[String],
+        purpose: Purpose,
+        judge: ModelRole,
+        use_learning: bool,
+    ) -> Option<Ranking> {
+        let after_number = lctx.chars().next_back().is_some_and(is_digit);
+        let lattice = self.lattice_with(reading, use_learning, after_number)?;
+        let left = match purpose {
+            Purpose::Phrase { first: false, .. } => Edge::Closed,
+            _ => self.left_edge(lctx),
+        };
+        let right = match purpose {
+            Purpose::Space | Purpose::Phrase { last: true, .. } => Edge::Closed,
+            Purpose::Live | Purpose::Phrase { last: false, .. } => Edge::Open,
+        };
+        let weight = lattice_weight(reading.chars().count(), lctx.chars().count());
+        let before = if use_learning {
+            word_before(lctx)
+        } else {
+            String::new()
+        };
+        let drop_latin = !self.config.alphabet_candidates && conversion::has_kana(reading);
+        let wanted = |text: &str| !(drop_latin && conversion::is_unwanted_latin(reading, text));
+
+        // The pool: texts in the order they were found, each with the
+        // lattice's words for it.
+        let mut texts: Vec<String> = Vec::new();
+        let mut paths: HashMap<String, Option<Path>> = HashMap::new();
+        for beam in beams {
+            if wanted(beam) && !texts.contains(beam) {
+                paths.insert(beam.clone(), lattice.price(beam, left, right));
+                texts.push(beam.clone());
+            }
+        }
+        let count = match purpose {
+            Purpose::Space | Purpose::Phrase { .. } => SPACE_PATHS,
+            Purpose::Live => live_paths(reading.chars().count()),
+        };
+        let cheapest = lattice.nbest(left, right, count);
+        // The lattice's cut with the model's words: where the model's
+        // first answer has a word over the very kana of a word of the
+        // lattice's cheapest sentence, that sentence with the model's
+        // word. The model picks words by what the text is about (漢字,
+        // where the lattice knows only that 感じ is commoner) and loses
+        // its way in how a long reading is cut (とうちたいのに →
+        // 倒置帯の2): each has what the other lacks.
+        if let (Some(Some(model)), Some(first)) = (
+            beams.first().map(|beam| paths.get(beam)?.as_ref()),
+            cheapest.first(),
+        ) {
+            // Letters and digits the model wrote for a stretch of kana
+            // (えむあいしっくす → MI6) are its word for that stretch too,
+            // where the lattice's sentence has a word end on both sides.
+            let latin = |word: &&Node| {
+                word.origin == Origin::Guess
+                    && word.surface.chars().all(|c| c.is_ascii_alphanumeric())
+                    && first.nodes.iter().any(|n| n.start == word.start)
+                    && first.nodes.iter().any(|n| n.end == word.end)
+            };
+            let mut differs = false;
+            let mut merged = String::new();
+            let mut skip_to = 0;
+            for node in &first.nodes {
+                if node.start < skip_to {
+                    continue;
+                }
+                if let Some(word) = model
+                    .nodes
+                    .iter()
+                    .filter(latin)
+                    .find(|w| w.start == node.start)
+                {
+                    merged.push_str(&word.surface);
+                    skip_to = word.end;
+                    continue;
+                }
+                let word = model.nodes.iter().find(|word| {
+                    word.start == node.start
+                        && word.end == node.end
+                        && word.surface != node.surface
+                        && !matches!(word.origin, Origin::Guess | Origin::Kana)
+                        && lattice.data.flags(node.lid) & pos::FUNCTION == 0
+                });
+                differs |= word.is_some();
+                merged.push_str(word.map_or(node.surface.as_str(), |word| word.surface.as_str()));
+            }
+            if differs && wanted(&merged) && !texts.contains(&merged) {
+                paths.insert(merged.clone(), lattice.price(&merged, left, right));
+                texts.push(merged);
+            }
+        }
+        for path in cheapest {
+            let text = path.text();
+            if wanted(&text) && !texts.contains(&text) {
+                texts.push(text.clone());
+                paths.insert(text, Some(path));
+            }
+        }
+        if texts.is_empty() {
+            return None;
+        }
+        let around = self.colloc_context(lctx, rctx);
+        // Nothing before the reading, or the end of a sentence, a comma,
+        // a bracket: what is typed begins there. (A phrase taken out of
+        // the middle of a conversion does not.)
+        let starts_sentence =
+            left == Edge::Closed && !matches!(purpose, Purpose::Phrase { first: false, .. });
+        // The first answers with a word replaced by the namesake the
+        // words around it go with (あつい本: 熱い → 厚い): asked about
+        // right after the first answer, whatever the budget.
+        let offered = match purpose {
+            Purpose::Live => texts.len(),
+            _ => 2,
+        };
+        let namesakes: Vec<String> = texts
+            .iter()
+            .take(offered)
+            .filter_map(|text| paths.get(text).and_then(Option::as_ref))
+            .flat_map(|path| self.colloc_swaps(&lattice, path, &around))
+            .collect();
+        let mut added = 0;
+        for text in namesakes {
+            if wanted(&text) && !texts.contains(&text) {
+                paths.insert(text.clone(), lattice.price(&text, left, right));
+                texts.insert((1 + added).min(texts.len()), text);
+                added += 1;
+            }
+        }
+        // The first answers with the user's own spellings in them, and
+        // the answers that have a word of the user's own with the word
+        // the model would be asked about in its place (see
+        // `learned_variants`, `vouch_for_user_words`).
+        if use_learning {
+            let first: Vec<(usize, Path)> = texts
+                .iter()
+                .enumerate()
+                .take(offered.max(2))
+                .filter_map(|(at, text)| Some((at, paths.get(text)?.clone()?)))
+                .collect();
+            let mut inserted = 0;
+            for (at, path) in first {
+                let mut more = self.learned_variants(&lattice, &path, &before);
+                more.extend(Self::without_own_words(&lattice, &path));
+                for text in more {
+                    if wanted(&text) && !texts.contains(&text) {
+                        paths.insert(text.clone(), lattice.price(&text, left, right));
+                        texts.insert((at + 1 + inserted).min(texts.len()), text);
+                        inserted += 1;
+                    }
+                }
+            }
+            added += inserted;
+        }
+        // What may be scored: about SCORE_BUDGET_CHARS characters in all.
+        let budget = added
+            + match purpose {
+                Purpose::Space | Purpose::Phrase { .. } => (prefer::SCORE_BUDGET_CHARS
+                    / reading.chars().count().max(1))
+                .clamp(prefer::MIN_SCORED, prefer::MAX_SCORED),
+                Purpose::Live => count + 2,
+            };
+
+        // The kanji twins of the first answers' kana words are asked about
+        // in the same model call as the answers themselves: `prefer_kanji`
+        // then finds them scored, and a keystroke costs one call, not two.
+        let ahead = match purpose {
+            Purpose::Live => texts.len(),
+            _ => 2,
+        };
+        let twins: Vec<String> = texts
+            .iter()
+            .take(ahead)
+            .filter_map(|text| paths.get(text).and_then(Option::as_ref))
+            .flat_map(|path| self.twin_swaps(&lattice, path, left, right))
+            .map(|(text, _, _, _)| text)
+            .filter(|text| !texts.contains(text))
+            .collect();
+
+        let mut scores: HashMap<String, f32> = HashMap::new();
+        let mut list: Vec<Ranked> = Vec::new();
+        let rounds = match purpose {
+            Purpose::Space | Purpose::Phrase { .. } => RESPELL_ROUNDS,
+            Purpose::Live => 0,
+        };
+        for round in 0..=rounds {
+            // Live conversion with one answer everybody agrees on needs
+            // no judge.
+            let agreed = purpose == Purpose::Live && texts.len() == 1 && twins.is_empty();
+            let mut ask: Vec<&str> = texts
+                .iter()
+                .filter(|text| !scores.contains_key(*text))
+                .take(budget.saturating_sub(scores.len()))
+                .map(String::as_str)
+                .collect();
+            let own = ask.len();
+            if round == 0 {
+                ask.extend(twins.iter().map(String::as_str));
+            }
+            if !ask.is_empty() && !agreed {
+                match self.model_scores_from(judge, reading, lctx, &ask) {
+                    Some(found) => {
+                        for (text, score) in ask.iter().take(own).zip(found) {
+                            scores.insert(text.to_string(), score);
+                        }
+                    }
+                    // The model could not be asked (it is resting, or
+                    // still loading): what it said before still counts.
+                    None => {
+                        for text in ask.iter().take(own) {
+                            if let Some(found) =
+                                self.model_scores_from(judge, reading, lctx, &[*text])
+                            {
+                                scores.insert(text.to_string(), found[0]);
+                            }
+                        }
+                    }
+                }
+            }
+            let vouched = Self::vouch_for_user_words(&lattice, &texts, &paths, &scores, false);
+            let plain = Self::vouch_for_user_words(&lattice, &texts, &paths, &scores, true);
+            list = self.weigh(
+                &lattice,
+                &texts,
+                &paths,
+                &vouched,
+                &plain,
+                &before,
+                &around,
+                use_learning,
+                weight,
+                starts_sentence,
+            );
+            Self::prefer_commoner(&mut list);
+            if round == rounds {
+                break;
+            }
+            // The other spellings of the leader's words get their turn.
+            let Some(leader) = list.first().and_then(|first| first.path.clone()) else {
+                break;
+            };
+            let mut added = false;
+            // And the kanji twins of the kana words of the sentences
+            // next to it: お前何しに来たの is not a respelling of the
+            // leader, and it must be there to be picked.
+            let twins_of_others: Vec<String> = list
+                .iter()
+                .skip(1)
+                .take(TWINNED_OTHERS)
+                .filter_map(|ranked| ranked.path.as_ref())
+                .flat_map(|path| self.twin_swaps(&lattice, path, left, right))
+                .map(|(text, _, _, _)| text)
+                .collect();
+            for text in self
+                .respellings(&lattice, &leader)
+                .into_iter()
+                .chain(twins_of_others)
+            {
+                if wanted(&text) && !texts.contains(&text) {
+                    paths.insert(text.clone(), lattice.price(&text, left, right));
+                    texts.push(text);
+                    added = true;
+                }
+            }
+            if !added {
+                break;
+            }
+        }
+        let list = self.prefer_kanji(
+            &lattice, left, right, list, reading, lctx, judge, &before, &around, weight,
+        );
+        Some(Ranking {
+            lattice,
+            left,
+            right,
+            list,
+        })
+    }
+
+    /// The model's scores, with the user's words spoken for.
+    ///
+    /// The model has never seen a word like 胡桃 read ふーたお, so it
+    /// scores a sentence with it far below its own guess フータオ — a
+    /// spelling it made up for kana no dictionary knows. That guess is no
+    /// evidence against the word a user dictionary has for exactly those
+    /// kana: a sentence with such a word counts as much as the same
+    /// sentence with the made-up spelling in its place. (Where the
+    /// dictionaries do know words for the kana — うらやましかった,
+    /// registered as a character's name — the model's verdict stands.)
+    ///
+    /// A word that is the user's own (`is_spoken_for`) is spoken for against
+    /// any other word of its kind over the same stretch: 甚爾 is 27 nats
+    /// behind 当時 to a model that has never read the name, and no bonus
+    /// for a pick would ever make up for that. What the model thinks of
+    /// the sentence around the word still counts — and of whether a word
+    /// stands there at all: against the same kana cut into other words
+    /// (ちりょうして as 治療・して, not ち・量・して) nothing is spoken for.
+    ///
+    /// With `new_words_only`, only the words no dictionary has over
+    /// their stretch are spoken for: the scores by which a way of
+    /// cutting the reading stands among the other ways (see `weigh`).
+    fn vouch_for_user_words(
+        lattice: &Lattice,
+        texts: &[String],
+        paths: &HashMap<String, Option<Path>>,
+        scores: &HashMap<String, f32>,
+        new_words_only: bool,
+    ) -> HashMap<String, f32> {
+        let path_of = |text: &String| paths.get(text).and_then(Option::as_ref);
+        let is_owned = |n: &Node| Self::is_spoken_for(lattice, n) && !n.fresh;
+        let is_user_word = |n: &Node| {
+            (n.origin == Origin::User && n.end - n.start >= MIN_USER_WORD_CHARS)
+                || (n.fresh && Self::is_spoken_for(lattice, n))
+        };
+        let mut vouched = scores.clone();
+        for text in texts {
+            let Some(path) = path_of(text) else {
+                continue;
+            };
+            // A word the user registered by hand, or one of what they
+            // write about, for kana that no other dictionary has one
+            // word for (無量空処) is spoken for against any way to cut
+            // those kana (無料・空所): it is in that dictionary for
+            // exactly this. (Not a word of the other user dictionaries:
+            // those come by the ten thousand, and one of them reads
+            // うらやましかった.)
+            let registered = |n: &Node| n.fresh && (n.own || n.topic);
+            // (start, end, the user's own, its kind, registered)
+            let spans: Vec<(usize, usize, bool, u8, bool)> = path
+                .nodes
+                .iter()
+                .filter(|n| (is_owned(n) && !new_words_only) || is_user_word(n))
+                .map(|n| (n.start, n.end, is_owned(n), lattice.kind(n), registered(n)))
+                .collect();
+            if spans.is_empty() {
+                continue;
+            }
+            let inside = |n: &Node| {
+                spans
+                    .iter()
+                    .any(|(s, e, _, _, _)| n.start >= *s && n.end <= *e)
+            };
+            let outside = |path: &Path| -> Option<Vec<(usize, usize, String)>> {
+                let mut rest = Vec::new();
+                for n in &path.nodes {
+                    if inside(n) {
+                        continue;
+                    }
+                    // A word across the edge of a span: no match.
+                    if spans
+                        .iter()
+                        .any(|(s, e, _, _, _)| n.start < *e && n.end > *s)
+                    {
+                        return None;
+                    }
+                    rest.push((n.start, n.end, n.surface.clone()));
+                }
+                Some(rest)
+            };
+            let Some(mine) = outside(path) else {
+                continue;
+            };
+            let best = texts
+                .iter()
+                .filter(|other| *other != text)
+                .filter_map(|other| Some((path_of(other)?, *scores.get(other)?)))
+                .filter(|(other, _)| {
+                    // The same sentence around the spans; in the span of
+                    // a word of the user's own, one other word of its
+                    // kind; in the span of a word only the user's
+                    // dictionaries have, kana no dictionary has a word
+                    // for.
+                    outside(other).as_ref() == Some(&mine)
+                        && spans.iter().all(|(s, e, owned, kind, registered)| {
+                            let mut within =
+                                other.nodes.iter().filter(|n| n.start >= *s && n.end <= *e);
+                            if *registered {
+                                return within.all(|n| !Self::is_spoken_for(lattice, n));
+                            }
+                            if *owned {
+                                return within.next().is_some_and(|n| {
+                                    n.start == *s
+                                        && n.end == *e
+                                        && lattice.kind(n) == *kind
+                                        && !is_owned(n)
+                                });
+                            }
+                            // (A spelling the user picked for a piece
+                            // of the kana — がん → ガン inside らせんがん
+                            // — is no dictionary's word for them
+                            // either.)
+                            let mut unknown = false;
+                            let all = within.all(|n| {
+                                unknown |= matches!(
+                                    n.origin,
+                                    Origin::Guess | Origin::Kana | Origin::Learned
+                                );
+                                n.origin != Origin::User
+                            });
+                            all && unknown
+                        })
+                })
+                .map(|(_, score)| score)
+                .fold(
+                    scores.get(text).copied().unwrap_or(f32::NEG_INFINITY),
+                    f32::max,
+                );
+            if best.is_finite() {
+                vouched.insert(text.clone(), best);
+            }
+        }
+        vouched
+    }
+
+    /// Order the pool by the sum of model, lattice and learning record.
+    /// A sentence the model was not asked about (over the budget, or no
+    /// model) is ranked below the asked ones by the lattice alone.
+    #[allow(clippy::too_many_arguments)]
+    fn weigh(
+        &self,
+        lattice: &Lattice,
+        texts: &[String],
+        paths: &HashMap<String, Option<Path>>,
+        scores: &HashMap<String, f32>,
+        plain: &HashMap<String, f32>,
+        before: &str,
+        around: &Around,
+        use_learning: bool,
+        weight: f32,
+        starts_sentence: bool,
+    ) -> Vec<Ranked> {
+        let begins_with_particle =
+            |path: &Path| starts_sentence && Self::begins_with_particle(lattice, path, false);
+        let cheapest = paths
+            .values()
+            .flatten()
+            .map(|path| path.cost)
+            .min()
+            .unwrap_or(0);
+        // What the model would hardly say worse of a sentence it was not
+        // asked about.
+        let floor = scores.values().copied().fold(f32::INFINITY, f32::min);
+        let unknown = if floor.is_finite() { floor - 6.0 } else { 0.0 };
+        // What the collocation data says about each sentence.
+        let known: Vec<(&String, &Path)> = paths
+            .iter()
+            .filter_map(|(text, path)| Some((text, path.as_ref()?)))
+            .collect();
+        let says = self.colloc_scores(
+            lattice,
+            &known.iter().map(|(_, path)| *path).collect::<Vec<_>>(),
+            &known
+                .iter()
+                .map(|(text, _)| scores.get(*text).copied())
+                .collect::<Vec<_>>(),
+            around,
+        );
+        let says: HashMap<&String, f32> = known.iter().map(|(text, _)| *text).zip(says).collect();
+        let mut list: Vec<Ranked> = texts
+            .iter()
+            .map(|text| {
+                let path = paths.get(text).cloned().flatten();
+                let prior = match &path {
+                    Some(path) => -weight * (path.cost - cheapest) as f32 / 500.0,
+                    None => -UNALIGNED,
+                };
+                // Without any model the lattice decides alone, in full.
+                let prior = match (&path, scores.is_empty()) {
+                    (Some(path), true) => -((path.cost - cheapest) as f32) / 500.0,
+                    _ => prior,
+                } - match &path {
+                    Some(path) if begins_with_particle(path) => LEADING_PARTICLE,
+                    _ => 0.0,
+                };
+                let (inside, across) = path
+                    .as_ref()
+                    .filter(|_| use_learning)
+                    .map_or((0.0, 0.0), |path| self.user_score(lattice, path, before));
+                let colloc = says.get(text).copied().unwrap_or(0.0);
+                let model = scores.get(text).copied();
+                let base = model.unwrap_or(unknown) + prior + colloc;
+                Ranked {
+                    text: text.clone(),
+                    // (`inside` is settled among the sentences cut alike,
+                    // below.)
+                    score: base + inside,
+                    model,
+                    path,
+                    prior,
+                    user: across,
+                    colloc,
+                    base,
+                }
+            })
+            .collect();
+        // The spellings the user prefers are weighed among the sentences
+        // that are cut into the same words of the same kinds — a family.
+        // The best of a family stands among the other families exactly
+        // where the family's best sentence would stand without the
+        // learning record; the others of the family follow it by what
+        // they are behind. So the record says how a word is written, and
+        // never that a word is there: ちりょうして is 治療して to the model
+        // and the lattice, and that 量 was picked for りょう three times
+        // does not make it ち量して.
+        let family = |ranked: &Ranked| -> Option<Family> {
+            ranked.path.as_ref().map(|path| {
+                path.nodes
+                    .iter()
+                    .map(|n| (n.start, n.end, lattice.kind(n)))
+                    .collect()
+            })
+        };
+        let families: Vec<Option<Family>> = list.iter().map(family).collect();
+        // (Where a family stands is said without speaking for the
+        // user's spellings: `plain` has the model's own scores for
+        // those, and speaks only for the words no dictionary has.)
+        let mut standing: HashMap<&Family, (f32, f32)> = HashMap::new();
+        for (ranked, family) in list.iter().zip(&families) {
+            if let Some(family) = family {
+                let entry = standing
+                    .entry(family)
+                    .or_insert((f32::NEG_INFINITY, f32::NEG_INFINITY));
+                let unspoken = plain.get(&ranked.text).copied().unwrap_or(unknown)
+                    + ranked.prior
+                    + ranked.colloc;
+                entry.0 = entry.0.max(unspoken);
+                entry.1 = entry.1.max(ranked.score);
+            }
+        }
+        let settled: Vec<f32> = list
+            .iter()
+            .zip(&families)
+            .map(
+                |(ranked, family)| match family.as_ref().and_then(|f| standing.get(f)) {
+                    // (A family of sentences that all have a spelling the
+                    // user turned down stands where it stood, and each of
+                    // them behind that by what was turned down.)
+                    Some((best_base, best)) => best_base + (ranked.score - best.max(*best_base)),
+                    None => ranked.score,
+                },
+            )
+            .collect();
+        for (ranked, settled) in list.iter_mut().zip(settled) {
+            let inside = ranked.score - ranked.base;
+            ranked.score = settled + ranked.user;
+            ranked.user += inside;
+        }
+        list.sort_by(|a, b| b.score.total_cmp(&a.score));
+        list
+    }
+
+    /// A very rare word gives way to a far commoner one with the same
+    /// reading when the model does not insist: the model's score for a
+    /// word it has hardly seen is noise (きょうじゅうに → 凶獣に ahead of
+    /// 今日中に by 3 nats). Only where the two sentences differ in that one
+    /// word, and never against a word the user picked or registered.
+    fn prefer_commoner(list: &mut Vec<Ranked>) {
+        /// The cost from which a word is "very rare", how much cheaper the
+        /// other must be, and how far the model may put it behind.
+        const RARE_COST: i32 = 8000;
+        const COMMONER_GAIN: i32 = 3000;
+        const COMMONER_MARGIN: f32 = 3.5;
+        for _ in 0..3 {
+            let Some(leader) = list.first() else {
+                return;
+            };
+            let (Some(path), Some(model)) = (&leader.path, leader.model) else {
+                return;
+            };
+            let found = list.iter().enumerate().skip(1).find(|(_, other)| {
+                let (Some(theirs), Some(score)) = (&other.path, other.model) else {
+                    return false;
+                };
+                if score < model - COMMONER_MARGIN || theirs.nodes.len() != path.nodes.len() {
+                    return false;
+                }
+                let mut differing = path.nodes.iter().zip(&theirs.nodes).filter(|(a, b)| {
+                    a.surface != b.surface || a.start != b.start || a.end != b.end
+                });
+                match (differing.next(), differing.next()) {
+                    (Some((rare, common)), None) => {
+                        rare.start == common.start
+                            && rare.end == common.end
+                            && rare.cost >= RARE_COST
+                            && rare.cost - common.cost >= COMMONER_GAIN
+                            && rare.learned <= 0.0
+                            && rare.origin != Origin::User
+                    }
+                    _ => false,
+                }
+            });
+            let Some((at, _)) = found else {
+                return;
+            };
+            let mut commoner = list.remove(at);
+            commoner.score = commoner.score.max(list[0].score);
+            list.insert(0, commoner);
+        }
+    }
+
+    /// `path` with one kana word written as its kanji twin, for each word
+    /// that has one (`kanji_twins`): the sentence, the twin's margin and
+    /// which word of the path it stands for.
+    ///
+    /// A stretch of kana may be cut into other words than the ones meant
+    /// (なにがしたいの as なにがし・たい・の, the cheapest way to read those
+    /// kana as they stand): the nouns in kana that the lattice has inside
+    /// such a stretch, before a particle or at its end, are looked at
+    /// too, where the sentence with the twin
+    /// costs no more than `RUN_SWAP_COST` over the path — the `RUN_SWAPS`
+    /// cheapest of them.
+    fn twin_swaps(
+        &self,
+        lattice: &Lattice,
+        path: &Path,
+        left: Edge,
+        right: Edge,
+    ) -> Vec<(String, f32, usize, bool)> {
+        const RUN_SWAPS: usize = 4;
+        /// (なにこれ is a word of its own, 1039 cheaper than 何・これ; so
+        /// is なにしてんの to a dictionary of phrases, 2479 cheaper than
+        /// 何・し・てん・の. `prefer_kanji` weighs the price.)
+        const RUN_SWAP_COST: i32 = 3000;
+        /// The shortest word looked at inside a stretch of kana: one kana
+        /// is a noun's reading in any text (し: 市, 氏, 師, 死).
+        const MIN_RUN_WORD_CHARS: usize = 2;
+        let mut out = Vec::new();
+        for (at, node) in path.nodes.iter().enumerate() {
+            let prev = at.checked_sub(1).map(|i| &path.nodes[i]);
+            for (twin, margin) in self.kanji_twins(lattice, node, prev, left) {
+                let text: String = path
+                    .nodes
+                    .iter()
+                    .enumerate()
+                    .map(|(i, n)| {
+                        if i == at {
+                            twin.surface.as_str()
+                        } else {
+                            n.surface.as_str()
+                        }
+                    })
+                    .collect();
+                out.push((text, margin, at, false));
+            }
+        }
+        // (No sentence begins with a particle or an auxiliary: な・西・に.)
+        if left == Edge::Closed {
+            out.retain(|(text, _, _, _)| {
+                lattice
+                    .price(text, left, right)
+                    .is_none_or(|priced| !Self::begins_with_particle(lattice, &priced, true))
+            });
+        }
+        let as_typed = |n: &Node| {
+            n.is_kana()
+                && n.surface
+                    .chars()
+                    .eq(lattice.r[n.start..n.end].iter().copied())
+        };
+        let text: Vec<char> = path.nodes.iter().flat_map(|n| n.surface.chars()).collect();
+        let mut inner: Vec<(i32, String, f32, usize)> = Vec::new();
+        let (mut i, mut offset) = (0, 0);
+        while i < path.nodes.len() {
+            if !as_typed(&path.nodes[i]) {
+                offset += path.nodes[i].surface.chars().count();
+                i += 1;
+                continue;
+            }
+            let first = i;
+            while i < path.nodes.len() && as_typed(&path.nodes[i]) {
+                i += 1;
+            }
+            let (from, to) = (path.nodes[first].start, path.nodes[i - 1].end);
+            for start in from..to {
+                for word in lattice.words_at(start) {
+                    let cut_there = path.nodes[first..i]
+                        .iter()
+                        .any(|n| n.start == word.start && n.end == word.end);
+                    // (Not where the path has a particle or an auxiliary:
+                    // もの・はいらん is not もの・入らん.)
+                    // (A "particle" that begins the text is none: な of
+                    // な・にし・に is the beginning of なに.)
+                    let on_function = path.nodes[first..i].iter().any(|n| {
+                        n.start <= start
+                            && start < n.end
+                            && lattice.data.flags(n.lid) & pos::FUNCTION != 0
+                            && !(n.start == 0 && left == Edge::Closed)
+                    });
+                    if word.end > to
+                        || cut_there
+                        || !as_typed(word)
+                        || word.end - word.start < MIN_RUN_WORD_CHARS
+                    {
+                        continue;
+                    }
+                    for (twin, margin) in self.kanji_twins(lattice, word, None, left) {
+                        // (The words nearly always written in kanji —
+                        // 何, 私 — are looked for even there: お前・な・
+                        // にし・に is お前・何・し・に.)
+                        if margin <= 0.0 || (on_function && margin <= self.config.kanji_preference)
+                        {
+                            continue;
+                        }
+                        let swapped: String = text[..offset + (start - from)]
+                            .iter()
+                            .copied()
+                            .chain(twin.surface.chars())
+                            .chain(text[offset + (word.end - from)..].iter().copied())
+                            .collect();
+                        let Some(priced) = lattice.price(&swapped, left, right) else {
+                            continue;
+                        };
+                        // The twin as a word of its own there: a noun, with
+                        // a particle or nothing after it (かわいそうな is
+                        // not 可愛・そうな) — a pronoun also right before
+                        // another word, as people talk: 何してるの, 何それ.
+                        let pronoun = lattice.data.feature(twin.lid).contains("代名詞");
+                        let stands_free = |next: Option<&Node>| {
+                            next.is_none_or(|next| {
+                                let flags = lattice.data.flags(next.lid);
+                                (flags & pos::FUNCTION != 0 && flags & pos::INFLECTS == 0)
+                                    || (pronoun
+                                        && next.origin == Origin::Data
+                                        && flags & pos::CONTENT != 0)
+                            })
+                        };
+                        let has_twin = lattice.data.flags(twin.lid) & pos::NOUN != 0
+                            && priced.nodes.iter().enumerate().any(|(k, n)| {
+                                n.start == start
+                                    && n.end == word.end
+                                    && n.surface == twin.surface
+                                    && stands_free(priced.nodes.get(k + 1))
+                            });
+                        if has_twin
+                            && priced.cost <= path.cost.saturating_add(RUN_SWAP_COST)
+                            && !(left == Edge::Closed
+                                && Self::begins_with_particle(lattice, &priced, true))
+                        {
+                            // (A key of its own for the stretch, past the
+                            // path's words.)
+                            let key = path.nodes.len() + start * (lattice.r.len() + 1) + word.end;
+                            inner.push((priced.cost, swapped, margin, key));
+                        }
+                    }
+                }
+            }
+            offset += to - from;
+        }
+        // The spellings with the widest margin first (the commonest
+        // words: 何, 私), then the cheapest sentences.
+        inner.sort_by(|a, b| {
+            b.2.total_cmp(&a.2)
+                .then_with(|| a.0.cmp(&b.0))
+                .then_with(|| a.1.cmp(&b.1))
+        });
+        let mut taken: Vec<&str> = Vec::new();
+        for (_, text, margin, key) in &inner {
+            if taken.len() >= RUN_SWAPS {
+                break;
+            }
+            if !taken.contains(&text.as_str()) && !out.iter().any(|(known, _, _, _)| known == text)
+            {
+                taken.push(text);
+                out.push((text.clone(), *margin, *key, true));
+            }
+        }
+        out
+    }
+
+    /// Where the leader has a word in kana whose kanji spelling
+    /// (`kanji_twins`) makes a sentence the model puts at most that
+    /// spelling's margin behind, the kanji spelling leads.
+    #[allow(clippy::too_many_arguments)]
+    fn prefer_kanji(
+        &mut self,
+        lattice: &Lattice,
+        left: Edge,
+        right: Edge,
+        mut list: Vec<Ranked>,
+        reading: &str,
+        lctx: &str,
+        judge: ModelRole,
+        before: &str,
+        around: &Around,
+        weight: f32,
+    ) -> Vec<Ranked> {
+        for _ in 0..MAX_KANJI_SWAPS {
+            let Some(leader) = list.first().cloned() else {
+                break;
+            };
+            let Some(path) = leader.path.as_ref() else {
+                break;
+            };
+            let swaps = self.twin_swaps(lattice, path, left, right);
+            if swaps.is_empty() {
+                break;
+            }
+            let ask: Vec<&str> = std::iter::once(leader.text.as_str())
+                .chain(swaps.iter().map(|(text, _, _, _)| text.as_str()))
+                .collect();
+            let Some(found) = self.model_scores_from(judge, reading, lctx, &ask) else {
+                break;
+            };
+            let model = found[0];
+            // Only the model's opinion is compared where the two
+            // sentences differ in one word's spelling, which the lattice
+            // prices the same within `KANJI_TWIN_COST`. A twin found
+            // inside a stretch of kana cuts the kana into other words:
+            // there the lattice has its say as in the ranking (`weigh`).
+            struct Twin<'a> {
+                text: &'a String,
+                score: f32,
+                margin: f32,
+                /// Which word of the leader it stands for.
+                at: usize,
+                path: Option<Path>,
+            }
+            let twins: Vec<Twin> = swaps
+                .iter()
+                .zip(found[1..].iter().copied())
+                .map(|((text, margin, at, inner), score)| {
+                    let priced = lattice.price(text, left, right);
+                    // A twin found inside a stretch of kana cuts the
+                    // kana into other words than the leader's (なにしに,
+                    // still being typed, is な・にし・に to the lattice,
+                    // and 何 belongs to another cut): its sentence is
+                    // weighed with the lattice's price for it, as in the
+                    // ranking.
+                    let recut = match (&priced, inner) {
+                        (Some(priced), true) => weight * (path.cost - priced.cost) as f32 / 500.0,
+                        _ => 0.0,
+                    };
+                    Twin {
+                        text,
+                        score: score + recut,
+                        margin: *margin,
+                        at: *at,
+                        path: priced,
+                    }
+                })
+                .collect();
+            // Which of several kanji it is (かみ: 髪 or 紙), the words
+            // around say with the model: what they say about each twin,
+            // next to the other twins and the sentences of the list.
+            let empty = Path {
+                nodes: Vec::new(),
+                cost: 0,
+            };
+            let words: Vec<&Path> = twins
+                .iter()
+                .map(|twin| twin.path.as_ref().unwrap_or(&empty))
+                .chain(list.iter().filter_map(|known| known.path.as_ref()))
+                .collect();
+            let asked: Vec<Option<f32>> = twins
+                .iter()
+                .map(|twin| Some(twin.score))
+                .chain(
+                    list.iter()
+                        .filter(|known| known.path.is_some())
+                        .map(|known| known.model),
+                )
+                .collect();
+            let says = self.colloc_scores(lattice, &words, &asked, around);
+            // A kanji they speak against does not take the kana's place:
+            // its margin goes to the twins of the same word they do not
+            // speak against. かく is 書く to the model by margin enough;
+            // after 絵を it is 描く, common enough or not to have a margin
+            // of its own.
+            let handed = |at: usize| -> f32 {
+                twins
+                    .iter()
+                    .zip(&says)
+                    .filter(|(twin, says)| {
+                        twin.at == at
+                            && twin.margin > 0.0
+                            && twin.score >= model - twin.margin
+                            && **says < 0.0
+                    })
+                    .map(|(twin, _)| twin.margin)
+                    .fold(0.0, f32::max)
+            };
+            let margins: Vec<f32> = twins
+                .iter()
+                .zip(&says)
+                .map(|(twin, says)| {
+                    if *says < 0.0 {
+                        twin.margin
+                    } else {
+                        twin.margin.max(handed(twin.at))
+                    }
+                })
+                .collect();
+            let passing: Vec<(Twin, f32)> = twins
+                .into_iter()
+                .zip(says)
+                .zip(margins)
+                .filter(|((twin, says), margin)| {
+                    *margin > 0.0 && twin.score + *says >= model - *margin
+                })
+                .map(|((twin, says), _)| (twin, says))
+                .collect();
+            let Some((text, score, path)) = passing
+                .into_iter()
+                .max_by(|a, b| (a.0.score + a.1).total_cmp(&(b.0.score + b.1)))
+                .map(|(twin, _)| (twin.text, twin.score, twin.path))
+            else {
+                break;
+            };
+            let (inside, across) = path
+                .as_ref()
+                .map_or((0.0, 0.0), |path| self.user_score(lattice, path, before));
+            let user = inside + across;
+            list.retain(|known| known.text != *text);
+            list.insert(
+                0,
+                Ranked {
+                    text: text.clone(),
+                    // It leads: at least the old leader's rank.
+                    score: leader.score.max(score + leader.prior + user),
+                    model: Some(score),
+                    path,
+                    prior: leader.prior,
+                    user,
+                    colloc: leader.colloc,
+                    base: leader.base.max(score + leader.prior + leader.colloc),
+                },
+            );
+        }
+        list
+    }
+
+    /// The ranked sentences worth listing: the leader; the leader with
+    /// one word respelled (a real homophone) unless the sum puts it
+    /// `RESPELLING_GAP` behind; and any other sentence within `LIST_GAP`.
+    ///
+    /// Not one that is a word cut in two where no one would cut it: a
+    /// word of one kana that stands on its own, right next to another
+    /// such word and not where the leader has one (いらん as い・欄, い・卵:
+    /// each a word, together nothing). How far behind such a sentence is
+    /// depends on how sure the model is of the leader, and after an odd
+    /// context it is not far enough.
+    pub(super) fn listed(ranking: &Ranking) -> Vec<&Ranked> {
+        Self::listed_within(ranking, RESPELLING_GAP)
+    }
+
+    /// `listed`, for the candidates of one phrase: there a respelling is
+    /// what the list is for (あしたの: 明日の, 朝の, 芦田の), and it may be
+    /// `PHRASE_RESPELLING_GAP` behind.
+    pub(super) fn listed_for_phrase(ranking: &Ranking) -> Vec<&Ranked> {
+        Self::listed_within(ranking, PHRASE_RESPELLING_GAP)
+    }
+
+    fn listed_within(ranking: &Ranking, respelling_gap: f32) -> Vec<&Ranked> {
+        let Some(leader) = ranking.list.first() else {
+            return Vec::new();
+        };
+        let respells = |other: &Ranked| match (&leader.path, &other.path) {
+            (Some(a), Some(b)) => {
+                a.nodes.len() == b.nodes.len()
+                    && a.nodes
+                        .iter()
+                        .zip(&b.nodes)
+                        .all(|(x, y)| x.start == y.start && x.end == y.end)
+                    && a.nodes
+                        .iter()
+                        .zip(&b.nodes)
+                        .filter(|(x, y)| x.surface != y.surface)
+                        .count()
+                        == 1
+            }
+            _ => false,
+        };
+        // How far behind: without what the learning record adds. A word
+        // the user picked puts its sentence 8 nats ahead, and the others
+        // are no worse candidates for that (こくせん: 黒閃 first, 国選 still
+        // listed).
+        let base = |ranked: &Ranked| ranked.base;
+        let top = ranking
+            .list
+            .iter()
+            .map(base)
+            .fold(f32::NEG_INFINITY, f32::max);
+        let lattice = &ranking.lattice;
+        let stands = |n: &Node| match n.origin {
+            Origin::Through => false,
+            Origin::Kana => true,
+            _ => lattice.data.flags(n.lid) & (pos::FUNCTION | pos::SYMBOL | pos::NUMBER) == 0,
+        };
+        let splinter = |other: &Ranked| {
+            let Some(path) = &other.path else {
+                return false;
+            };
+            // (A verb's one kana is a word wherever it stands: 何・し・に.)
+            let inflects = |n: &Node| {
+                n.origin == Origin::Data && lattice.data.flags(n.lid) & pos::INFLECTS != 0
+            };
+            // (Where the leader has a word of one kana that is no verb:
+            // its し, the verb, does not make なに・市・に a sentence.)
+            let in_leader = |n: &Node| {
+                leader.path.as_ref().is_some_and(|path| {
+                    path.nodes
+                        .iter()
+                        .any(|l| l.start == n.start && l.end == n.end && !inflects(l))
+                })
+            };
+            path.nodes.iter().enumerate().any(|(at, n)| {
+                n.end - n.start == 1
+                    && stands(n)
+                    && !inflects(n)
+                    && n.learned <= 0.0
+                    && !in_leader(n)
+                    && (at.checked_sub(1).is_some_and(|i| stands(&path.nodes[i]))
+                        || path.nodes.get(at + 1).is_some_and(stands))
+            })
+        };
+        ranking
+            .list
+            .iter()
+            .enumerate()
+            .filter(|(at, ranked)| {
+                let merit = base(ranked);
+                *at == 0
+                    || (!splinter(ranked)
+                        && (merit >= top - LIST_GAP
+                            || (respells(ranked) && merit >= top - respelling_gap)))
+            })
+            .map(|(_, ranked)| ranked)
+            .collect()
+    }
+}
diff --git a/karukan-im/core/src/core/engine/ranked.rs b/karukan-im/core/src/core/engine/ranked.rs
new file mode 100644
index 0000000..6b7dc29
--- /dev/null
+++ b/karukan-im/core/src/core/engine/ranked.rs
@@ -0,0 +1,476 @@
+//! Space with the lattice: the candidate list built from the ranking
+//! (`rank`), what is remembered about it while the conversion is open,
+//! and what a choice from it teaches.
+
+use std::collections::HashMap;
+
+use karukan_engine::lattice::pos;
+
+use super::conversion::CandidateBuilder;
+use super::lattice::{Edge, Lattice, Node, Origin, Path, stem};
+use super::rank::{Purpose, Ranking, word_before};
+use super::*;
+
+/// What live conversion ranked (see `InputMethodEngine::live_ranked`):
+/// the text for (reading, left context, model answer), as of a revision
+/// of the learning record.
+#[derive(Default)]
+pub(in crate::core) struct LiveRanks {
+    revision: u64,
+    texts: HashMap<(String, String, String), String>,
+}
+
+/// The conversion Space last built with the lattice: what a choice from
+/// its list is compared with, and what the phrase-by-phrase conversion
+/// starts from.
+pub(in crate::core) struct RankMemo {
+    /// The whole reading and the left context it was converted after.
+    pub reading: String,
+    /// The part converted on the live-conversion grid before the span,
+    /// as text, and the span's left context.
+    pub prefix: String,
+    pub lctx: String,
+    pub lattice: Lattice,
+    pub left: Edge,
+    pub right: Edge,
+    /// The span's first answer and the lattice's words for every listed
+    /// answer.
+    pub leader: String,
+    pub paths: HashMap<String, Path>,
+    /// Whether the learning record was used (not for the learning-free
+    /// conversion).
+    pub use_learning: bool,
+}
+
+impl InputMethodEngine {
+    /// The candidate list for `reading` with the lattice, or `None` when
+    /// there is nothing for the lattice to do (no lattice data, nothing
+    /// in kana to convert).
+    pub(super) fn build_ranked_candidates(
+        &mut self,
+        reading: &str,
+        base: &str,
+        pending: &str,
+        num_candidates: usize,
+        learning: LearningLookup,
+    ) -> Option<Vec<AnnotatedCandidate>> {
+        self.rank_memo = None;
+        if self.dicts.lattice.is_none()
+            || !conversion::has_kana(reading)
+            || self.mode.current() == InputMode::Emoji
+        {
+            return None;
+        }
+        let use_learning = learning == LearningLookup::Use;
+        let beams = self.model_candidates(reading, num_candidates);
+        let (prefix, span, lctx) = self.span_parts(reading);
+        if span.is_empty() {
+            return None;
+        }
+        let whole = prefix.is_empty();
+        let span_beams: Vec<String> = beams
+            .iter()
+            .filter_map(|text| text.strip_prefix(prefix.as_str()))
+            .map(str::to_string)
+            .collect();
+        let ranking = self.rank(
+            &span,
+            &lctx,
+            &span_beams,
+            Purpose::Space,
+            ModelRole::Main,
+            use_learning,
+        )?;
+
+        let mut builder = CandidateBuilder::new();
+        let dictionary = self.search_dictionaries(
+            base,
+            pending,
+            usize::MAX,
+            usize::MAX,
+            conversion::MIN_PREDICTIVE_PREFIX_CHARS,
+            None,
+        );
+        let (user_exact, system_exact): (Vec<_>, Vec<_>) = dictionary
+            .exact
+            .into_iter()
+            .partition(|ac| ac.source == CandidateSource::UserDictionary);
+        let (system_exact, pictographs): (Vec<_>, Vec<_>) = system_exact
+            .into_iter()
+            .partition(|c| c.text.chars().any(char::is_alphanumeric));
+
+        // What was learned for a longer reading (るるはその for るる) waits
+        // with the other predictive candidates.
+        let mut learned_predictive = Vec::new();
+        let mut learned_whole: Vec<String> = Vec::new();
+        if use_learning {
+            for c in self.lookup_learning_candidates(reading) {
+                match c.reading.filter(|r| r != reading) {
+                    Some(longer) => learned_predictive.push(
+                        AnnotatedCandidate::new(c.text, CandidateSource::Learning)
+                            .with_reading(Some(longer)),
+                    ),
+                    None => learned_whole.push(c.text),
+                }
+            }
+        }
+
+        // The words of what the user writes about are weighed in the
+        // ranking like everyday words (see `mark_topic`): they do not
+        // outrank it for being in a user dictionary (ゆき: 雪 before 由基).
+        let topical: Vec<String> = self
+            .dicts
+            .topic
+            .as_ref()
+            .and_then(|topic| topic.exact_match_search(reading))
+            .map(|hit| hit.candidates.iter().map(|c| c.surface.clone()).collect())
+            .unwrap_or_default();
+        let (topic_exact, user_exact): (Vec<_>, Vec<_>) = user_exact
+            .into_iter()
+            .partition(|ac| topical.contains(&ac.text));
+        let listed = Self::listed(&ranking);
+        let leader_is_learned = listed.first().is_some_and(|first| first.user > 0.0);
+        // What the user registered for this very reading outranks the
+        // ranking, unless the ranking leads with something they picked.
+        if !leader_is_learned {
+            for ac in &user_exact {
+                builder.push(ac.clone());
+            }
+        }
+        let mut paths: HashMap<String, Path> = HashMap::new();
+        for ranked in &listed {
+            let text = format!("{prefix}{}", ranked.text);
+            // A sentence with a word the user picked before is theirs: it
+            // is labelled so, and Ctrl+Backspace forgets those words.
+            let learned = ranked
+                .path
+                .as_ref()
+                .is_some_and(|path| path.nodes.iter().any(|n| n.learned > 0.0));
+            let source = if learned || (whole && learned_whole.contains(&ranked.text)) {
+                CandidateSource::Learning
+            } else if span_beams.contains(&ranked.text) {
+                CandidateSource::Model
+            } else {
+                CandidateSource::Dictionary
+            };
+            if let Some(path) = &ranked.path {
+                paths.insert(ranked.text.clone(), path.clone());
+            }
+            builder.push(AnnotatedCandidate::new(text, source));
+        }
+        for ac in user_exact.into_iter().chain(topic_exact) {
+            builder.push(ac);
+        }
+        // What was learned for the whole reading and the ranking did not
+        // list (a whole composition learned as it stands: 18さい).
+        for text in learned_whole {
+            builder.push(AnnotatedCandidate::new(text, CandidateSource::Learning));
+        }
+        for ac in system_exact.into_iter().chain(learned_predictive) {
+            builder.push(ac);
+        }
+        let leader = listed.first().map(|first| first.text.clone())?;
+        let Ranking {
+            lattice,
+            left,
+            right,
+            ..
+        } = ranking;
+        self.rank_memo = Some(RankMemo {
+            reading: reading.to_string(),
+            prefix,
+            lctx,
+            lattice,
+            left,
+            right,
+            leader,
+            paths,
+            use_learning,
+        });
+        let mut list =
+            self.finish_candidates(builder, reading, dictionary.predictive, pictographs, false);
+        conversion::lift_symbols(&mut list);
+        Some(list)
+    }
+
+    /// Live conversion's text for one chunk with the lattice: the leader
+    /// of the same ranking Space uses, over fewer candidates — the
+    /// model's answer `model` and the lattice's cheapest sentences. `None`
+    /// without the lattice data.
+    ///
+    /// Every keystroke converts every chunk again, so what was ranked is
+    /// kept until the learning record changes.
+    pub(super) fn live_ranked(&mut self, reading: &str, lctx: &str, model: &str) -> Option<String> {
+        /// Rankings kept (see above).
+        const KEPT: usize = 512;
+        self.dicts.lattice.as_ref()?;
+        if !conversion::has_kana(reading) {
+            return None;
+        }
+        // One kana with nothing before it is the beginning of a word still
+        // being typed, and a guess at it (な → 名, は → 葉) only flickers.
+        // (Space converts it like any reading.)
+        if reading.chars().count() == 1 && self.left_edge(lctx) == Edge::Closed {
+            return Some(reading.to_string());
+        }
+        let revision = self.learning.as_ref().map_or(0, |cache| cache.revision())
+            ^ recent::revision().rotate_left(32);
+        if self.live_ranks.revision != revision {
+            self.live_ranks.revision = revision;
+            self.live_ranks.texts.clear();
+        }
+        let key = (reading.to_string(), lctx.to_string(), model.to_string());
+        if let Some(known) = self.live_ranks.texts.get(&key) {
+            return Some(known.clone());
+        }
+        // Judging costs a model pass: where live conversion has fallen
+        // back to the light model for speed, the light model judges too.
+        let judge =
+            if self.metrics.adaptive_use_light_model && self.converters.light_kanji.is_some() {
+                ModelRole::Light
+            } else {
+                ModelRole::Main
+            };
+        let beams = [model.to_string()];
+        let ranking = self.rank(reading, lctx, &beams, Purpose::Live, judge, true)?;
+        let text = ranking.list.first()?.text.clone();
+        if self.live_ranks.texts.len() >= KEPT {
+            self.live_ranks.texts.clear();
+        }
+        self.live_ranks.texts.insert(key, text.clone());
+        Some(text)
+    }
+
+    /// Whether a word is one a choice is remembered for: a word of its
+    /// own, not a particle, an auxiliary, a symbol or a number.
+    fn is_learnable_word(lattice: &Lattice, node: &Node) -> bool {
+        match node.origin {
+            Origin::Kana | Origin::Through => false,
+            // What no dictionary word spells, picked for a stretch of
+            // kana — a symbol or an emoji as much as a made-up spelling
+            // (はーと → ♥): that is the user's word for those kana.
+            Origin::Guess | Origin::Learned => !node.surface.is_empty(),
+            _ => {
+                lattice.data.flags(node.lid) & (pos::FUNCTION | pos::SYMBOL | pos::NUMBER) == 0
+                    && node.surface.chars().any(char::is_alphanumeric)
+            }
+        }
+    }
+
+    /// Remember that the user wrote `reading` as `surface` after the word
+    /// `before`: for the reading itself (as a counter when it follows a
+    /// number), for the reading after that word, and — an inflecting word
+    /// written with kanji and okurigana — for all its forms. `displaced`
+    /// is the spelling the conversion had put there, when it stood for
+    /// the same reading: picking the kana over a kanji stem turns that
+    /// stem down in every form.
+    pub(super) fn learn_word(
+        &mut self,
+        reading: &str,
+        surface: &str,
+        before: &str,
+        displaced: Option<&str>,
+        recut: bool,
+    ) {
+        let Some(cache) = &mut self.learning else {
+            return;
+        };
+        if reading.is_empty() || surface.is_empty() {
+            return;
+        }
+        // Kana picked over a verb or an adjective written with kanji
+        // turns that stem down, and is remembered for this form of it
+        // (see `learned_weight` for what each says). Not for the reading
+        // after the word before: it is no spelling to bring back there.
+        if surface == reading
+            && let Some((stem_reading, stem_surface)) =
+                displaced.and_then(|displaced| stem(reading, displaced))
+        {
+            cache.record_stem(&stem_reading, &stem_surface, false);
+            cache.record_chosen(reading, surface);
+            return;
+        }
+        // Kana where the shown sentence had cut the kana into other
+        // words (あんた, shown as アンタナ・に): that the word is there,
+        // not that it is never to be written otherwise.
+        if surface == reading && recut {
+            cache.record_recut(before, reading, surface);
+            return;
+        }
+        if before == "#" {
+            cache.record_chosen(&format!("{}{reading}", prefer::NUMBER_MARK), surface);
+        } else {
+            cache.record_chosen(reading, surface);
+            cache.record_after(before, reading, surface);
+            recent::forget(reading);
+            if recut {
+                cache.record_recut(before, reading, surface);
+            }
+        }
+        if let Some((stem_reading, stem_surface)) = stem(reading, surface) {
+            cache.record_stem(&stem_reading, &stem_surface, true);
+        }
+    }
+
+    /// Forget what was learned for the words of `path` (the words the
+    /// learning record weighs): the pick for each word's reading, what
+    /// was picked after other words, and the stem. Returns whether there
+    /// was anything to forget.
+    pub(super) fn forget_words(&mut self, lattice: &Lattice, path: &Path) -> bool {
+        let mut forgotten = false;
+        let learned: Vec<(String, String)> = path
+            .nodes
+            .iter()
+            .filter(|n| n.learned != 0.0)
+            .map(|n| {
+                (
+                    lattice.r[n.start..n.end].iter().collect(),
+                    n.surface.clone(),
+                )
+            })
+            .collect();
+        let Some(cache) = &mut self.learning else {
+            return false;
+        };
+        for (reading, surface) in learned {
+            recent::forget(&reading);
+            forgotten |= cache.remove_suggestion(&reading, &surface);
+            forgotten |=
+                cache.remove_suggestion(&format!("{}{reading}", prefer::NUMBER_MARK), &surface);
+            if let Some((stem_reading, stem_surface)) = stem(&reading, &surface) {
+                forgotten |= cache.forget_stem(&stem_reading, &stem_surface);
+            }
+        }
+        forgotten
+    }
+
+    /// Ctrl+Backspace on a candidate of the ranked list: forget the words
+    /// of it that the learning record weighs. Returns whether anything
+    /// was forgotten.
+    pub(super) fn forget_ranked_choice(&mut self, reading: &str, selected: &str) -> bool {
+        let Some(memo) = self.rank_memo.take() else {
+            return false;
+        };
+        let forgotten = memo.reading == reading
+            && selected
+                .strip_prefix(memo.prefix.as_str())
+                .and_then(|tail| memo.paths.get(tail))
+                .is_some_and(|path| self.forget_words(&memo.lattice, path));
+        self.rank_memo = Some(memo);
+        forgotten
+    }
+
+    /// What picking `chosen` teaches, compared with `shown` (what the
+    /// conversion had put first): every word of `chosen` that `shown`
+    /// does not have in the same place.
+    pub(super) fn learn_difference(
+        &mut self,
+        lattice: &Lattice,
+        shown: &Path,
+        chosen: &Path,
+        before: &str,
+    ) {
+        let mut prev = before.to_string();
+        // (reading, spelling, the word before, what was shown there,
+        // whether the shown sentence had no word boundary on both sides)
+        let mut learned: Vec<(String, String, String, Option<String>, bool)> = Vec::new();
+        for node in &chosen.nodes {
+            let word = Self::is_learnable_word(lattice, node);
+            let same = shown
+                .nodes
+                .iter()
+                .any(|n| n.start == node.start && n.end == node.end && n.surface == node.surface);
+            let displaced = shown
+                .nodes
+                .iter()
+                .find(|n| n.start == node.start && n.end == node.end)
+                .map(|n| n.surface.clone());
+            // Kana is a choice only where it was picked over another
+            // spelling of the same stretch; kana that merely stands where
+            // the words were cut differently says nothing.
+            // The shown sentence had a word across one of this word's
+            // edges: the pick recut the kana.
+            let recut = displaced.is_none()
+                && shown.nodes.iter().any(|n| {
+                    (n.start < node.start && node.start < n.end)
+                        || (n.start < node.end && node.end < n.end)
+                });
+            let says = !node.is_kana() || displaced.is_some() || recut;
+            if word && !same && says {
+                learned.push((
+                    lattice.r[node.start..node.end].iter().collect(),
+                    node.surface.clone(),
+                    prev.clone(),
+                    displaced,
+                    recut,
+                ));
+            }
+            if word || node.origin == Origin::Through {
+                prev = if node.surface.chars().all(|c| c.is_ascii_digit()) {
+                    "#".to_string()
+                } else if node.surface.chars().any(char::is_alphanumeric) {
+                    node.surface.clone()
+                } else {
+                    String::new()
+                };
+            }
+        }
+        for (reading, surface, before, displaced, recut) in learned {
+            self.learn_word(&reading, &surface, &before, displaced.as_deref(), recut);
+        }
+    }
+
+    /// A candidate of the ranked list was committed: learn its words.
+    /// Says what else the caller should remember (see [`Taught`]).
+    pub(super) fn learn_ranked_choice(&mut self, reading: &str, chosen: &str) -> Taught {
+        let Some(memo) = self.rank_memo.take() else {
+            return Taught::NotRanked;
+        };
+        if memo.reading != reading {
+            self.rank_memo = Some(memo);
+            return Taught::NotRanked;
+        }
+        let mut taught = Taught::Whole;
+        if let Some(tail) = chosen.strip_prefix(memo.prefix.as_str())
+            && let Some(shown) = memo.paths.get(&memo.leader)
+        {
+            let chosen_path = memo
+                .paths
+                .get(tail)
+                .cloned()
+                .or_else(|| memo.lattice.price(tail, memo.left, memo.right));
+            // A long made-up stretch is not a word anybody chose: a
+            // candidate the lattice cannot spell with words (an emoji, a
+            // date, a symbol) is remembered for the reading as a whole.
+            if let Some(path) = chosen_path.filter(|path| {
+                path.nodes
+                    .iter()
+                    .all(|n| n.origin != Origin::Guess || n.end - n.start <= 8)
+            }) {
+                taught = Taught::Words;
+                if memo.use_learning && tail != memo.leader {
+                    let before = word_before(&memo.lctx);
+                    self.learn_difference(&memo.lattice, shown, &path, &before);
+                }
+            }
+        }
+        self.rank_memo = Some(memo);
+        taught
+    }
+}
+
+/// What committing a candidate taught (`learn_ranked_choice`).
+#[derive(Clone, Copy, PartialEq, Eq, Debug)]
+pub(super) enum Taught {
+    /// The conversion was not one of the lattice's: the caller learns the
+    /// way it did before there was one.
+    NotRanked,
+    /// The candidate is made of words, and the words that differ from
+    /// what was shown first were learned. Nothing is remembered for the
+    /// reading as a whole: 無能過ぎる kept as one entry would outlive a
+    /// later change of mind about 過ぎる.
+    Words,
+    /// The candidate is not made of words the lattice knows: the caller
+    /// remembers it for the reading as a whole.
+    Whole,
+}
diff --git a/karukan-im/core/src/core/engine/recent.rs b/karukan-im/core/src/core/engine/recent.rs
new file mode 100644
index 0000000..4ad2e12
--- /dev/null
+++ b/karukan-im/core/src/core/engine/recent.rs
@@ -0,0 +1,136 @@
+//! The words written a moment ago.
+//!
+//! The learning record holds what the user *picked*. Most text is never
+//! picked: live conversion shows it, and it is committed as it stands.
+//! Those words say something too — what the text is about. Someone who
+//! has just written 機械 and types きかい again means 機械 again more often
+//! than 機会; a name that came up once comes up again.
+//!
+//! So the nouns written in kanji or katakana in what was committed are
+//! kept for a while: the last `KEPT` of them, for every window of the
+//! process (Fcitx5 runs one engine per input field), not on disk. A word
+//! among them counts `rank::RECENT` among the spellings of its kind over
+//! the same stretch — less than any pick, enough where the model cannot
+//! tell (see `rank::user_score`). A pick of another spelling takes the
+//! word out again.
+
+use std::collections::VecDeque;
+use std::sync::Mutex;
+use std::sync::atomic::{AtomicU64, Ordering};
+
+use karukan_engine::lattice::pos;
+
+use super::lattice::{Edge, Origin};
+use super::*;
+
+/// Words kept, and the longest commit looked at (in kana).
+const KEPT: usize = 256;
+const MAX_READING_CHARS: usize = 120;
+/// The shortest reading of a word worth keeping.
+const MIN_WORD_CHARS: usize = 2;
+
+/// The words, oldest first. One store for the process — each test has
+/// its own, so that tests running side by side do not teach each other.
+#[cfg(not(test))]
+static WORDS: Mutex<VecDeque<(String, String)>> = Mutex::new(VecDeque::new());
+#[cfg(test)]
+thread_local! {
+    static WORDS: Mutex<VecDeque<(String, String)>> = const { Mutex::new(VecDeque::new()) };
+}
+static REVISION: AtomicU64 = AtomicU64::new(0);
+
+#[cfg(not(test))]
+fn with_words<T>(f: impl FnOnce(&mut VecDeque<(String, String)>) -> T) -> Option<T> {
+    WORDS.lock().ok().map(|mut words| f(&mut words))
+}
+#[cfg(test)]
+fn with_words<T>(f: impl FnOnce(&mut VecDeque<(String, String)>) -> T) -> Option<T> {
+    WORDS.with(|words| words.lock().ok().map(|mut words| f(&mut words)))
+}
+
+/// Changes whenever the words kept change (for what was computed with
+/// them: see `ranked::LiveRanks`).
+pub(super) fn revision() -> u64 {
+    REVISION.load(Ordering::Relaxed)
+}
+
+/// The words kept: (reading, spelling).
+pub(super) fn words() -> Vec<(String, String)> {
+    with_words(|words| words.iter().cloned().collect()).unwrap_or_default()
+}
+
+fn keep(found: Vec<(String, String)>) {
+    if found.is_empty() {
+        return;
+    }
+    with_words(|words| {
+        for (reading, surface) in found {
+            // The latest spelling of a reading is the one kept.
+            words.retain(|(r, _)| *r != reading);
+            words.push_back((reading, surface));
+            while words.len() > KEPT {
+                words.pop_front();
+            }
+        }
+    });
+    REVISION.fetch_add(1, Ordering::Relaxed);
+}
+
+/// Forget everything (a test's clean start).
+#[cfg(test)]
+pub(super) fn clear() {
+    with_words(|words| words.clear());
+    REVISION.fetch_add(1, Ordering::Relaxed);
+}
+
+/// Forget a reading (another spelling of it was picked).
+pub(super) fn forget(reading: &str) {
+    let had = with_words(|words| {
+        let before = words.len();
+        words.retain(|(r, _)| r != reading);
+        words.len() != before
+    });
+    if had == Some(true) {
+        REVISION.fetch_add(1, Ordering::Relaxed);
+    }
+}
+
+impl InputMethodEngine {
+    /// `text` was committed for `reading`: keep its nouns (see the module
+    /// comment).
+    pub(super) fn remember_recent(&mut self, reading: &str, text: &str) {
+        if self.learning.is_none()
+            || reading == text
+            || reading.chars().count() > MAX_READING_CHARS
+            || !conversion::has_kana(reading)
+            || conversion::is_character_query(reading)
+        {
+            return;
+        }
+        let Some(lattice) = self.lattice_with(reading, false, false) else {
+            return;
+        };
+        let Some(path) = lattice.price(text, Edge::Open, Edge::Open) else {
+            return;
+        };
+        let found: Vec<(String, String)> = path
+            .nodes
+            .iter()
+            .filter(|n| {
+                matches!(n.origin, Origin::Data | Origin::System | Origin::User)
+                    && n.end - n.start >= MIN_WORD_CHARS
+                    && lattice.kind(n) == 0
+                    && lattice.data.flags(n.lid) & (pos::NUMBER | pos::SYMBOL) == 0
+                    && !n.is_kana()
+                    && n.surface.chars().any(char::is_alphanumeric)
+            })
+            .map(|n| {
+                (
+                    lattice.r[n.start..n.end].iter().collect(),
+                    n.surface.clone(),
+                )
+            })
+            .collect();
+        keep(found);
+    }
+}
diff --git a/karukan-im/core/src/core/engine/recut.rs b/karukan-im/core/src/core/engine/recut.rs
new file mode 100644
index 0000000..0da96fd
--- /dev/null
+++ b/karukan-im/core/src/core/engine/recut.rs
@@ -0,0 +1,380 @@
+//! Other ways to cut a reading into words.
+//!
+//! The model writes a sentence one way (くろきちょう → 黒き蝶), and the word
+//! alternatives respell its words one at a time (黒き腸). What neither
+//! reaches is the same kana cut at other places: 黒木|町, 黒|基調. Here the
+//! reading — all of it when short, each phrase and each pair of phrases
+//! otherwise — is laid out as a lattice of dictionary words, the cheapest
+//! paths through it are taken, and the caller lets the model judge them
+//! with everything else.
+//!
+//! The lattice knows how common each word is (the costs in the system
+//! dictionary) but not how well two words go together, so its order means
+//! little: it only has to put the plausible cuts among its first few. A
+//! fixed cost per word stands in for the missing connection costs and
+//! favours fewer, longer words.
+
+use std::collections::HashMap;
+use std::ops::Range;
+
+use super::prefer::{self, Script, aligns, script};
+use super::*;
+
+/// The longest reading looked up as one word.
+const MAX_WORD_CHARS: usize = 10;
+/// Spellings taken per reading from the system dictionary, commonest first.
+const SPELLINGS: usize = 4;
+/// Partial paths kept per position, and of those, per way of cutting.
+const BEAM: usize = 48;
+const PER_CUT: usize = 3;
+/// Added per word (see the module comment).
+const WORD_COST: f32 = 1800.0;
+/// What the user chose before, a user-dictionary word, and a dictionary
+/// word without a frequency.
+const LEARNED_COST: f32 = 500.0;
+const USER_COST: f32 = 2500.0;
+const UNKNOWN_COST: f32 = 9000.0;
+/// Kana words in a row a path may hold (を|し|て; see `lattice_paths`).
+const MAX_KANA_RUN: usize = 3;
+/// The shortest katakana word taken from the system dictionary.
+const MIN_KATAKANA_CHARS: usize = 3;
+/// A reading up to this long is cut as a whole; longer ones phrase by
+/// phrase, where a phrase (or two together) is up to `MAX_REGION_CHARS`.
+const MAX_WHOLE_CHARS: usize = 16;
+const MAX_REGION_CHARS: usize = 14;
+/// A path this much dearer than the cheapest is no cut worth showing
+/// (ハー|と next to ハート).
+const MAX_SPREAD: f32 = 5000.0;
+/// Paths taken for the whole reading and for each region, and in all.
+const WHOLE_PATHS: usize = 12;
+const REGION_PATHS: usize = 4;
+const MAX_LATTICE_ALTERNATIVES: usize = 36;
+
+/// A word of the lattice: a spelling, its cost, and whether the user
+/// chose it before.
+struct Word {
+    surface: String,
+    cost: f32,
+    learned: bool,
+}
+
+/// A partial path: its cost, its text, where it was cut, its words that
+/// are written with kanji (reading and spelling), and those of them that
+/// are the user's own choice.
+#[derive(Clone)]
+struct Path {
+    cost: f32,
+    text: String,
+    cuts: Vec<usize>,
+    words: Vec<(String, String)>,
+    learned: Vec<String>,
+    /// How many kana words it ends in.
+    kana_run: usize,
+}
+
+/// A sentence with one stretch cut into words another way.
+pub(super) struct Recut {
+    pub text: String,
+    /// The words of that stretch written with kanji: reading and spelling.
+    pub words: Vec<(String, String)>,
+    /// Whether one of them is what the user chose for its reading before
+    /// and the sentence does not have.
+    pub learned: bool,
+}
+
+impl InputMethodEngine {
+    /// `sentence` (the model's conversion of `reading`) with one stretch of
+    /// it cut into words another way, likeliest stretches first. Empty
+    /// without the frequency data (`word_prior = 0`).
+    pub(super) fn lattice_alternatives(
+        &self,
+        reading: &str,
+        sentence: &str,
+        skip_latin: bool,
+    ) -> Vec<Recut> {
+        if self.config.word_prior <= 0.0 || conversion::is_character_query(reading) {
+            return Vec::new();
+        }
+        let r: Vec<char> = reading.chars().collect();
+        let s: Vec<char> = sentence.chars().collect();
+        if r.len() < 2 || r.iter().any(|c| script(*c) != Script::Hira && *c != 'ー') {
+            return Vec::new();
+        }
+        let mut words: HashMap<String, Vec<Word>> = HashMap::new();
+        // (sentence range, reading range, paths wanted)
+        let mut regions: Vec<(Range<usize>, Range<usize>, usize)> = Vec::new();
+        if r.len() <= MAX_WHOLE_CHARS {
+            regions.push((0..s.len(), 0..r.len(), WHOLE_PATHS));
+        }
+        if let Some(phrases) = phrases(&s, &r) {
+            for (at, (text, read)) in phrases.iter().enumerate() {
+                let mut add = |text: Range<usize>, read: Range<usize>| {
+                    let whole = read.len() == r.len() && r.len() <= MAX_WHOLE_CHARS;
+                    if (2..=MAX_REGION_CHARS).contains(&read.len()) && !whole {
+                        regions.push((text, read, REGION_PATHS));
+                    }
+                };
+                add(text.clone(), read.clone());
+                if let Some((next_text, next_read)) = phrases.get(at + 1) {
+                    add(text.start..next_text.end, read.start..next_read.end);
+                }
+            }
+        }
+        let mut found: Vec<Vec<Recut>> = Vec::new();
+        for (text, read, wanted) in regions {
+            let current: String = s[text.clone()].iter().collect();
+            let before: String = s[..text.start].iter().collect();
+            let after: String = s[text.end..].iter().collect();
+            let mut paths = self.lattice_paths(&r[read], skip_latin, &mut words);
+            // What is wanted here is another cut. The sentence's own cut
+            // with other spellings is what the word alternatives are for,
+            // and of every other cut the cheapest spelling comes before
+            // any second one.
+            if let Some(own) = paths.iter().find(|path| path.text == current) {
+                let cuts = own.cuts.clone();
+                paths.retain(|path| path.cuts != cuts);
+            }
+            let mut turn: Vec<usize> = Vec::with_capacity(paths.len());
+            for (at, path) in paths.iter().enumerate() {
+                turn.push(paths[..at].iter().filter(|p| p.cuts == path.cuts).count());
+            }
+            let mut order: Vec<usize> = (0..paths.len()).collect();
+            order.sort_by_key(|&at| turn[at]);
+            let mut paths: Vec<Option<Path>> = paths.into_iter().map(Some).collect();
+            let paths: Vec<Recut> = order
+                .into_iter()
+                .filter_map(|at| paths[at].take())
+                .filter(|path| path.text != current)
+                .take(wanted)
+                .map(|path| Recut {
+                    text: format!("{before}{}{after}", path.text),
+                    words: path.words,
+                    learned: path
+                        .learned
+                        .iter()
+                        .any(|word| !sentence.contains(word.as_str())),
+                })
+                .collect();
+            if !paths.is_empty() {
+                found.push(paths);
+            }
+        }
+        // In turns, so that every stretch gets its say.
+        let mut out: Vec<Recut> = Vec::new();
+        let longest = found.iter().map(Vec::len).max().unwrap_or(0);
+        let mut found: Vec<_> = found.into_iter().map(Vec::into_iter).collect();
+        'all: for _ in 0..longest {
+            for paths in &mut found {
+                if let Some(recut) = paths.next()
+                    && recut.text != sentence
+                    && !out.iter().any(|known| known.text == recut.text)
+                {
+                    out.push(recut);
+                    if out.len() >= MAX_LATTICE_ALTERNATIVES {
+                        break 'all;
+                    }
+                }
+            }
+        }
+        out
+    }
+
+    /// The cheapest ways to write `r` as dictionary words, at most
+    /// `PER_CUT` per way of cutting it, cheapest first. Only those with a
+    /// kanji or katakana in them: the kana as typed is no conversion.
+    fn lattice_paths(
+        &self,
+        r: &[char],
+        skip_latin: bool,
+        words: &mut HashMap<String, Vec<Word>>,
+    ) -> Vec<Path> {
+        let mut best: Vec<Vec<Path>> = vec![Vec::new(); r.len() + 1];
+        best[0].push(Path {
+            cost: 0.0,
+            text: String::new(),
+            cuts: Vec::new(),
+            words: Vec::new(),
+            learned: Vec::new(),
+            kana_run: 0,
+        });
+        for end in 1..=r.len() {
+            let mut here: Vec<Path> = Vec::new();
+            for start in end.saturating_sub(MAX_WORD_CHARS)..end {
+                if best[start].is_empty() {
+                    continue;
+                }
+                let reading: String = r[start..end].iter().collect();
+                let options = words
+                    .entry(reading.clone())
+                    .or_insert_with(|| self.lattice_words(&reading, skip_latin));
+                for word in options.iter() {
+                    let kana = word.surface.chars().all(|c| script(c) == Script::Hira);
+                    for path in &best[start] {
+                        // は|に|も|… : kana cut into ever smaller words is
+                        // cheap, says nothing, and crowds out the rest.
+                        if kana && path.kana_run >= MAX_KANA_RUN {
+                            continue;
+                        }
+                        let mut cuts = path.cuts.clone();
+                        cuts.push(end);
+                        let mut spelled = path.words.clone();
+                        if prefer::kanji_count(&word.surface) > 0 {
+                            spelled.push((reading.clone(), word.surface.clone()));
+                        }
+                        let mut learned = path.learned.clone();
+                        if word.learned {
+                            learned.push(word.surface.clone());
+                        }
+                        here.push(Path {
+                            cost: path.cost + word.cost + WORD_COST,
+                            text: format!("{}{}", path.text, word.surface),
+                            cuts,
+                            words: spelled,
+                            learned,
+                            kana_run: if kana { path.kana_run + 1 } else { 0 },
+                        });
+                    }
+                }
+            }
+            here.sort_by(|a, b| a.cost.total_cmp(&b.cost));
+            let mut kept: Vec<Path> = Vec::new();
+            for path in here {
+                if kept.len() >= BEAM {
+                    break;
+                }
+                if kept.iter().any(|k| k.text == path.text)
+                    || kept.iter().filter(|k| k.cuts == path.cuts).count() >= PER_CUT
+                {
+                    continue;
+                }
+                kept.push(path);
+            }
+            best[end] = kept;
+        }
+        let paths = best.pop().unwrap_or_default();
+        let ceiling = paths.first().map_or(0.0, |cheapest| cheapest.cost) + MAX_SPREAD;
+        paths
+            .into_iter()
+            .filter(|path| {
+                path.cost <= ceiling
+                    && path
+                        .text
+                        .chars()
+                        .any(|c| matches!(script(c), Script::Kanji | Script::Kata))
+            })
+            .collect()
+    }
+
+    /// The words that read exactly `reading`, each with its cost: what the
+    /// user chose before, the user dictionaries, the commonest of the
+    /// system dictionary, and the kana itself where it is a function word
+    /// (は, から, です). Kana no dictionary vouches for is not a word: a
+    /// reading that cannot be cut without it has no path.
+    fn lattice_words(&self, reading: &str, skip_latin: bool) -> Vec<Word> {
+        let mut out: Vec<Word> = Vec::new();
+        let add = |surface: &str, cost: f32, learned: bool, out: &mut Vec<Word>| {
+            if surface.is_empty()
+                || !surface.chars().any(char::is_alphanumeric)
+                || (skip_latin && conversion::is_unwanted_latin(reading, surface))
+            {
+                return;
+            }
+            match out.iter_mut().find(|word| word.surface == surface) {
+                Some(known) => known.cost = known.cost.min(cost),
+                None => out.push(Word {
+                    surface: surface.to_string(),
+                    cost,
+                    learned,
+                }),
+            }
+        };
+        if let Some(cache) = &self.learning {
+            for (surface, _) in cache.preferred(reading).into_iter().take(2) {
+                add(&surface, LEARNED_COST, surface != reading, &mut out);
+            }
+        }
+        if let Some(found) = self
+            .dicts
+            .user
+            .as_ref()
+            .and_then(|user| user.exact_match_search(reading))
+        {
+            for candidate in found.candidates.iter().take(SPELLINGS) {
+                add(&candidate.surface, USER_COST, false, &mut out);
+            }
+        }
+        if let Some(system) = self.dicts.system.as_ref() {
+            if let Some(found) = system.exact_match_search(reading) {
+                let mut known: Vec<(&str, f32)> = found
+                    .candidates
+                    .iter()
+                    .map(|c| {
+                        let cost = if c.score < prefer::UNKNOWN_WORD_COST {
+                            c.score
+                        } else {
+                            UNKNOWN_COST
+                        };
+                        (c.surface.as_str(), cost)
+                    })
+                    .collect();
+                known.sort_by(|a, b| a.1.total_cmp(&b.1));
+                let mut taken = 0;
+                for (surface, cost) in known {
+                    if taken >= SPELLINGS {
+                        break;
+                    }
+                    // Words written with kanji: cutting the kana another
+                    // way is about which kanji words it holds. Short
+                    // katakana only adds noise (はー|と → ハーと); a longer
+                    // word the frequency data knows is a word (イルカ).
+                    // The kana itself is a word where the data knows it as
+                    // one (ここ, すごく); as a function word it comes below.
+                    let kana_word = surface == reading && cost < UNKNOWN_COST;
+                    let katakana_word = cost < UNKNOWN_COST
+                        && surface.chars().count() >= MIN_KATAKANA_CHARS
+                        && surface.chars().all(|c| script(c) == Script::Kata);
+                    if prefer::kanji_count(surface) == 0 && !kana_word && !katakana_word {
+                        continue;
+                    }
+                    add(surface, cost, false, &mut out);
+                    taken += 1;
+                }
+            }
+            if let Some(mark) =
+                system.exact_match_search(&format!("{}{reading}", prefer::KANA_MARK))
+                && let Some(kana) = mark.candidates.first()
+            {
+                add(reading, kana.score, false, &mut out);
+            }
+        }
+        out
+    }
+}
+
+/// `s` (a conversion of `r`) as phrases — a run of anything but hiragana
+/// with the hiragana after it (黒き, 蝶) — each with the stretch of the
+/// reading it stands for. `None` when the two cannot be lined up.
+fn phrases(s: &[char], r: &[char]) -> Option<Vec<(Range<usize>, Range<usize>)>> {
+    let mut starts: Vec<usize> = vec![0];
+    for at in 1..s.len() {
+        if script(s[at]) != Script::Hira && script(s[at - 1]) == Script::Hira {
+            starts.push(at);
+        }
+    }
+    let mut reads: Vec<usize> = vec![0];
+    for &at in &starts[1..] {
+        let from = *reads.last()? + 1;
+        let read = (from..r.len())
+            .find(|&read| aligns(&s[..at], &r[..read]) && aligns(&s[at..], &r[read..]))?;
+        reads.push(read);
+    }
+    starts.push(s.len());
+    reads.push(r.len());
+    Some(
+        starts
+            .windows(2)
+            .zip(reads.windows(2))
+            .map(|(text, read)| (text[0]..text[1], read[0]..read[1]))
+            .collect(),
+    )
+}
diff --git a/karukan-im/core/src/core/engine/swap.rs b/karukan-im/core/src/core/engine/swap.rs
new file mode 100644
index 0000000..f6c3bd1
--- /dev/null
+++ b/karukan-im/core/src/core/engine/swap.rs
@@ -0,0 +1,361 @@
+//! Word-swap candidates: dictionary alternatives for one word inside the
+//! model's sentence.
+//!
+//! The dictionaries are only ever looked up with the whole reading, so for
+//! a sentence like 「なになにのたびに」 they contribute nothing and the
+//! model's few beams are all there is: when none of them says 度に, no
+//! number of Space presses reaches it. Here the model's best sentence is
+//! aligned with the reading from the end — the hiragana they share is
+//! kept as-is — and the word right before that shared tail is looked up
+//! on its own. When the sentence spells that word with one of the
+//! dictionary's surfaces (or leaves it in kana), every other surface of
+//! the word yields a candidate: 何々の旅に → 何々の度に, 何々の足袋に, …;
+//! できていない → 出来ていない.
+
+use std::collections::{HashMap, HashSet};
+
+use super::*;
+
+/// Longest shared hiragana tail kept verbatim (okurigana and particles:
+/// に, ていない, …).
+const MAX_TAIL_CHARS: usize = 6;
+/// Word lengths tried before the tail. One-char readings are left out:
+/// they are mostly particles, and swapping those makes noise (旅に → 旅二).
+const MIN_WORD_CHARS: usize = 2;
+const MAX_WORD_CHARS: usize = 8;
+/// Surfaces taken per matched word, and candidates produced in total.
+const MAX_SURFACES_PER_WORD: usize = 6;
+const MAX_SWAPS: usize = 12;
+
+fn is_hiragana(c: char) -> bool {
+    matches!(c, '\u{3041}'..='\u{309F}' | 'ー')
+}
+
+impl InputMethodEngine {
+    /// Candidates made from `sentence` (the model's best conversion of
+    /// `reading`) by swapping one word for its other dictionary spellings.
+    /// The user dictionary is consulted before the system one.
+    pub(super) fn word_swap_candidates(
+        &self,
+        reading: &str,
+        sentence: &str,
+        skip_latin: bool,
+    ) -> Vec<String> {
+        let dicts: Vec<&Dictionary> = [self.dicts.user.as_deref(), self.dicts.system.as_deref()]
+            .into_iter()
+            .flatten()
+            .collect();
+        word_swaps(&dicts, reading, sentence, skip_latin)
+    }
+
+    /// The first of `exact` (system-dictionary candidates for exactly
+    /// `reading`) in the order of the model's score after `lctx` plus,
+    /// with `word_prior`, how common the dictionary says each word is —
+    /// its cost there is Mozc's, 500 per nat. The model alone is erratic
+    /// on a bare word (ぼく → 朴, きかん → 季刊): frequency steadies it. It
+    /// counts only while there is no text on the left for the model to go
+    /// by. The rest, and all of them when no model can say, keep the
+    /// dictionary's order.
+    ///
+    /// Also tells whether the first of them should go ahead of the
+    /// model's own answer `model_top`: when that answer is itself one of
+    /// these words (or the bare kana) and falls behind by `PRIOR_MARGIN`.
+    pub(super) fn order_by_model(
+        &mut self,
+        reading: &str,
+        lctx: &str,
+        mut exact: Vec<AnnotatedCandidate>,
+        model_top: Option<&str>,
+    ) -> (Vec<AnnotatedCandidate>, bool) {
+        const RANKED: usize = 24;
+        let head = exact.len().min(RANKED);
+        if head == 0 {
+            return (exact, false);
+        }
+        // With text on the left the model has what it needs: frequency
+        // would only pull 消化|きかん back from 器官 to 期間.
+        let weight = if lctx.trim().is_empty() {
+            self.config.word_prior
+        } else {
+            0.0
+        };
+        let costs: HashMap<String, f32> = self
+            .dicts
+            .system
+            .as_ref()
+            .and_then(|d| d.exact_match_search(reading))
+            .map(|found| {
+                found
+                    .candidates
+                    .iter()
+                    .map(|c| (c.surface.clone(), c.score))
+                    .collect()
+            })
+            .unwrap_or_default();
+        // Space asks for a conversion: where the dictionary knows a kanji
+        // word at least about as common as the bare kana (明日 for あした, 私
+        // for わたし), the kana gives way. Words normally left in kana keep
+        // their place: those whose kana is far commoner (ありがとう,
+        // よろしく), function words (から, ます, ない), こそあど words (どこ),
+        // and kana the data knows nothing about (して).
+        let known = |cost: f32| cost < prefer::UNKNOWN_WORD_COST;
+        let kana_cost = costs.get(reading).copied().filter(|cost| known(*cost));
+        let commoner_word = !self.stays_kana(reading)
+            && kana_cost.is_some_and(|kana_cost| {
+                costs.iter().any(|(surface, cost)| {
+                    *cost <= kana_cost + prefer::NEAR_TIE_COST && prefer::kanji_count(surface) > 0
+                })
+            });
+        let prior = |text: &str| -> Option<f32> {
+            let kana = text == reading || text == karukan_engine::hiragana_to_katakana(reading);
+            let cost = match costs.get(text).copied() {
+                Some(cost) if known(cost) => cost,
+                _ if text == reading => prefer::KANA_WORD_COST,
+                Some(cost) => cost,
+                None if kana => prefer::KANA_WORD_COST,
+                None => return None,
+            };
+            let bias = if text == reading && commoner_word && weight > 0.0 {
+                prefer::KANA_BIAS
+            } else {
+                0.0
+            };
+            Some(-weight * cost.min(prefer::MAX_WORD_COST) / 500.0 - bias)
+        };
+        let mut texts: Vec<String> = exact[..head].iter().map(|c| c.text.clone()).collect();
+        if let Some(top) = model_top
+            && !texts.iter().any(|t| t == top)
+        {
+            texts.push(top.to_string());
+        }
+        let refs: Vec<&str> = texts.iter().map(String::as_str).collect();
+        let Some(scores) = self.model_scores(reading, lctx, &refs) else {
+            return (exact, false);
+        };
+        let combined: HashMap<&str, f32> = refs
+            .iter()
+            .zip(&scores)
+            .map(|(text, score)| (*text, score + prior(text).unwrap_or(0.0)))
+            .collect();
+        let rest = exact.split_off(head);
+        exact.sort_by(|a, b| combined[b.text.as_str()].total_cmp(&combined[a.text.as_str()]));
+        let mut ahead = match (model_top, exact.first()) {
+            (Some(top), Some(first)) if first.text != top && weight > 0.0 => {
+                prior(top).is_some()
+                    && combined[first.text.as_str()] >= combined[top] + prefer::PRIOR_MARGIN
+            }
+            _ => false,
+        };
+        // A kanji compound no dictionary has under this reading (螺旋岩)
+        // against one the dictionary does have (螺旋丸): the dictionary's
+        // leads unless the model finds it far-fetched.
+        let all_kanji =
+            |text: &str| !text.is_empty() && prefer::kanji_count(text) == text.chars().count();
+        if !ahead
+            && let Some(top) = model_top
+            && prior(top).is_none()
+            && all_kanji(top)
+            && reading.chars().count() >= prefer::MIN_ATTESTED_READING_CHARS
+        {
+            let floor =
+                scores[refs.iter().position(|t| *t == top).unwrap_or(0)] - prefer::ATTESTED_MARGIN;
+            let raw: HashMap<&str, f32> =
+                refs.iter().copied().zip(scores.iter().copied()).collect();
+            if let Some(at) = exact
+                .iter()
+                .enumerate()
+                .filter(|(_, c)| all_kanji(&c.text) && raw[c.text.as_str()] >= floor)
+                .max_by(|a, b| raw[a.1.text.as_str()].total_cmp(&raw[b.1.text.as_str()]))
+                .map(|(at, _)| at)
+            {
+                let attested = exact.remove(at);
+                exact.insert(0, attested);
+                ahead = true;
+            }
+        }
+        // Kanji preference among the words: one that is written with more
+        // kanji than the leader and is not far behind it leads (わたし → 私).
+        let margin = self.config.kanji_preference;
+        let leader = match model_top {
+            Some(top) if !ahead => prior(top).map(|_| top.to_string()),
+            _ => exact.first().map(|c| c.text.clone()),
+        };
+        if margin > 0.0
+            && let Some(leader) = leader
+        {
+            let kanji = prefer::kanji_count(&leader);
+            let floor = combined[leader.as_str()] - margin;
+            // (Kana that is as good as always left so stays: そうする is
+            // not 奏する for anyone's taste.)
+            let from_kana = leader == reading;
+            let usual: Vec<bool> = exact
+                .iter()
+                .map(|c| from_kana && self.kana_usual(reading, &c.text))
+                .collect();
+            if let Some(at) = exact.iter().enumerate().position(|(at, c)| {
+                prefer::kanji_count(&c.text) > kanji
+                    && combined[c.text.as_str()] >= floor
+                    && !usual[at]
+            }) {
+                let chosen = exact.remove(at);
+                exact.insert(0, chosen);
+                ahead = true;
+            }
+        }
+        exact.extend(rest);
+        (exact, ahead)
+    }
+
+    /// `texts` — other conversions of the reading that `prefix` and
+    /// `span` make up — with the main model's score after `lctx`, best
+    /// first, and the score of `best` (the model's own first answer).
+    /// Those the model finds far-fetched next to `best` are dropped:
+    /// `loose` holds the texts that get the wider margin (dictionary
+    /// homophones of a word the model wrote). `None` when no model can
+    /// say.
+    pub(super) fn rank_by_model(
+        &mut self,
+        prefix: &str,
+        span: &str,
+        lctx: &str,
+        best: &str,
+        texts: Vec<String>,
+        loose: &HashSet<String>,
+    ) -> Option<(f32, Vec<(f32, String)>)> {
+        if texts.is_empty() || span.is_empty() {
+            return None;
+        }
+        let tails: Vec<&str> = std::iter::once(best)
+            .chain(texts.iter().map(String::as_str))
+            .map(|t| t.strip_prefix(prefix))
+            .collect::<Option<_>>()?;
+        let scores = self.model_scores(span, lctx, &tails)?;
+        let top = scores[0];
+        let mut ranked: Vec<(f32, String)> = scores[1..]
+            .iter()
+            .copied()
+            .zip(texts)
+            .filter(|(score, text)| {
+                let margin = if loose.contains(text) {
+                    prefer::WORD_GAP_MAX
+                } else {
+                    prefer::SWAP_GAP_MAX
+                };
+                *score >= top - margin
+            })
+            .collect();
+        ranked.sort_by(|a, b| b.0.total_cmp(&a.0));
+        Some((top, ranked))
+    }
+}
+
+/// The pure part of [`InputMethodEngine::word_swap_candidates`].
+pub(crate) fn word_swaps(
+    dicts: &[&Dictionary],
+    reading: &str,
+    sentence: &str,
+    skip_latin: bool,
+) -> Vec<String> {
+    let r: Vec<char> = reading.chars().collect();
+    let s: Vec<char> = sentence.chars().collect();
+    if dicts.is_empty() || r.len() < MIN_WORD_CHARS || s.is_empty() {
+        return Vec::new();
+    }
+
+    // How much hiragana the reading and the sentence end with in common.
+    let mut shared = 0;
+    while shared < r.len()
+        && shared < s.len()
+        && r[r.len() - 1 - shared] == s[s.len() - 1 - shared]
+        && is_hiragana(r[r.len() - 1 - shared])
+    {
+        shared += 1;
+    }
+
+    let mut out: Vec<String> = Vec::new();
+    // The longest kept tail first: it puts the swapped word right after
+    // the converted part (できて|いない → でき|ていない), where the model
+    // most often leaves a word in kana or picks the wrong homophone.
+    for tail_len in (0..=shared.min(MAX_TAIL_CHARS)).rev() {
+        let r_head = &r[..r.len() - tail_len];
+        let s_head = &s[..s.len() - tail_len];
+        let tail: String = r[r.len() - tail_len..].iter().collect();
+        let max_word = MAX_WORD_CHARS.min(r_head.len());
+        for word_len in (MIN_WORD_CHARS..=max_word).rev() {
+            let word: String = r_head[r_head.len() - word_len..].iter().collect();
+            for dict in dicts {
+                let Some(found) = dict.exact_match_search(&word) else {
+                    continue;
+                };
+                let surfaces: Vec<&str> = found
+                    .candidates
+                    .iter()
+                    .map(|c| c.surface.as_str())
+                    .collect();
+                // The spelling the sentence used for this word: one of the
+                // dictionary's, or the kana itself. The shortest match wins: a
+                // given-name entry may also hold the full name (シロコ, 砂狼シロコ),
+                // and only the short one lines up with the word.
+                let spelled = surfaces
+                    .iter()
+                    .copied()
+                    .chain(std::iter::once(word.as_str()))
+                    .filter(|m| !m.is_empty() && ends_with(s_head, m))
+                    .min_by_key(|m| m.chars().count());
+                let Some(spelled) = spelled else {
+                    continue;
+                };
+                let head_chars = &s_head[..s_head.len() - spelled.chars().count()];
+                // 輩 in 後輩 is not a word of its own: swapping it gives 後ハイ.
+                let spelled_chars: Vec<char> = spelled.chars().collect();
+                if !prefer::starts_a_word(head_chars, &spelled_chars, false) {
+                    continue;
+                }
+                let head: String = head_chars.iter().collect();
+                for surface in surfaces.iter().take(MAX_SURFACES_PER_WORD) {
+                    // mimiが好きです for みみがすきです: an English spelling of
+                    // one word is no better than of the whole reading.
+                    let latin = skip_latin && conversion::is_latin_only(surface);
+                    if *surface == spelled || latin || !is_word(surface) || overlaps(&head, surface)
+                    {
+                        continue;
+                    }
+                    let candidate = format!("{head}{surface}{tail}");
+                    if candidate != sentence && !out.contains(&candidate) {
+                        out.push(candidate);
+                        if out.len() >= MAX_SWAPS {
+                            return out;
+                        }
+                    }
+                }
+            }
+        }
+    }
+    out
+}
+
+/// Only plain words take part: entries like 「霊夢の天下とったるで!」 or
+/// 「円卓（円卓）」 are jokes and glosses, not spellings.
+pub(super) fn is_word(surface: &str) -> bool {
+    surface.chars().all(|c| {
+        matches!(c,
+            '\u{3041}'..='\u{309F}' | '\u{30A1}'..='\u{30FF}' | '\u{4E00}'..='\u{9FFF}'
+            | '\u{3400}'..='\u{4DBF}' | '々' | '〆'
+            | 'a'..='z' | 'A'..='Z' | '0'..='9' | 'ａ'..='ｚ' | 'Ａ'..='Ｚ' | '０'..='９')
+    })
+}
+
+/// A surface that repeats what the sentence already says right before it:
+/// a given-name entry spelled as the full name (しろこ → 砂狼シロコ) after
+/// the family name would read 砂狼砂狼シロコ.
+fn overlaps(head: &str, surface: &str) -> bool {
+    let head: Vec<char> = head.chars().collect();
+    let surface: Vec<char> = surface.chars().collect();
+    (2..=head.len().min(surface.len().saturating_sub(1)))
+        .any(|n| head[head.len() - n..] == surface[..n])
+}
+
+fn ends_with(text: &[char], suffix: &str) -> bool {
+    let suffix: Vec<char> = suffix.chars().collect();
+    suffix.len() <= text.len() && text[text.len() - suffix.len()..] == suffix[..]
+}
diff --git a/karukan-im/core/src/core/engine/tests/candidate_window.rs b/karukan-im/core/src/core/engine/tests/candidate_window.rs
index 4b3cf24..e4014e1 100644
--- a/karukan-im/core/src/core/engine/tests/candidate_window.rs
+++ b/karukan-im/core/src/core/engine/tests/candidate_window.rs
@@ -13,7 +13,7 @@ fn conversion_window_engine() -> InputMethodEngine {
         candidate_window: CandidateWindow::Conversion,
         ..EngineConfig::default()
     });
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(AI_DICT)));
+    engine.dicts.user = Some(dict_from_json(AI_DICT));
     engine
 }
 
@@ -135,7 +135,7 @@ fn test_emoji_picker_still_shows() {
 #[test]
 fn test_window_opens_while_typing_by_default() {
     let mut engine = make_live_conversion_engine();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(AI_DICT)));
+    engine.dicts.user = Some(dict_from_json(AI_DICT));
     engine.process_key(&press('a'));
     let result = engine.process_key(&press('i'));
     assert!(shows_candidates(&result), "{:?}", result.actions);
diff --git a/karukan-im/core/src/core/engine/tests/chunks.rs b/karukan-im/core/src/core/engine/tests/chunks.rs
index aba7949..64b9214 100644
--- a/karukan-im/core/src/core/engine/tests/chunks.rs
+++ b/karukan-im/core/src/core/engine/tests/chunks.rs
@@ -518,3 +518,38 @@ fn test_append_keeps_leading_chunks_cached() {
     assert_eq!(readings, vec!["あい", "うえ", "お"]);
     assert_eq!(engine.chunks[0].converted, "KEEP0");
 }
+
+#[test]
+fn test_a_chunk_at_the_length_cap_ends_on_a_word_with_the_lattice() {
+    let typed = "kanjigazenzennyomenaikanjigayomenai";
+    let readings = |engine: &InputMethodEngine| -> Vec<String> {
+        engine.chunks.iter().map(|c| c.reading.clone()).collect()
+    };
+    // Without the lattice the cap falls where it falls: after 12 kana.
+    let mut engine = make_chunk_engine(12);
+    engine.live.enabled = true;
+    for ch in typed.chars() {
+        engine.process_key(&press(ch));
+    }
+    assert_eq!(
+        readings(&engine),
+        ["かんじがぜんぜんよめない", "かんじがよめない"]
+    );
+    // With it, the chunk ends after the last phrase that leaves room for
+    // a word to go on into the next chunk: かんじが・ぜんぜん｜よめない….
+    let mut engine = super::lattice::lattice_engine();
+    engine.config.chunk_chars = 12;
+    engine.live.enabled = true;
+    for ch in typed.chars() {
+        engine.process_key(&press(ch));
+    }
+    assert_eq!(
+        readings(&engine),
+        ["かんじがぜんぜん", "よめないかんじがよめない"]
+    );
+    // The cut does not move while more is typed after it.
+    for ch in "kanji".chars() {
+        engine.process_key(&press(ch));
+    }
+    assert_eq!(readings(&engine)[0], "かんじがぜんぜん");
+}
diff --git a/karukan-im/core/src/core/engine/tests/colloc.rs b/karukan-im/core/src/core/engine/tests/colloc.rs
new file mode 100644
index 0000000..46ccc71
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/colloc.rs
@@ -0,0 +1,558 @@
+//! Collocations in the ranking (`engine::colloc`): which of several words
+//! read alike goes with the words around it.
+
+use std::sync::Arc;
+
+use karukan_engine::CollocData;
+
+use super::*;
+use crate::core::engine::cache::ModelRole;
+use crate::core::engine::colloc::key;
+use crate::core::engine::lattice::test_data::*;
+use crate::core::engine::rank::Purpose;
+
+/// Cats are kept (飼う) and books bought (買う), 飼う being the rarer
+/// word; nobody was seen buying a cat.
+fn engine(with_data: bool) -> InputMethodEngine {
+    let words = [
+        ("ねこ", NOUN, 3000, "猫"),
+        ("ほん", NOUN, 2500, "本"),
+        ("を", PARTICLE, 0, "を"),
+        ("かい", VERB, 2500, "買い"),
+        ("かい", VERB, 3300, "飼い"),
+        ("かい", VERB, 3400, "書い"),
+        ("かい", VERB, 2000, "かい"),
+        ("た", AUX, 0, "た"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(&words));
+    e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    if with_data {
+        e.dicts.colloc = Some(Arc::new(CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[
+                ("猫", 2000, false),
+                ("本", 5000, true),
+                ("買〜", 3000, true),
+                ("飼〜", 600, true),
+                ("書〜", 4000, true),
+            ],
+            &[("猫", "飼〜", 90), ("本", "買〜", 150), ("本", "書〜", 400)],
+        )));
+    }
+    e
+}
+
+fn score_after(engine: &mut InputMethodEngine, lctx: &str, reading: &str, scores: &[(&str, f32)]) {
+    for (surface, value) in scores {
+        engine
+            .score_cache
+            .insert(ModelRole::Main, reading, lctx, surface, *value);
+    }
+}
+
+fn score(engine: &mut InputMethodEngine, reading: &str, scores: &[(&str, f32)]) {
+    score_after(engine, "", reading, scores);
+}
+
+fn ranked_after(
+    engine: &mut InputMethodEngine,
+    lctx: &str,
+    reading: &str,
+    beam: &str,
+    purpose: Purpose,
+) -> Vec<String> {
+    engine
+        .rank(
+            reading,
+            lctx,
+            &[beam.to_string()],
+            purpose,
+            ModelRole::Main,
+            true,
+        )
+        .unwrap()
+        .list
+        .into_iter()
+        .map(|r| r.text)
+        .collect()
+}
+
+fn ranked(
+    engine: &mut InputMethodEngine,
+    reading: &str,
+    beam: &str,
+    purpose: Purpose,
+) -> Vec<String> {
+    ranked_after(engine, "", reading, beam, purpose)
+}
+
+#[test]
+fn a_word_is_named_by_its_stem_or_its_spelling() {
+    // Every form of an inflecting word is one word ...
+    assert_eq!(key("わたっ", "渡っ", true).as_deref(), Some("渡〜"));
+    assert_eq!(key("わたる", "渡る", true).as_deref(), Some("渡〜"));
+    assert_eq!(key("あつい", "厚い", true).as_deref(), Some("厚〜"));
+    // ... whichever way it is read: 描く is かく here and えがく in the
+    // text the data was counted from.
+    assert_eq!(key("かく", "描く", true), key("えがく", "描く", true));
+    // A noun is its spelling; kana counts as katakana, or as a noun of
+    // three characters and more.
+    assert_eq!(key("ほん", "本", false).as_deref(), Some("本"));
+    assert_eq!(key("かめら", "カメラ", false).as_deref(), Some("カメラ"));
+    assert_eq!(key("りんご", "りんご", false).as_deref(), Some("りんご"));
+    assert_eq!(key("こと", "こと", false), None);
+    assert_eq!(key("する", "する", true), None);
+}
+
+#[test]
+fn the_words_around_tell_namesakes_apart() {
+    // The model likes 猫を買った a little better (1 nat), and 買う is
+    // the commoner word: without the data that is the answer.
+    let scores = [
+        ("猫を買いた", -0.5),
+        ("猫を飼いた", -1.5),
+        ("猫を書いた", -6.0),
+    ];
+    let mut e = engine(false);
+    score(&mut e, "ねこをかいた", &scores);
+    assert_eq!(
+        ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Space)[0],
+        "猫を買いた"
+    );
+    // With it: cats are seen with 飼う 90 times where chance has 5, and
+    // with 買う never where chance has 24.
+    let mut e = engine(true);
+    score(&mut e, "ねこをかいた", &scores);
+    assert_eq!(
+        ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Space)[0],
+        "猫を飼いた"
+    );
+    // The same while typing, where the model's answer and the lattice's
+    // cheapest sentence are all there is: the namesake is offered.
+    let mut e = engine(true);
+    score(&mut e, "ねこをかいた", &scores);
+    let live = ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Live);
+    assert_eq!(live[0], "猫を飼いた");
+    // Books are bought, and written more often still — but the model is
+    // against it by 5 nats, and the two are not that far apart.
+    let mut e = engine(true);
+    score(
+        &mut e,
+        "ほんをかいた",
+        &[
+            ("本を買いた", -0.5),
+            ("本を書いた", -5.5),
+            ("本を飼いた", -7.0),
+        ],
+    );
+    assert_eq!(
+        ranked(&mut e, "ほんをかいた", "本を買いた", Purpose::Space)[0],
+        "本を買いた"
+    );
+}
+
+#[test]
+fn an_everyday_word_picked_once_gives_way_to_the_words_around() {
+    // 買う was picked once, for something bought. It is an everyday word
+    // with everyday namesakes, so the pick says "this user writes 買う
+    // too", not "never 飼う": a cat is still kept.
+    let mut e = engine(true);
+    e.learning.as_mut().unwrap().record_chosen("かい", "買い");
+    score(
+        &mut e,
+        "ねこをかいた",
+        &[("猫を買いた", -1.0), ("猫を飼いた", -1.5)],
+    );
+    assert_eq!(
+        ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Live)[0],
+        "猫を飼いた"
+    );
+    // Where the words around say nothing either way, the pick leads.
+    let mut e = engine(true);
+    e.learning.as_mut().unwrap().record_chosen("かい", "飼い");
+    score(&mut e, "かいた", &[("買いた", -0.5), ("飼いた", -1.5)]);
+    assert_eq!(
+        ranked(&mut e, "かいた", "買いた", Purpose::Live)[0],
+        "飼いた"
+    );
+}
+
+#[test]
+fn the_words_before_the_caret_are_neighbours_too() {
+    use crate::core::engine::colloc::context_words;
+    let e = engine(true);
+    let data = e.dicts.colloc.as_deref().unwrap();
+    let id = |key: &str| data.id(key).unwrap();
+    // A noun by its spelling, an inflecting word by its kanji stem; what
+    // the data does not know is passed over.
+    assert_eq!(context_words(data, "猫を"), [id("猫")]);
+    assert_eq!(
+        context_words(data, "カメラと本を買って"),
+        [id("本"), id("買〜")]
+    );
+    assert_eq!(context_words(data, "ねこを"), Vec::<u32>::new());
+    // Only the sentence being written: the data was counted within
+    // sentences.
+    assert_eq!(context_words(data, "猫を飼った。本を"), [id("本")]);
+    assert_eq!(context_words(data, "猫を飼った。"), Vec::<u32>::new());
+    // A noun that takes its okurigana with it is that noun, not the verb
+    // its kanji could begin.
+    let nouns = CollocData::from_tables(
+        1000,
+        1000,
+        &[
+            ("気持ち", 100, false),
+            ("気持〜", 5, true),
+            ("厚〜", 50, true),
+        ],
+        &[],
+    );
+    assert_eq!(
+        context_words(&nouns, "気持ちを"),
+        [nouns.id("気持ち").unwrap()]
+    );
+    assert_eq!(context_words(&nouns, "厚い"), [nouns.id("厚〜").unwrap()]);
+    // 猫を was converted before; かいた is typed now: the cat is next to
+    // it all the same.
+    let mut e = engine(true);
+    score_after(
+        &mut e,
+        "猫を",
+        "かいた",
+        &[("買いた", -0.5), ("飼いた", -1.5)],
+    );
+    assert_eq!(
+        ranked_after(&mut e, "猫を", "かいた", "買いた", Purpose::Live)[0],
+        "飼いた"
+    );
+    // After nothing, the commoner word the model likes.
+    let mut e = engine(true);
+    score(&mut e, "かいた", &[("買いた", -0.5), ("飼いた", -1.5)]);
+    assert_eq!(
+        ranked(&mut e, "かいた", "買いた", Purpose::Live)[0],
+        "買いた"
+    );
+}
+
+#[test]
+fn a_verb_left_in_kana_is_the_kanji_the_words_around_call_for() {
+    // かいた leads in kana: the kana is the commonest spelling in the
+    // lattice, and the model has 飼いた only half a nat behind. After
+    // 猫を the words around are plainly for 飼う (and against 買う).
+    let scores = [("かいた", -1.0), ("買いた", -2.5), ("飼いた", -1.5)];
+    let mut e = engine(true);
+    score_after(&mut e, "猫を", "かいた", &scores);
+    assert_eq!(
+        ranked_after(&mut e, "猫を", "かいた", "かいた", Purpose::Space)[0],
+        "飼いた"
+    );
+    // After nothing they say nothing, and the kana stays.
+    let mut e = engine(true);
+    score(&mut e, "かいた", &scores);
+    assert_eq!(
+        ranked(&mut e, "かいた", "かいた", Purpose::Space)[0],
+        "かいた"
+    );
+    // Where the model itself wants the kana (鼻をかむ, however often
+    // 鼻を噛む is written), the kana stays.
+    let scores = [("かいた", -0.3), ("買いた", -4.0), ("飼いた", -3.5)];
+    let mut e = engine(true);
+    score_after(&mut e, "猫を", "かいた", &scores);
+    assert_eq!(
+        ranked_after(&mut e, "猫を", "かいた", "かいた", Purpose::Space)[0],
+        "かいた"
+    );
+}
+
+#[test]
+fn a_pair_too_rare_for_the_table_says_nothing_against_a_word() {
+    let scores = [("猫を買いた", -0.5), ("猫を飼いた", -1.5)];
+    let with_table = |fewest: u32| {
+        let mut e = engine(true);
+        let data = CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[
+                ("猫", 2000, false),
+                ("買〜", 3000, true),
+                ("飼〜", 600, true),
+            ],
+            &[("猫", "飼〜", 90)],
+        );
+        e.dicts.colloc = Some(Arc::new(data.leaving_out_under(fewest)));
+        score(&mut e, "ねこをかいた", &scores);
+        ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Space)[0].clone()
+    };
+    // A table that leaves out pairs seen under 30 times: chance has 猫
+    // with 買う 24 times, so at most they were seen about as often as
+    // chance has it — and 猫 with 飼う 15 times as often.
+    assert_eq!(with_table(30), "猫を飼いた");
+    // One that leaves out pairs under 300: 猫 may have been seen with
+    // 買う 299 times for all it says. It says nothing against 買う, and
+    // the model's answer stands.
+    assert_eq!(with_table(300), "猫を買いた");
+}
+
+#[test]
+fn one_word_written_two_ways_is_supported_as_one() {
+    // 観にいく and 観に行く are one word; the data knows the first by its
+    // stem (観〜) and cannot look the second up. What it says for the
+    // one, it says for the other: only 見に行く (見にいく) is another
+    // word.
+    let words = [
+        ("えいが", NOUN, 2500, "映画"),
+        ("を", PARTICLE, 0, "を"),
+        ("みにいく", VERB, 2400, "見に行く"),
+        ("みにいく", VERB, 2500, "観に行く"),
+        ("みにいく", VERB, 2600, "観にいく"),
+        ("みにいく", VERB, 2700, "見にいく"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(&words));
+    e.dicts.colloc = Some(Arc::new(CollocData::from_tables(
+        1_000_000,
+        2_000_000,
+        &[
+            ("映画", 3000, false),
+            ("観〜", 500, true),
+            ("見〜", 8000, true),
+        ],
+        &[("映画", "観〜", 200), ("映画", "見〜", 60)],
+    )));
+    score(
+        &mut e,
+        "えいがをみにいく",
+        &[
+            ("映画を見に行く", -0.5),
+            ("映画を観に行く", -1.0),
+            ("映画を観にいく", -3.0),
+        ],
+    );
+    assert_eq!(
+        ranked(&mut e, "えいがをみにいく", "映画を見に行く", Purpose::Space)[0],
+        "映画を観に行く"
+    );
+}
+
+#[test]
+fn a_word_the_data_does_not_have_gives_way_only_to_plain_evidence() {
+    // A table without 買う: nothing is known for or against it.
+    let with_cats_kept = |times: u32| {
+        let mut e = engine(true);
+        e.dicts.colloc = Some(Arc::new(CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[("猫", 2000, false), ("飼〜", 600, true)],
+            &[("猫", "飼〜", times)],
+        )));
+        score(
+            &mut e,
+            "ねこをかいた",
+            &[("猫を買いた", -0.5), ("猫を飼いた", -1.5)],
+        );
+        ranked(&mut e, "ねこをかいた", "猫を買いた", Purpose::Space)[0].clone()
+    };
+    // Cats seen with 飼う 15 times as often as chance has it: plainly
+    // 飼う, and the unknown word gives way.
+    assert_eq!(with_cats_kept(90), "猫を飼いた");
+    // Three times as often: 飼う is supported, and would lead over a word
+    // the data has against it — but not over one it knows nothing of.
+    assert_eq!(with_cats_kept(20), "猫を買いた");
+}
+
+#[test]
+fn a_kanji_the_words_around_speak_against_does_not_replace_the_kana() {
+    // With `kanji_preference`, かいた in kana gives way to a kanji the
+    // model has at most 2 nats behind: 買いた, were it not for the cat —
+    // and 飼いた is too far behind to the model. The kana stays.
+    let scores = [("かいた", -1.0), ("買いた", -1.2), ("飼いた", -4.5)];
+    let mut e = engine(true);
+    e.config.kanji_preference = 2.0;
+    score_after(&mut e, "猫を", "かいた", &scores);
+    assert_eq!(
+        ranked_after(&mut e, "猫を", "かいた", "かいた", Purpose::Space)[0],
+        "かいた"
+    );
+    // After nothing, the words around say nothing, and the kanji leads.
+    let mut e = engine(true);
+    e.config.kanji_preference = 2.0;
+    score(&mut e, "かいた", &scores);
+    assert_eq!(
+        ranked(&mut e, "かいた", "かいた", Purpose::Space)[0],
+        "買いた"
+    );
+}
+
+#[test]
+fn the_margin_of_a_kanji_spoken_against_goes_to_the_one_spoken_for() {
+    // かい in kana is the rare spelling here, next to 買い: 買い may be 4
+    // nats behind the kana to the model and still take its place, with
+    // no `kanji_preference` asked. 飼い is not common enough for that.
+    let words = [
+        ("ねこ", NOUN, 3000, "猫"),
+        ("を", PARTICLE, 0, "を"),
+        ("かい", VERB, 4000, "かい"),
+        ("かい", VERB, 2500, "買い"),
+        ("かい", VERB, 3300, "飼い"),
+        ("た", AUX, 0, "た"),
+    ];
+    let scores = [("かいた", -0.5), ("買いた", -3.0), ("飼いた", -3.5)];
+    let engine = || {
+        let mut e = engine(true);
+        e.dicts.lattice = Some(tiny(&words));
+        e
+    };
+    // After nothing: 買いた.
+    let mut e = engine();
+    score(&mut e, "かいた", &scores);
+    assert_eq!(
+        ranked(&mut e, "かいた", "かいた", Purpose::Space)[0],
+        "買いた"
+    );
+    // After 猫を the words around speak against 買う and for 飼う: the
+    // kana is as rare a spelling next to 飼い, and 飼いた it is.
+    let mut e = engine();
+    score_after(&mut e, "猫を", "かいた", &scores);
+    assert_eq!(
+        ranked_after(&mut e, "猫を", "かいた", "かいた", Purpose::Space)[0],
+        "飼いた"
+    );
+}
+
+#[test]
+fn a_compound_the_data_does_not_have_is_near_as_the_word_it_begins_with() {
+    // 子猫用 is one word to the lattice and none to the data, which was
+    // counted from text cut 子猫|用: next to かいた it is 子猫.
+    let words = [
+        ("こねこよう", NOUN, 3500, "子猫用"),
+        ("に", PARTICLE, 0, "に"),
+        ("かい", VERB, 2500, "買い"),
+        ("かい", VERB, 3300, "飼い"),
+        ("た", AUX, 0, "た"),
+    ];
+    let scores = [("子猫用に買いた", -0.5), ("子猫用に飼いた", -1.5)];
+    let with = |kitten: &str| {
+        let mut e = engine(true);
+        e.dicts.lattice = Some(tiny(&words));
+        e.dicts.colloc = Some(Arc::new(CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[
+                (kitten, 2000, false),
+                ("買〜", 3000, true),
+                ("飼〜", 600, true),
+            ],
+            &[(kitten, "飼〜", 90)],
+        )));
+        score(&mut e, "こねこようにかいた", &scores);
+        ranked(
+            &mut e,
+            "こねこようにかいた",
+            "子猫用に買いた",
+            Purpose::Space,
+        )[0]
+        .clone()
+    };
+    assert_eq!(with("子猫"), "子猫用に飼いた");
+    // Not by its last character, and not by one character alone.
+    assert_eq!(with("用"), "子猫用に買いた");
+    assert_eq!(with("子"), "子猫用に買いた");
+}
+
+#[test]
+fn the_word_next_to_it_may_say_more_than_the_two_around() {
+    // Books are bought and cats are not. 猫と本を かいた: within two
+    // words of かいた stands the cat, which speaks against 買う as much
+    // as the book speaks for it — and nothing would be left to hold
+    // against 書く, which the model likes better. But what is bought
+    // is the book, right next to it: that word alone says more.
+    let words = [
+        ("ねこ", NOUN, 3000, "猫"),
+        ("と", PARTICLE, 0, "と"),
+        ("ほん", NOUN, 2500, "本"),
+        ("を", PARTICLE, 0, "を"),
+        ("かい", VERB, 2500, "買い"),
+        ("かい", VERB, 3400, "書い"),
+        ("た", AUX, 0, "た"),
+    ];
+    let scores = [("猫と本を書いた", -0.3), ("猫と本を買いた", -1.5)];
+    let data = || {
+        CollocData::from_tables(
+            1_000_000,
+            2_000_000,
+            &[
+                ("猫", 2000, false),
+                ("本", 5000, true),
+                ("買〜", 3000, true),
+                ("書〜", 50, true),
+            ],
+            &[("本", "買〜", 400)],
+        )
+    };
+    let mut e = engine(false);
+    e.dicts.lattice = Some(tiny(&words));
+    score(&mut e, "ねことほんをかいた", &scores);
+    assert_eq!(
+        ranked(
+            &mut e,
+            "ねことほんをかいた",
+            "猫と本を書いた",
+            Purpose::Space
+        )[0],
+        "猫と本を書いた"
+    );
+    let mut e = engine(false);
+    e.dicts.lattice = Some(tiny(&words));
+    e.dicts.colloc = Some(Arc::new(data()));
+    score(&mut e, "ねことほんをかいた", &scores);
+    assert_eq!(
+        ranked(
+            &mut e,
+            "ねことほんをかいた",
+            "猫と本を書いた",
+            Purpose::Space
+        )[0],
+        "猫と本を買いた"
+    );
+}
+
+#[test]
+fn the_words_after_a_phrase_are_neighbours_too() {
+    use crate::core::engine::colloc::context_words_after;
+    let e = engine(true);
+    let data = e.dicts.colloc.as_deref().unwrap();
+    let id = |key: &str| data.id(key).unwrap();
+    // Up to the end of the sentence.
+    assert_eq!(context_words_after(data, "を買った。猫が"), [id("買〜")]);
+    assert_eq!(context_words_after(data, "。猫が"), Vec::<u32>::new());
+    // かい before た and 猫: a phrase taken out of the middle of a
+    // conversion knows what follows it. (飼い猫, as it were.)
+    let scores = [("買い", -0.5), ("飼い", -1.5)];
+    let rank = |rctx: &str| {
+        let mut e = engine(true);
+        score(&mut e, "かい", &scores);
+        e.rank_between(
+            "かい",
+            "",
+            rctx,
+            &["買い".to_string()],
+            Purpose::Phrase {
+                first: true,
+                last: false,
+            },
+            ModelRole::Main,
+            true,
+        )
+        .unwrap()
+        .list[0]
+            .text
+            .clone()
+    };
+    assert_eq!(rank(""), "買い");
+    assert_eq!(rank("猫"), "飼い");
+    assert_eq!(rank("。猫"), "買い");
+}
diff --git a/karukan-im/core/src/core/engine/tests/commit_on_input.rs b/karukan-im/core/src/core/engine/tests/commit_on_input.rs
new file mode 100644
index 0000000..1c4ceba
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/commit_on_input.rs
@@ -0,0 +1,173 @@
+//! `[conversion] commit_on_input`: a printable keystroke during an
+//! unfiltered conversion commits the selection and starts the next
+//! composition with it (MS-IME / mozc style).
+
+use super::*;
+
+/// Engine with `commit_on_input` on and a user dictionary entry
+/// あい → 藍, so the conversion's first candidate is deterministic.
+fn commit_on_input_engine() -> InputMethodEngine {
+    let mut engine = InputMethodEngine::with_config(EngineConfig {
+        commit_on_input: true,
+        ..EngineConfig::default()
+    });
+    engine.converters.kanji = None;
+    engine.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
+    ));
+    engine
+}
+
+/// Type あい and press Space.
+fn convert_ai(engine: &mut InputMethodEngine) {
+    engine.process_key(&press('a'));
+    engine.process_key(&press('i'));
+    engine.process_key(&press_key(Keysym::SPACE));
+    assert!(matches!(engine.state(), InputState::Conversion { .. }));
+    assert_eq!(engine.candidates().unwrap().selected_text(), Some("藍"));
+}
+
+fn committed(result: &EngineResult) -> Option<String> {
+    result.actions.iter().find_map(|a| match a {
+        EngineAction::Commit(text) => Some(text.clone()),
+        _ => None,
+    })
+}
+
+#[test]
+fn test_typing_commits_selection_and_starts_next_composition() {
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press('k'));
+    assert!(result.consumed);
+    assert_eq!(committed(&result).as_deref(), Some("藍"));
+    assert!(matches!(engine.state(), InputState::Composing { .. }));
+
+    // The keystroke opened the next composition: k + a → か.
+    engine.process_key(&press('a'));
+    assert_eq!(engine.input_buf.reading(), "か");
+    assert_eq!(engine.preedit().unwrap().text(), "か");
+
+    // Enter commits only the new composition.
+    let result = engine.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(committed(&result).as_deref(), Some("か"));
+}
+
+#[test]
+fn test_commit_precedes_the_new_preedit() {
+    // The frontend commits, resets the panel, then draws the new preedit,
+    // so Commit must come before UpdatePreedit in the same result.
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press('a'));
+    let commit_at = result
+        .actions
+        .iter()
+        .position(|a| matches!(a, EngineAction::Commit(_)))
+        .expect("commit action");
+    let preedit_at = result
+        .actions
+        .iter()
+        .rposition(|a| matches!(a, EngineAction::UpdatePreedit(_)))
+        .expect("preedit action");
+    assert!(commit_at < preedit_at);
+    assert_eq!(engine.preedit().unwrap().text(), "あ");
+}
+
+#[test]
+fn test_committed_text_is_learned() {
+    let mut engine = commit_on_input_engine();
+    engine.learning = Some(LearningCache::new(LearningConfig::default()));
+    convert_ai(&mut engine);
+    // Pick the second candidate so the record is not just the default.
+    engine.process_key(&press_key(Keysym::SPACE));
+    let picked = engine
+        .candidates()
+        .unwrap()
+        .selected_text()
+        .unwrap()
+        .to_string();
+
+    let result = engine.process_key(&press('k'));
+    assert_eq!(committed(&result).as_deref(), Some(picked.as_str()));
+    let learned = engine.learning.as_ref().unwrap().lookup("あい");
+    assert!(
+        learned.iter().any(|(surface, _)| surface == &picked),
+        "learned: {learned:?}"
+    );
+}
+
+#[test]
+fn test_digit_commits_and_starts_a_new_composition() {
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press('2'));
+    assert_eq!(committed(&result).as_deref(), Some("藍"));
+    assert_eq!(engine.input_buf.reading(), "2");
+}
+
+#[test]
+fn test_punctuation_commits_and_starts_a_new_composition() {
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press(','));
+    assert_eq!(committed(&result).as_deref(), Some("藍"));
+    assert_eq!(engine.preedit().unwrap().text(), "、");
+}
+
+#[test]
+fn test_shift_letter_commits_and_starts_direct_input() {
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press_shift('L'));
+    assert_eq!(committed(&result).as_deref(), Some("藍"));
+    assert!(engine.mode.current() == InputMode::Alphabet);
+    assert_eq!(engine.preedit().unwrap().text(), "L");
+}
+
+#[test]
+fn test_committed_text_becomes_left_context() {
+    let mut engine = commit_on_input_engine();
+    engine.set_surrounding_context("今日は", "");
+    convert_ai(&mut engine);
+
+    engine.process_key(&press('k'));
+    let left = engine
+        .surrounding_context
+        .as_ref()
+        .and_then(|c| c.left.clone());
+    assert_eq!(left.as_deref(), Some("今日は藍"));
+}
+
+#[test]
+fn test_filtered_view_still_refines() {
+    // Inside a narrowed source view typing is a search: it keeps refining.
+    let mut engine = commit_on_input_engine();
+    convert_ai(&mut engine);
+    engine.process_key(&press_ctrl(Keysym::KEY_I));
+    assert!(engine.state.filter().is_some());
+
+    let result = engine.process_key(&press('k'));
+    assert!(
+        committed(&result).is_none(),
+        "a filtered view must not commit"
+    );
+    assert!(matches!(engine.state(), InputState::Conversion { .. }));
+}
+
+#[test]
+fn test_off_keeps_refining() {
+    let mut engine = commit_on_input_engine();
+    engine.config.commit_on_input = false;
+    convert_ai(&mut engine);
+
+    let result = engine.process_key(&press('k'));
+    assert!(committed(&result).is_none());
+    engine.process_key(&press('a'));
+    assert_eq!(engine.input_buf.reading(), "あいか");
+}
diff --git a/karukan-im/core/src/core/engine/tests/conversion.rs b/karukan-im/core/src/core/engine/tests/conversion.rs
index 27d3a12..2d343ef 100644
--- a/karukan-im/core/src/core/engine/tests/conversion.rs
+++ b/karukan-im/core/src/core/engine/tests/conversion.rs
@@ -101,9 +101,9 @@ fn test_bare_digit_during_conversion_refines_instead_of_selecting() {
     // Digits are plain text input everywhere: during conversion they extend
     // the reading like any printable char, never select a candidate.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -118,12 +118,12 @@ fn test_bare_digit_during_conversion_refines_instead_of_selecting() {
 #[test]
 fn test_ctrl_digit_selects_candidate_during_conversion() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[
             {"surface":"藍","score":2.0},
             {"surface":"愛","score":1.0}
         ]}]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -148,9 +148,9 @@ fn test_ctrl_digit_selects_candidate_while_composing() {
     // commits straight from it — no Space needed first.
     let mut engine = InputMethodEngine::new();
     engine.converters.kanji = None;
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     let result = engine.process_key(&press('i'));
@@ -270,12 +270,12 @@ fn test_ctrl_b_in_conversion_moves_caret_like_left() {
 fn test_shift_space_steps_back_a_candidate() {
     // Shift+Space is prev-candidate, the mirror of Space, like Shift+Tab.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[
             {"surface":"藍","score":2.0},
             {"surface":"愛","score":1.0}
         ]}]"#,
-    )));
+    ));
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
     engine.process_key(&press_key(Keysym::SPACE));
diff --git a/karukan-im/core/src/core/engine/tests/exact_only.rs b/karukan-im/core/src/core/engine/tests/exact_only.rs
new file mode 100644
index 0000000..9fe46d1
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/exact_only.rs
@@ -0,0 +1,194 @@
+//! `prediction = false` and `alphabet_candidates = false`: only candidates
+//! whose reading is the typed one, and no Latin-only dictionary surfaces
+//! for a kana reading. ＠ lookups keep their English skill names.
+
+use super::*;
+
+fn engine(json: &str, prediction: bool, alphabet: bool) -> InputMethodEngine {
+    let mut engine = InputMethodEngine::new();
+    engine.converters.kanji = None;
+    engine.config.prediction = prediction;
+    engine.config.alphabet_candidates = alphabet;
+    engine.dicts.system = Some(dict_from_json(json));
+    engine
+}
+
+fn convert(engine: &mut InputMethodEngine, romaji: &str) -> Vec<String> {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+    engine.process_key(&press_key(Keysym::SPACE));
+    engine
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+const DICT: &str = r#"[
+    {"reading":"かい","candidates":[{"surface":"会","score":0.0},{"surface":"KAI","score":1.0},{"surface":"ｋａｉ","score":2.0},{"surface":"χ","score":3.0}]},
+    {"reading":"かいぎ","candidates":[{"surface":"会議","score":0.0}]},
+    {"reading":"＠しろこ","candidates":[{"surface":"砂狼シロコ","score":0.0},{"surface":"WHITE FANG 465","score":1.0}]}
+]"#;
+
+#[test]
+fn no_completion_of_a_longer_reading() {
+    let mut e = engine(DICT, false, true);
+    let list = convert(&mut e, "kai");
+    assert!(list.contains(&"会".to_string()), "{list:?}");
+    assert!(!list.contains(&"会議".to_string()), "{list:?}");
+}
+
+#[test]
+fn prediction_on_keeps_the_completion() {
+    let mut e = engine(DICT, true, true);
+    assert!(convert(&mut e, "kai").contains(&"会議".to_string()));
+}
+
+#[test]
+fn no_learned_completion_of_a_longer_reading() {
+    let mut e = engine(DICT, false, true);
+    e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    e.learning.as_mut().unwrap().record("あわせて", "合わせて");
+    let list = convert(&mut e, "a");
+    assert!(!list.contains(&"合わせて".to_string()), "{list:?}");
+}
+
+#[test]
+fn no_latin_surface_for_a_kana_reading() {
+    let mut e = engine(DICT, false, false);
+    let list = convert(&mut e, "kai");
+    assert!(
+        !list.iter().any(|t| t == "KAI" || t == "ｋａｉ"),
+        "{list:?}"
+    );
+    assert!(
+        list.contains(&"χ".to_string()),
+        "Greek is not romaji: {list:?}"
+    );
+}
+
+#[test]
+fn latin_surfaces_stay_when_allowed() {
+    let mut e = engine(DICT, false, true);
+    assert!(convert(&mut e, "kai").contains(&"KAI".to_string()));
+}
+
+#[test]
+fn character_lookup_keeps_english_skills_and_order() {
+    let mut e = engine(DICT, false, false);
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"＠しろこ","candidates":[{"surface":"砂狼シロコ","score":0.0},{"surface":"WHITE FANG 465","score":1.0}]}]"#,
+    ));
+    let list = convert(&mut e, "@siroko");
+    assert_eq!(list[0], "砂狼シロコ", "{list:?}");
+    assert!(list.contains(&"WHITE FANG 465".to_string()), "{list:?}");
+}
+
+#[test]
+fn latin_only_detection() {
+    use crate::core::engine::conversion::is_latin_only;
+    assert!(is_latin_only("KAI"));
+    assert!(is_latin_only("LuLu!!"));
+    assert!(is_latin_only("ｒｕｒｕ"));
+    assert!(is_latin_only("LU LU LU"));
+    assert!(!is_latin_only("χ"));
+    assert!(!is_latin_only("465"));
+    assert!(!is_latin_only("ルル"));
+    assert!(!is_latin_only("G戦杖"));
+}
+
+#[test]
+fn no_latin_word_swap_for_a_kana_reading() {
+    // The swap step rewrites one word of the model's sentence with its
+    // other dictionary spellings: るる → Lulu must not come back that way.
+    let json = r#"[{"reading":"るる","candidates":[{"surface":"縷々","score":0.0},{"surface":"Lulu","score":1.0}]}]"#;
+    let mut e = engine(json, false, false);
+    seed_model_cache(&mut e, "ルル", "", &["ルル"]);
+    let list = convert(&mut e, "ruru");
+    assert!(list.contains(&"縷々".to_string()), "{list:?}");
+    assert!(!list.contains(&"Lulu".to_string()), "{list:?}");
+}
+
+#[test]
+fn no_latin_model_sentence_for_a_kana_reading() {
+    let mut e = engine(
+        r#"[{"reading":"ん","candidates":[{"surface":"ン","score":0.0}]}]"#,
+        false,
+        false,
+    );
+    seed_model_cache(&mut e, "ルル", "", &["Lulu", "ルル"]);
+    let list = convert(&mut e, "ruru");
+    assert_eq!(list[0], "ルル", "{list:?}");
+    assert!(!list.contains(&"Lulu".to_string()), "{list:?}");
+}
+
+#[test]
+fn answered_character_lookup_skips_the_model() {
+    let mut e = engine(
+        r#"[{"reading":"ん","candidates":[{"surface":"ン","score":0.0}]}]"#,
+        false,
+        false,
+    );
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"＠こいし","candidates":[{"surface":"古明地こいし","score":0.0}]}]"#,
+    ));
+    seed_model_cache(&mut e, "＠コイシ", "", &["＠小石"]);
+    let list = convert(&mut e, "@koisi");
+    assert_eq!(list[0], "古明地こいし", "{list:?}");
+    assert!(!list.contains(&"＠小石".to_string()), "{list:?}");
+}
+
+#[test]
+fn live_conversion_keeps_kana_instead_of_latin() {
+    let mut e = engine(
+        r#"[{"reading":"ん","candidates":[{"surface":"ン","score":0.0}]}]"#,
+        false,
+        false,
+    );
+    e.live.enabled = true;
+    seed_model_cache(&mut e, "ルル", "", &["lulu"]);
+    e.process_key(&press('r'));
+    e.process_key(&press('u'));
+    e.process_key(&press('r'));
+    e.process_key(&press('u'));
+    assert_eq!(e.chunks[0].converted, "るる");
+    assert_ne!(e.preedit().unwrap().text(), "lulu");
+}
+
+#[test]
+fn live_conversion_leaves_a_character_lookup_as_typed() {
+    let mut e = engine(
+        r#"[{"reading":"ん","candidates":[{"surface":"ン","score":0.0}]}]"#,
+        false,
+        false,
+    );
+    e.live.enabled = true;
+    seed_model_cache(&mut e, "＠コイシ", "", &["＠小石"]);
+    for ch in "@koisi".chars() {
+        e.process_key(&press(ch));
+    }
+    assert_eq!(e.preedit().unwrap().text(), "＠こいし");
+}
+
+#[test]
+fn no_romaji_fragment_in_a_kana_readings_model_answers() {
+    use crate::core::engine::conversion::has_romaji_fragment;
+    assert!(has_romaji_fragment("mimiが好きです"));
+    assert!(has_romaji_fragment("macoら"));
+    assert!(!has_romaji_fragment("Tシャツ"));
+    assert!(!has_romaji_fragment("USBメモリ"));
+    assert!(!has_romaji_fragment("iPhone"));
+    assert!(!has_romaji_fragment("耳が好きです"));
+
+    let mut e = engine(
+        r#"[{"reading":"ん","candidates":[{"surface":"ン","score":0.0}]}]"#,
+        false,
+        false,
+    );
+    seed_model_cache(&mut e, "マコラ", "", &["macoら", "まこら"]);
+    let list = convert(&mut e, "makora");
+    assert!(!list.contains(&"macoら".to_string()), "{list:?}");
+}
diff --git a/karukan-im/core/src/core/engine/tests/lattice.rs b/karukan-im/core/src/core/engine/tests/lattice.rs
new file mode 100644
index 0000000..9015c57
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/lattice.rs
@@ -0,0 +1,407 @@
+//! The word lattice (`engine::lattice`): cheapest sentences, the price of
+//! a given sentence, phrases, and what the learning record does to it.
+
+use super::*;
+use crate::core::engine::lattice::test_data::*;
+use crate::core::engine::lattice::{Edge, Origin, stem};
+
+/// A lattice with the words of a few small sentences.
+pub(super) fn words() -> Vec<(&'static str, u16, i16, &'static str)> {
+    vec![
+        ("かんじ", NOUN, 3000, "感じ"),
+        ("かんじ", NOUN, 3900, "漢字"),
+        ("かんじ", NOUN, 6500, "幹事"),
+        ("かん", NOUN, 4000, "缶"),
+        ("じ", NOUN, 3500, "字"),
+        ("が", PARTICLE, 0, "が"),
+        ("に", PARTICLE, 0, "に"),
+        ("を", PARTICLE, 0, "を"),
+        ("は", PARTICLE, 0, "は"),
+        ("で", PARTICLE, 0, "で"),
+        ("の", PARTICLE, 0, "の"),
+        ("よめ", VERB, 2500, "読め"),
+        ("よめ", NOUN, 4500, "嫁"),
+        ("かい", VERB, 2600, "書い"),
+        ("かい", VERB, 3300, "描い"),
+        ("かい", NOUN, 3000, "会"),
+        ("た", AUX, 0, "た"),
+        ("ない", AUX, 0, "ない"),
+        ("むのう", NOUN, 4500, "無能"),
+        ("すぎる", BOUND_VERB, 0, "すぎる"),
+        ("すぎる", BOUND_VERB, 1, "過ぎる"),
+        ("すぎ", BOUND_VERB, 0, "すぎ"),
+        ("すぎ", BOUND_VERB, 1, "過ぎ"),
+        ("すぎ", NOUN, 4200, "杉"),
+        ("ここ", NOUN, 1000, "ここ"),
+        ("はきもの", NOUN, 5200, "履物"),
+        ("きもの", NOUN, 3500, "着物"),
+        ("ぬい", VERB, 2800, "脱い"),
+        ("だ", AUX, 0, "だ"),
+        ("え", NOUN, 3000, "絵"),
+        ("ぜんぜん", ADVERB, 2500, "全然"),
+        ("ぜんぜん", ADVERB, 3100, "ぜんぜん"),
+        ("はね", VERB, 3800, "はね"),
+        ("はね", VERB, 4400, "跳ね"),
+        ("はね", VERB, 5300, "撥ね"),
+        ("はね", NOUN, 3000, "羽"),
+        ("きれい", NOUN, 2000, "きれい"),
+        ("きれい", NOUN, 2600, "綺麗"),
+        ("やり", VERB, 2300, "やり"),
+        ("やり", VERB, 4700, "遣り"),
+    ]
+}
+
+pub(super) fn lattice_engine() -> InputMethodEngine {
+    let mut engine = InputMethodEngine::new();
+    engine.config.prediction = false;
+    engine.config.alphabet_candidates = false;
+    engine.dicts.lattice = Some(tiny(&words()));
+    engine.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    engine
+}
+
+fn texts(engine: &InputMethodEngine, reading: &str, k: usize) -> Vec<String> {
+    engine
+        .lattice(reading)
+        .unwrap()
+        .nbest(Edge::Closed, Edge::Closed, k)
+        .iter()
+        .map(|path| path.text())
+        .collect()
+}
+
+#[test]
+fn there_is_no_lattice_without_the_data() {
+    let engine = InputMethodEngine::new();
+    assert!(engine.lattice("かんじ").is_none());
+}
+
+#[test]
+fn the_cheapest_sentences_come_first_and_each_only_once() {
+    let engine = lattice_engine();
+    let found = texts(&engine, "かんじがよめない", 3);
+    assert_eq!(found[0], "感じが読めない");
+    assert_eq!(found[1], "漢字が読めない");
+    assert_eq!(found.len(), 3);
+    let mut unique = found.clone();
+    unique.dedup();
+    assert_eq!(unique, found);
+    // Costs are reported as they are, in ascending order.
+    let lattice = engine.lattice("かんじがよめない").unwrap();
+    let paths = lattice.nbest(Edge::Closed, Edge::Closed, 5);
+    assert!(paths.windows(2).all(|pair| pair[0].cost <= pair[1].cost));
+    assert_eq!(
+        paths[0].cost,
+        lattice.path_cost(&paths[0].nodes, Edge::Closed, Edge::Closed)
+    );
+}
+
+#[test]
+fn grammar_decides_where_the_words_are_cut() {
+    // ここで|はきものを: a particle after a particle is dear, so では + 着物
+    // loses to で + 履物 here (in the real data では is a word and wins).
+    let engine = lattice_engine();
+    assert_eq!(
+        texts(&engine, "ここではきものをぬいだ", 1),
+        ["ここで履物を脱いだ"]
+    );
+    assert!(
+        texts(&engine, "ここではきものをぬいだ", 8).contains(&"ここでは着物を脱いだ".to_string())
+    );
+}
+
+#[test]
+fn kana_without_a_word_still_gets_through() {
+    let engine = lattice_engine();
+    let lattice = engine.lattice("かんじぴ").unwrap();
+    let best = &lattice.nbest(Edge::Closed, Edge::Closed, 1)[0];
+    assert_eq!(best.text(), "感じぴ");
+    assert_eq!(best.nodes.last().unwrap().origin, Origin::Kana);
+}
+
+#[test]
+fn digits_letters_and_symbols_pass_through_as_one_word_each() {
+    let engine = lattice_engine();
+    let lattice = engine.lattice("18かんじABC、え").unwrap();
+    let best = &lattice.nbest(Edge::Closed, Edge::Closed, 1)[0];
+    assert_eq!(best.text(), "18感じABC、絵");
+    let through: Vec<&str> = best
+        .nodes
+        .iter()
+        .filter(|n| n.origin == Origin::Through)
+        .map(|n| n.surface.as_str())
+        .collect();
+    assert_eq!(through, ["18", "ABC", "、"]);
+}
+
+#[test]
+fn any_sentence_can_be_priced_and_made_up_words_are_dear() {
+    let engine = lattice_engine();
+    let lattice = engine.lattice("かんじがよめない").unwrap();
+    let known = lattice
+        .price("漢字が読めない", Edge::Closed, Edge::Closed)
+        .unwrap();
+    assert_eq!(known.text(), "漢字が読めない");
+    assert!(known.nodes.iter().all(|n| n.origin == Origin::Data));
+    // 完治 is in no dictionary: priced as a guess, far above real words.
+    let guessed = lattice
+        .price("完治が読めない", Edge::Closed, Edge::Closed)
+        .unwrap();
+    assert_eq!(guessed.nodes[0].origin, Origin::Guess);
+    assert_eq!(guessed.nodes[0].end, 3);
+    assert!(
+        guessed.cost > known.cost + 8000,
+        "{} {}",
+        guessed.cost,
+        known.cost
+    );
+    // Katakana for the same kana is a cheaper guess.
+    let katakana = lattice
+        .price("カンジが読めない", Edge::Closed, Edge::Closed)
+        .unwrap();
+    assert!(katakana.cost < guessed.cost);
+    // Width does not matter; text that is not this reading has no price.
+    let lattice = engine.lattice("かんじ!").unwrap();
+    assert!(
+        lattice
+            .price("漢字！", Edge::Closed, Edge::Closed)
+            .is_some()
+    );
+    assert!(
+        lattice
+            .price("漢字が", Edge::Closed, Edge::Closed)
+            .is_none()
+    );
+    let lattice = engine.lattice("かんじ").unwrap();
+    assert!(
+        lattice.price("感", Edge::Closed, Edge::Closed).is_some(),
+        "one kanji for all the kana"
+    );
+    assert!(lattice.price("", Edge::Closed, Edge::Closed).is_none());
+}
+
+#[test]
+fn a_path_is_cut_into_phrases_where_a_new_word_begins() {
+    let engine = lattice_engine();
+    let lattice = engine.lattice("かんじがぜんぜんよめない").unwrap();
+    let best = &lattice.nbest(Edge::Closed, Edge::Closed, 1)[0];
+    let phrases: Vec<String> = lattice.phrases(best).into_iter().map(|p| p.text).collect();
+    assert_eq!(phrases, ["感じが", "全然", "読めない"]);
+    let ranges: Vec<_> = lattice
+        .phrases(best)
+        .into_iter()
+        .map(|p| p.reading)
+        .collect();
+    assert_eq!(ranges, [0..4, 4..8, 8..12]);
+    // Symbols and digits are phrases of their own.
+    let lattice = engine.lattice("かんじ、18え").unwrap();
+    let best = &lattice.nbest(Edge::Closed, Edge::Closed, 1)[0];
+    let phrases: Vec<String> = lattice.phrases(best).into_iter().map(|p| p.text).collect();
+    assert_eq!(phrases, ["感じ", "、", "18", "絵"]);
+}
+
+#[test]
+fn the_edges_change_what_is_cheapest() {
+    let engine = lattice_engine();
+    let lattice = engine.lattice("がよめない").unwrap();
+    // After a noun が is the particle; at the very start a particle is dear
+    // but still what the words say.
+    let after_noun = lattice.nbest(Edge::Id(NOUN), Edge::Closed, 1)[0].cost;
+    let at_start = lattice.nbest(Edge::Closed, Edge::Closed, 1)[0].cost;
+    let unknown = lattice.nbest(Edge::Open, Edge::Open, 1)[0].cost;
+    assert!(after_noun < at_start);
+    assert!(unknown < after_noun);
+}
+
+#[test]
+fn what_the_user_picked_is_marked_and_the_search_is_left_alone() {
+    let mut engine = lattice_engine();
+    engine
+        .learning
+        .as_mut()
+        .unwrap()
+        .record_chosen("かんじ", "漢字");
+    // The lattice names the sentences it would name for anybody (the
+    // user's spellings are put into them by the ranking) ...
+    assert_eq!(texts(&engine, "かんじがよめない", 1), ["感じが読めない"]);
+    let lattice = engine.lattice("かんじがよめない").unwrap();
+    // ... and the picked word is marked.
+    let picked = lattice
+        .words_at(0)
+        .iter()
+        .find(|n| n.surface == "漢字")
+        .unwrap();
+    assert_eq!(picked.learned, 1.0);
+    let best = &lattice.nbest(Edge::Closed, Edge::Closed, 1)[0];
+    assert_eq!(
+        best.cost,
+        lattice.path_cost(&best.nodes, Edge::Closed, Edge::Closed)
+    );
+    // A word only the learning record has becomes a word of the lattice.
+    engine
+        .learning
+        .as_mut()
+        .unwrap()
+        .record_chosen("かんじ", "完治");
+    let lattice = engine.lattice("かんじが").unwrap();
+    let taught = lattice
+        .words_at(0)
+        .iter()
+        .find(|n| n.surface == "完治")
+        .unwrap();
+    assert_eq!(taught.origin, Origin::Learned);
+    assert_eq!(taught.learned, 1.0);
+    // The older pick still counts, a little.
+    let older = lattice
+        .words_at(0)
+        .iter()
+        .find(|n| n.surface == "漢字")
+        .unwrap();
+    assert!(older.learned > 0.0 && older.learned < 1.0);
+}
+
+#[test]
+fn a_verb_picked_in_one_form_is_wanted_in_all_and_kana_can_be_wanted_too() {
+    let mut engine = lattice_engine();
+    assert_eq!(stem("すぎる", "過ぎる"), Some(("す".into(), "過".into())));
+    assert_eq!(stem("かいた", "書いた"), Some(("か".into(), "書".into())));
+    assert_eq!(stem("かんじ", "漢字"), None, "no okurigana");
+    assert_eq!(stem("すぎる", "すぎる"), None, "kana");
+    assert_eq!(
+        stem("おはなし", "お話し"),
+        None,
+        "the kanji are not at the start"
+    );
+    engine
+        .learning
+        .as_mut()
+        .unwrap()
+        .record_stem("す", "過", true);
+    let lattice = engine.lattice("むのうすぎた").unwrap();
+    let weight = |surface: &str| {
+        lattice
+            .words_at(3)
+            .iter()
+            .find(|n| n.surface == surface)
+            .map(|n| n.learned)
+    };
+    assert_eq!(weight("過ぎ"), Some(1.0));
+    assert_eq!(weight("すぎ"), Some(0.0));
+    assert_eq!(weight("杉"), Some(0.0));
+    // The kana picked over it once: the kanji is no longer wanted in
+    // every form (the kana is on record for the form it was picked
+    // for) ...
+    let cache = engine.learning.as_mut().unwrap();
+    cache.record_stem("す", "過", false);
+    cache.record_chosen("すぎ", "すぎ");
+    let weight_of = |engine: &InputMethodEngine, reading: &str, surface: &str| {
+        engine
+            .lattice(reading)
+            .unwrap()
+            .words_at(3)
+            .iter()
+            .find(|n| n.surface == surface)
+            .map(|n| n.learned)
+    };
+    assert_eq!(weight_of(&engine, "むのうすぎた", "過ぎ"), Some(0.0));
+    assert_eq!(weight_of(&engine, "むのうすぎた", "すぎ"), Some(1.0));
+    assert_eq!(weight_of(&engine, "むのうすぎる", "過ぎる"), Some(0.0));
+    // ... picked twice, the kanji is turned down in every form.
+    engine
+        .learning
+        .as_mut()
+        .unwrap()
+        .record_stem("す", "過", false);
+    assert_eq!(weight_of(&engine, "むのうすぎる", "過ぎる"), Some(-1.0));
+    assert_eq!(texts(&engine, "むのうすぎる", 1), ["無能すぎる"]);
+}
+
+#[test]
+fn particles_are_never_weighed_by_the_learning_record() {
+    let mut engine = lattice_engine();
+    engine.learning.as_mut().unwrap().record_chosen("が", "が");
+    let lattice = engine.lattice("かんじが").unwrap();
+    assert!(lattice.words_at(3).iter().all(|n| n.learned == 0.0));
+}
+
+#[test]
+fn the_lattice_takes_no_side_between_kana_and_kanji_of_one_verb() {
+    // The data counts はね (3800) as commoner than 跳ね (4400). Which of
+    // the two to write is for the model and the user to say, so in a path
+    // the kanji of a verb counts for as much as its kana, and the rarer
+    // kanji 撥ね keeps its distance to 跳ね. The kana costs what it did;
+    // 羽, a noun, has no part in it.
+    let engine = lattice_engine();
+    let lattice = engine.lattice("はねた").unwrap();
+    let cost = |text: &str| {
+        lattice
+            .price(text, Edge::Closed, Edge::Closed)
+            .unwrap()
+            .cost
+    };
+    assert_eq!(cost("はねた"), cost("跳ねた"));
+    assert_eq!(cost("撥ねた") - cost("跳ねた"), 900);
+    let word = |surface: &str| {
+        let node = lattice
+            .words_at(0)
+            .iter()
+            .find(|n| n.surface == surface)
+            .unwrap();
+        (node.cost, node.price)
+    };
+    assert_eq!(word("はね"), (3800, 3800));
+    assert_eq!(word("跳ね"), (4400, 3800));
+    assert_eq!(word("撥ね"), (5300, 4700));
+    assert_eq!(word("羽"), (3000, 3000));
+    // A kanji far rarer than the kana comes down by 1000 at most.
+    let lattice = engine.lattice("やりた").unwrap();
+    let rare = lattice
+        .words_at(0)
+        .iter()
+        .find(|n| n.surface == "遣り")
+        .unwrap();
+    assert_eq!((rare.cost, rare.price), (4700, 3700));
+    // Only verbs: how often a noun is left in kana is worth knowing.
+    let lattice = engine.lattice("きれい").unwrap();
+    assert!(lattice.words_at(0).iter().all(|n| n.cost == n.price));
+}
+
+#[test]
+fn a_digit_for_one_or_two_kana_is_dear_and_a_user_word_is_named_early() {
+    use crate::core::engine::lattice::test_data::*;
+    let words = [
+        ("に", PARTICLE, 0, "に"),
+        ("に", NOUN, 2000, "2"),
+        ("に", NOUN, 2500, "二"),
+        ("にじゅう", NOUN, 3000, "20"),
+        ("げんしん", NOUN, 3000, "原審"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny(&words));
+    // のに → の2 is what a model that lost its way writes: the digit for
+    // one kana costs 3000 more than the data says; 二 and 20 do not.
+    let lattice = e.lattice("にじゅう").unwrap();
+    let cost = |surface: &str| {
+        lattice
+            .words_at(0)
+            .iter()
+            .find(|n| n.surface == surface)
+            .unwrap()
+            .cost
+    };
+    assert_eq!((cost("2"), cost("二"), cost("20")), (5000, 2500, 3000));
+    // A word of the user's dictionary (4500) is dearer than 原審 (3000),
+    // but it is the first sentence the lattice names — its price is what
+    // it was.
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"げんしん","candidates":[{"surface":"原神","score":0.0}]}]"#,
+    ));
+    let lattice = e.lattice("げんしん").unwrap();
+    let paths = lattice.nbest(Edge::Closed, Edge::Closed, 2);
+    let texts: Vec<String> = paths
+        .iter()
+        .map(|p| p.nodes.iter().map(|n| n.surface.as_str()).collect())
+        .collect();
+    assert_eq!(texts, ["原神", "原審"]);
+    assert!(paths[0].cost > paths[1].cost);
+}
diff --git a/karukan-im/core/src/core/engine/tests/learning.rs b/karukan-im/core/src/core/engine/tests/learning.rs
index e2b0062..2a728f5 100644
--- a/karukan-im/core/src/core/engine/tests/learning.rs
+++ b/karukan-im/core/src/core/engine/tests/learning.rs
@@ -389,6 +389,30 @@ fn ctrl_delete_removes_prefix_matched_entry_by_full_reading() {
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
     engine.process_key(&press_key(Keysym::SPACE));
+    // A prefix match is a past, longer reading: it no longer takes the
+    // first slot, so walk down to it.
+    let first = engine
+        .state()
+        .candidates()
+        .unwrap()
+        .selected()
+        .unwrap()
+        .clone();
+    assert_ne!(first.text, "挨拶");
+    for _ in 0..20 {
+        if engine
+            .state()
+            .candidates()
+            .unwrap()
+            .selected()
+            .unwrap()
+            .text
+            == "挨拶"
+        {
+            break;
+        }
+        engine.process_key(&press_key(Keysym::SPACE));
+    }
 
     let selected = engine
         .state()
@@ -465,3 +489,19 @@ fn space_key_keeps_learning_in_composing() {
         texts,
     );
 }
+
+#[test]
+fn exact_learning_still_comes_first() {
+    let mut engine = engine_with_learned("あい", "藍");
+    engine.process_key(&press('a'));
+    engine.process_key(&press('i'));
+    engine.process_key(&press_key(Keysym::SPACE));
+    let first = engine
+        .state()
+        .candidates()
+        .unwrap()
+        .selected()
+        .unwrap()
+        .clone();
+    assert_eq!(first.text, "藍");
+}
diff --git a/karukan-im/core/src/core/engine/tests/mod.rs b/karukan-im/core/src/core/engine/tests/mod.rs
index 1d733fd..eae2975 100644
--- a/karukan-im/core/src/core/engine/tests/mod.rs
+++ b/karukan-im/core/src/core/engine/tests/mod.rs
@@ -10,25 +10,38 @@ mod basic;
 mod candidate_window;
 mod candidates;
 mod chunks;
+mod colloc;
+mod commit_on_input;
 mod conversion;
 mod cursor;
 mod date;
 mod emoji;
+mod exact_only;
 mod katakana;
+mod lattice;
 mod learning;
 mod live_conversion;
 mod mode_toggle;
+mod muhenkan;
 mod overload;
+mod own;
 mod passthrough;
 mod pending_romaji;
 mod persona;
+mod phrase;
 mod predictive;
+mod prefer;
+mod rank;
+mod record;
 mod rewriter;
+mod shared_dicts;
 mod single_kanji;
 mod source_filter;
 mod strategy;
 mod surrounding;
+mod user_dict_order;
 mod width;
+mod word_swap;
 
 /// Engine seeded with a learning entry `reading → surface`, no kanji model.
 /// Bypasses `init.rs` (which gates learning on settings + file I/O) and
@@ -59,12 +72,12 @@ fn seed_model_cache(engine: &mut InputMethodEngine, katakana: &str, lctx: &str,
 }
 
 /// Build a dictionary from inline JSON, hiding the temp-file plumbing.
-fn dict_from_json(json: &str) -> Dictionary {
+fn dict_from_json(json: &str) -> std::sync::Arc<Dictionary> {
     use std::io::Write;
     let mut tmp = tempfile::NamedTempFile::new().unwrap();
     tmp.write_all(json.as_bytes()).unwrap();
     tmp.flush().unwrap();
-    Dictionary::build_from_json(tmp.path()).unwrap()
+    std::sync::Arc::new(Dictionary::build_from_json(tmp.path()).unwrap())
 }
 
 fn press(ch: char) -> KeyEvent {
diff --git a/karukan-im/core/src/core/engine/tests/muhenkan.rs b/karukan-im/core/src/core/engine/tests/muhenkan.rs
new file mode 100644
index 0000000..16cdf87
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/muhenkan.rs
@@ -0,0 +1,179 @@
+//! 無変換: mozc's "SwitchKanaType" (MS-IME keymap).
+
+use super::*;
+
+fn engine_with_ai() -> InputMethodEngine {
+    let mut engine = InputMethodEngine::new();
+    engine.converters.kanji = None;
+    engine.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
+    ));
+    engine.process_key(&press('a'));
+    engine.process_key(&press('i'));
+    engine
+}
+
+fn muhenkan(engine: &mut InputMethodEngine) -> EngineResult {
+    engine.process_key(&press_key(Keysym::MUHENKAN))
+}
+
+fn shown(engine: &InputMethodEngine) -> String {
+    engine.preedit().unwrap().text().to_string()
+}
+
+#[test]
+fn test_muhenkan_converts_the_composition_to_katakana() {
+    let mut engine = engine_with_ai();
+    let result = muhenkan(&mut engine);
+
+    assert!(result.consumed);
+    assert!(matches!(engine.state(), InputState::Conversion { .. }));
+    assert_eq!(shown(&engine), "アイ");
+    assert_eq!(engine.candidates().unwrap().selected_text(), Some("アイ"));
+    // MS-IME keeps the candidate window closed.
+    assert!(
+        result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::HideCandidates))
+    );
+    assert!(
+        !result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::Commit(_)))
+    );
+}
+
+#[test]
+fn test_muhenkan_cycles_hiragana_katakana() {
+    // No word in Latin letters for あい: the two kana take turns.
+    let mut engine = engine_with_ai();
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "あい");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+}
+
+#[test]
+fn test_muhenkan_cycles_hiragana_katakana_english_word() {
+    let mut engine = InputMethodEngine::new();
+    engine.converters.kanji = None;
+    engine.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"あい","candidates":[
+            {"surface":"藍","score":1.0},
+            {"surface":"ＡＩ","score":2.0},
+            {"surface":"AI","score":3.0}]}]"#,
+    ));
+    engine.process_key(&press('a'));
+    engine.process_key(&press('i'));
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+    // The dictionaries' word in Latin letters for exactly this reading,
+    // the half-width one first.
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "AI");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "あい");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+    // Enter commits what is shown.
+    muhenkan(&mut engine);
+    let result = engine.process_key(&press_key(Keysym::RETURN));
+    assert!(
+        result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::Commit(text) if text == "AI"))
+    );
+}
+
+#[test]
+fn test_muhenkan_goes_to_hiragana_from_what_live_conversion_shows() {
+    // Live conversion has put 藍 on the screen: the first press is the
+    // hiragana, the next the katakana.
+    let mut engine = InputMethodEngine::new();
+    engine.converters.kanji = None;
+    engine.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
+    ));
+    engine.process_key(&press('a'));
+    engine.process_key(&press('i'));
+    engine.process_key(&press_key(Keysym::SPACE));
+    assert_eq!(shown(&engine), "藍");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "あい");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+}
+
+#[test]
+fn test_muhenkan_from_a_kanji_selection_goes_to_hiragana() {
+    let mut engine = engine_with_ai();
+    engine.process_key(&press_key(Keysym::SPACE));
+    assert_eq!(engine.candidates().unwrap().selected_text(), Some("藍"));
+
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "あい");
+    muhenkan(&mut engine);
+    assert_eq!(shown(&engine), "アイ");
+}
+
+#[test]
+fn test_enter_commits_the_switched_kana() {
+    let mut engine = engine_with_ai();
+    muhenkan(&mut engine);
+    let result = engine.process_key(&press_key(Keysym::RETURN));
+    assert!(
+        result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::Commit(t) if t == "アイ"))
+    );
+    assert!(matches!(engine.state(), InputState::Empty));
+}
+
+#[test]
+fn test_typing_after_muhenkan_commits_with_commit_on_input() {
+    let mut engine = engine_with_ai();
+    engine.config.commit_on_input = true;
+    muhenkan(&mut engine);
+    let result = engine.process_key(&press('k'));
+    assert!(
+        result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::Commit(t) if t == "アイ"))
+    );
+    engine.process_key(&press('a'));
+    assert_eq!(shown(&engine), "か");
+}
+
+#[test]
+fn test_space_after_muhenkan_reopens_the_list() {
+    let mut engine = engine_with_ai();
+    muhenkan(&mut engine);
+    let result = engine.process_key(&press_key(Keysym::SPACE));
+    assert!(
+        result
+            .actions
+            .iter()
+            .any(|a| matches!(a, EngineAction::ShowCandidates(_)))
+    );
+}
+
+#[test]
+fn test_muhenkan_with_nothing_typed_passes_through() {
+    let mut engine = InputMethodEngine::new();
+    assert!(!muhenkan(&mut engine).consumed);
+}
+
+#[test]
+fn test_modified_muhenkan_is_not_hijacked() {
+    let mut engine = engine_with_ai();
+    let result = engine.process_key(&press_ctrl(Keysym::MUHENKAN));
+    assert!(!result.consumed);
+    assert!(matches!(engine.state(), InputState::Composing { .. }));
+}
diff --git a/karukan-im/core/src/core/engine/tests/overload.rs b/karukan-im/core/src/core/engine/tests/overload.rs
index c30869e..425cac9 100644
--- a/karukan-im/core/src/core/engine/tests/overload.rs
+++ b/karukan-im/core/src/core/engine/tests/overload.rs
@@ -84,9 +84,9 @@ fn a_resting_model_still_answers_from_the_cache() {
 #[test]
 fn the_dictionary_still_converts_while_the_model_rests() {
     let mut engine = live_engine();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading": "きょう", "candidates": [{"surface": "今日", "score": 100.0}]}]"#,
-    )));
+    ));
     rest_the_model(&mut engine);
     type_keys(&mut engine, "kyou");
     engine.process_key(&press_key(Keysym::SPACE));
diff --git a/karukan-im/core/src/core/engine/tests/own.rs b/karukan-im/core/src/core/engine/tests/own.rs
new file mode 100644
index 0000000..5fed87b
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/own.rs
@@ -0,0 +1,359 @@
+//! The user's own words and what is done for them: the dictionary they
+//! registered by hand (`Dictionaries::own`), the words they picked, what
+//! a pick is compared with, and the candidates that are no candidates.
+
+use super::*;
+use crate::core::engine::cache::ModelRole;
+use crate::core::engine::conversion::misspells;
+use crate::core::engine::lattice::Edge;
+use crate::core::engine::lattice::test_data::*;
+use crate::core::engine::rank::Purpose;
+
+/// とうじ: 当時 to everybody, 甚爾 to the user's dictionary.
+fn engine(own: bool) -> InputMethodEngine {
+    let words = [
+        ("とうじ", NOUN, 1500, "当時"),
+        ("とうじ", NOUN, 3500, "冬至"),
+        ("の", PARTICLE, 0, "の"),
+        ("こ", NOUN, 2000, "子"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.config.prediction = false;
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(&words));
+    e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    let registered =
+        dict_from_json(r#"[{"reading":"とうじ","candidates":[{"surface":"甚爾","score":1.0}]}]"#);
+    e.dicts.user = Some(registered.clone());
+    if own {
+        e.dicts.own = Some(registered);
+    }
+    e
+}
+
+fn score(engine: &mut InputMethodEngine, lctx: &str, reading: &str, scores: &[(&str, f32)]) {
+    for (surface, value) in scores {
+        engine
+            .score_cache
+            .insert(ModelRole::Main, reading, lctx, surface, *value);
+    }
+}
+
+fn ranked(engine: &mut InputMethodEngine, lctx: &str, reading: &str, beam: &str) -> Vec<String> {
+    engine
+        .rank(
+            reading,
+            lctx,
+            &[beam.to_string()],
+            Purpose::Live,
+            ModelRole::Main,
+            true,
+        )
+        .unwrap()
+        .list
+        .into_iter()
+        .map(|r| r.text)
+        .collect()
+}
+
+fn type_keys(engine: &mut InputMethodEngine, romaji: &str) {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+}
+
+/// A model that has never read the name: 27 nats behind.
+const SCORES: [(&str, f32); 3] = [("当時", -0.6), ("冬至", -2.0), ("甚爾", -27.3)];
+const IN_A_SENTENCE: [(&str, f32); 3] =
+    [("当時の子", -0.4), ("冬至の子", -3.0), ("甚爾の子", -25.0)];
+
+#[test]
+fn a_word_registered_by_hand_leads_like_a_word_picked() {
+    // In a dictionary that came in a package the word is one of many:
+    // the model's answer leads.
+    let mut e = engine(false);
+    score(&mut e, "", "とうじ", &SCORES);
+    assert_eq!(ranked(&mut e, "", "とうじ", "当時")[0], "当時");
+    // In the user's own it is what they said the reading is — alone and
+    // in a sentence, whatever the model thinks of a name it never read.
+    let mut e = engine(true);
+    score(&mut e, "", "とうじ", &SCORES);
+    assert_eq!(ranked(&mut e, "", "とうじ", "当時")[0], "甚爾");
+    score(&mut e, "", "とうじのこ", &IN_A_SENTENCE);
+    assert_eq!(ranked(&mut e, "", "とうじのこ", "当時の子")[0], "甚爾の子");
+    let lattice = e.lattice("とうじ").unwrap();
+    let own: Vec<&str> = lattice
+        .words_at(0)
+        .iter()
+        .filter(|n| n.own)
+        .map(|n| n.surface.as_str())
+        .collect();
+    assert_eq!(own, ["甚爾"]);
+}
+
+#[test]
+fn a_later_pick_of_another_spelling_comes_before_the_registered_one() {
+    let mut e = engine(true);
+    e.learning.as_mut().unwrap().record_chosen("とうじ", "当時");
+    score(&mut e, "", "とうじ", &SCORES);
+    let list = ranked(&mut e, "", "とうじ", "当時");
+    assert_eq!(list[..2], ["当時", "甚爾"]);
+    // And picked again, the registered one is the latest word.
+    e.learning.as_mut().unwrap().record_chosen("とうじ", "甚爾");
+    assert_eq!(ranked(&mut e, "", "とうじ", "当時")[0], "甚爾");
+}
+
+#[test]
+fn a_rare_word_once_picked_is_spoken_for_against_the_model() {
+    // Not the user's own dictionary, but picked from the list once: no
+    // bonus for a pick makes up for 27 nats, and none has to.
+    let mut e = engine(false);
+    e.learning.as_mut().unwrap().record_chosen("とうじ", "甚爾");
+    score(&mut e, "", "とうじ", &SCORES);
+    assert_eq!(ranked(&mut e, "", "とうじ", "当時")[0], "甚爾");
+    score(&mut e, "", "とうじのこ", &IN_A_SENTENCE);
+    assert_eq!(ranked(&mut e, "", "とうじのこ", "当時の子")[0], "甚爾の子");
+}
+
+#[test]
+fn taking_the_first_candidate_over_what_was_on_screen_is_a_choice() {
+    // Live conversion shows 当時. Space opens the list on the user
+    // dictionary's word for the whole reading; Enter takes it. That used
+    // to teach nothing — "the first candidate, as offered" — and live
+    // conversion went on showing 当時 for ever.
+    let mut e = engine(false);
+    e.live.enabled = true;
+    type_keys(&mut e, "touji");
+    assert_eq!(e.preedit().unwrap().text(), "当時");
+    e.process_key(&press_key(Keysym::SPACE));
+    assert_eq!(e.preedit().unwrap().text(), "甚爾");
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(e.learning.as_ref().unwrap().chosen("とうじ"), ["甚爾"]);
+    type_keys(&mut e, "touji");
+    assert_eq!(e.preedit().unwrap().text(), "甚爾");
+}
+
+#[test]
+fn nobody_begins_to_write_with_a_particle() {
+    let words = [
+        ("は", PARTICLE, 0, "は"),
+        ("ちじ", NOUN, 2000, "知事"),
+        ("はちじ", NOUN, 3500, "八時"),
+    ];
+    let scores = [("は知事", -0.2), ("八時", -3.5)];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny(&words));
+    score(&mut e, "", "はちじ", &scores);
+    assert_eq!(ranked(&mut e, "", "はちじ", "は知事")[0], "八時");
+    // After a word it is the model's sentence.
+    score(&mut e, "彼", "はちじ", &scores);
+    assert_eq!(ranked(&mut e, "彼", "はちじ", "は知事")[0], "は知事");
+}
+
+#[test]
+fn a_word_in_kana_is_found_inside_a_stretch_cut_otherwise() {
+    // なにがし is a word, and the cheapest way to read those kana as
+    // they stand; 何 is not its twin. なに is in there all the same.
+    let words = [
+        ("なにがし", NOUN, 2500, "なにがし"),
+        ("なに", NOUN, 2100, "なに"),
+        ("なに", NOUN, 1000, "何"),
+        ("が", PARTICLE, 0, "が"),
+        ("し", VERB, 500, "し"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny(&words));
+    score(
+        &mut e,
+        "",
+        "なにがし",
+        &[("なにがし", -0.1), ("何がし", -2.3)],
+    );
+    assert_eq!(ranked(&mut e, "", "なにがし", "なにがし")[0], "何がし");
+}
+
+#[test]
+fn a_twin_inside_a_stretch_of_kana_is_a_noun_before_a_particle() {
+    // かわいそう is not 可愛・そう, however the model likes 可愛.
+    let words = [
+        ("かわいそう", NOUN, 2500, "かわいそう"),
+        ("かわい", NOUN, 2100, "かわい"),
+        ("かわい", NOUN, 400, "可愛"),
+        ("そう", AUX, 0, "そう"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny(&words));
+    score(
+        &mut e,
+        "",
+        "かわいそう",
+        &[("かわいそう", -0.1), ("可愛そう", -2.0)],
+    );
+    assert_eq!(
+        ranked(&mut e, "", "かわいそう", "かわいそう")[0],
+        "かわいそう"
+    );
+}
+
+#[test]
+fn a_registered_word_does_not_take_the_place_of_a_suffix() {
+    // じょう: 乗 to the user's dictionary. After another word the same
+    // kana are likelier the suffix 状 — 矩形状 — and there the registered
+    // word is a dictionary word like any other.
+    let words = [
+        ("くけい", NOUN, 3000, "矩形"),
+        ("じょう", SUFFIX, 1000, "状"),
+        ("じょう", NOUN, 2500, "情"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(&words));
+    e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    let registered =
+        dict_from_json(r#"[{"reading":"じょう","candidates":[{"surface":"乗","score":1.0}]}]"#);
+    e.dicts.user = Some(registered.clone());
+    e.dicts.own = Some(registered);
+    score(&mut e, "", "じょう", &[("情", -0.5), ("乗", -9.0)]);
+    assert_eq!(ranked(&mut e, "", "じょう", "情")[0], "乗");
+    score(
+        &mut e,
+        "",
+        "くけいじょう",
+        &[("矩形状", -0.5), ("矩形乗", -9.0), ("矩形情", -6.0)],
+    );
+    assert_eq!(ranked(&mut e, "", "くけいじょう", "矩形状")[0], "矩形状");
+    // Picked for じょう by itself, it is still not what the suffix is
+    // "also written as" ...
+    e.learning.as_mut().unwrap().record_chosen("じょう", "乗");
+    assert_eq!(ranked(&mut e, "", "くけいじょう", "矩形状")[0], "矩形状");
+    // ... picked right there, after 矩形, it is the user's word there.
+    e.learning
+        .as_mut()
+        .unwrap()
+        .record_after("矩形", "じょう", "乗");
+    assert_eq!(ranked(&mut e, "", "くけいじょう", "矩形状")[0], "矩形乗");
+}
+
+#[test]
+fn compounds_are_taken_apart_into_phrases() {
+    // は + いらん and もっと + じかん as the lattice data has them: one
+    // entry each, beginning as one kind of word and ending as another.
+    let words = [
+        ("それ", NOUN, NOUN, 500, "それ"),
+        ("は", PARTICLE, PARTICLE, 0, "は"),
+        ("いらん", VERB, VERB, 1300, "いらん"),
+        ("はいらん", PARTICLE, VERB, 900, "はいらん"),
+        ("もっと", ADVERB, ADVERB, 800, "もっと"),
+        ("じかん", NOUN, NOUN, 1500, "時間"),
+        ("もっとじかん", ADVERB, NOUN, 1800, "もっと時間"),
+        ("でじもん", PARTICLE, NOUN, 1900, "デジモン"),
+        ("で", PARTICLE, PARTICLE, 0, "で"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny_of(&words));
+    let phrases = |reading: &str, text: &str| -> Vec<String> {
+        let lattice = e.lattice(reading).unwrap();
+        let path = lattice.price(text, Edge::Closed, Edge::Closed).unwrap();
+        lattice
+            .phrases(&lattice.apart(&path))
+            .into_iter()
+            .map(|p| p.text)
+            .collect()
+    };
+    // The entry is what the sentence is priced with ...
+    let lattice = e.lattice("それはいらん").unwrap();
+    let path = lattice
+        .price("それはいらん", Edge::Closed, Edge::Closed)
+        .unwrap();
+    assert_eq!(path.nodes.len(), 2);
+    // ... and the words in it are what the phrases are.
+    assert_eq!(
+        phrases("それはいらん", "それはいらん"),
+        ["それは", "いらん"]
+    );
+    assert_eq!(phrases("もっとじかん", "もっと時間"), ["もっと", "時間"]);
+    // A word that only looks like a particle and a word stays whole.
+    assert_eq!(phrases("でじもん", "デジモン"), ["デジモン"]);
+}
+
+#[test]
+fn a_word_cut_in_two_is_not_listed() {
+    // い・欄: each a word, together nothing — and after an odd context
+    // not far enough behind to drop out by itself.
+    let words = [
+        ("いらん", NOUN, 2800, "イラン"),
+        ("いらん", NOUN, 6500, "伊蘭"),
+        ("い", NOUN, 3000, "胃"),
+        ("らん", NOUN, 3000, "欄"),
+        ("が", PARTICLE, 0, "が"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.dicts.lattice = Some(tiny(&words));
+    score(
+        &mut e,
+        "",
+        "いらん",
+        &[("イラン", -3.0), ("伊蘭", -5.0), ("胃欄", -6.0)],
+    );
+    let ranking = e
+        .rank(
+            "いらん",
+            "",
+            &["イラン".to_string()],
+            Purpose::Space,
+            ModelRole::Main,
+            true,
+        )
+        .unwrap();
+    let all: Vec<&str> = ranking.list.iter().map(|r| r.text.as_str()).collect();
+    assert!(all.contains(&"胃欄"), "{all:?}");
+    let listed: Vec<&str> = InputMethodEngine::listed(&ranking)
+        .into_iter()
+        .map(|r| r.text.as_str())
+        .collect();
+    assert_eq!(listed, ["イラン", "伊蘭"]);
+    // A word of one kana before a particle is a word: 胃が.
+    score(&mut e, "", "いが", &[("胃が", -0.5)]);
+    assert_eq!(ranked(&mut e, "", "いが", "胃が")[0], "胃が");
+}
+
+#[test]
+fn kana_that_do_not_spell_the_reading_are_no_candidate() {
+    for junk in ["な〜ん", "なァに", "なアに", "何あに", "何ァん"] {
+        assert!(misspells("なに", junk), "{junk}");
+    }
+    for word in ["何", "なに", "ナニ", "名に"] {
+        assert!(!misspells("なに", word), "{word}");
+    }
+    // The reading with decoration is not what was typed either.
+    assert!(misspells("ともだち", "トモダチ☆★"));
+    assert!(misspells("ありがとう", "ありがとう…"));
+    assert!(!misspells(
+        "れおなるどだゔぃんち",
+        "レオナルド・ダ・ヴィンチ"
+    ));
+    assert!(!misspells("たべる", "食べる"));
+    assert!(!misspells("いらんと", "イラン都"));
+    assert!(!misspells("さんかげつ", "三ヶ月"));
+    assert!(!misspells("こーひー", "コーヒー"));
+    // A reading that is not kana is not for this rule.
+    assert!(!misspells("ai", "アイ"));
+
+    // The system dictionary's entry is not offered; the user's own is.
+    let mut e = InputMethodEngine::new();
+    e.config.prediction = false;
+    e.dicts.system = Some(dict_from_json(
+        r#"[{"reading":"なに","candidates":[
+            {"surface":"何","score":1.0},{"surface":"な〜ん","score":2.0}]}]"#,
+    ));
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"なに","candidates":[{"surface":"なァに","score":1.0}]}]"#,
+    ));
+    let found: Vec<String> = e
+        .search_dictionaries("なに", "", usize::MAX, usize::MAX, 1, None)
+        .exact
+        .into_iter()
+        .map(|c| c.text)
+        .collect();
+    assert_eq!(found, ["なァに", "何"]);
+}
diff --git a/karukan-im/core/src/core/engine/tests/persona.rs b/karukan-im/core/src/core/engine/tests/persona.rs
index f2ef789..e95fecf 100644
--- a/karukan-im/core/src/core/engine/tests/persona.rs
+++ b/karukan-im/core/src/core/engine/tests/persona.rs
@@ -91,17 +91,21 @@ fn test_aux_indicator_shows_persona_only_in_verbose_mode() {
 }
 
 #[test]
-fn test_verbose_toggle_reveals_persona_in_place() {
-    // Ctrl+Shift+V re-renders the aux line on the spot, so the persona
-    // appears and disappears with the toggle mid-composition.
+fn test_ctrl_shift_v_is_not_the_engines() {
+    // Ctrl+Shift+V is the terminal's paste. It used to turn the aux
+    // line's details on and off; now it is left to the application —
+    // with nothing typed, and with a composition open, which stays as
+    // it is.
     let mut engine = persona_engine("太郎");
-    engine.process_key(&press('a'));
     let result = engine.process_key(&press_ctrl_shift(Keysym('V' as u32)));
-    let aux = last_aux_text(&result).expect("aux text action");
-    assert!(aux.contains("[あ]P:太郎"), "aux was: {aux}");
+    assert!(!result.consumed);
+    assert!(result.actions.is_empty());
+    engine.process_key(&press('a'));
     let result = engine.process_key(&press_ctrl_shift(Keysym('V' as u32)));
-    let aux = last_aux_text(&result).expect("aux text action");
-    assert!(!aux.contains("P:"), "aux was: {aux}");
+    assert!(!result.consumed);
+    assert!(result.actions.is_empty());
+    assert!(!engine.config.verbose);
+    assert_eq!(engine.preedit().unwrap().text(), "あ");
 }
 
 #[test]
diff --git a/karukan-im/core/src/core/engine/tests/phrase.rs b/karukan-im/core/src/core/engine/tests/phrase.rs
new file mode 100644
index 0000000..74c4f93
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/phrase.rs
@@ -0,0 +1,314 @@
+//! Converting phrase by phrase (`engine::phrase`).
+
+use super::lattice::lattice_engine;
+use super::*;
+use crate::core::preedit::AttributeType;
+
+fn type_keys(engine: &mut InputMethodEngine, romaji: &str) {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+}
+
+fn key(engine: &mut InputMethodEngine, keysym: Keysym) -> EngineResult {
+    engine.process_key(&press_key(keysym))
+}
+
+fn shifted(engine: &mut InputMethodEngine, keysym: Keysym) -> EngineResult {
+    engine.process_key(&KeyEvent::new(
+        keysym,
+        KeyModifiers {
+            shift_key: true,
+            ..Default::default()
+        },
+        true,
+    ))
+}
+
+fn control(engine: &mut InputMethodEngine, keysym: Keysym) -> EngineResult {
+    engine.process_key(&KeyEvent::new(
+        keysym,
+        KeyModifiers {
+            control_key: true,
+            ..Default::default()
+        },
+        true,
+    ))
+}
+
+/// The preedit with the highlighted part in brackets.
+fn shown(engine: &InputMethodEngine) -> String {
+    let preedit = engine.preedit().unwrap();
+    let chars: Vec<char> = preedit.text().chars().collect();
+    let highlight = preedit
+        .attributes()
+        .iter()
+        .find(|a| a.attr_type == AttributeType::Highlight);
+    match highlight {
+        Some(a) => format!(
+            "{}[{}]{}",
+            chars[..a.start].iter().collect::<String>(),
+            chars[a.start..a.end].iter().collect::<String>(),
+            chars[a.end..].iter().collect::<String>()
+        ),
+        None => preedit.text().to_string(),
+    }
+}
+
+fn listed(engine: &InputMethodEngine) -> Vec<String> {
+    engine
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+fn committed(result: &EngineResult) -> Option<String> {
+    result.actions.iter().find_map(|action| match action {
+        EngineAction::Commit(text) => Some(text.clone()),
+        _ => None,
+    })
+}
+
+fn converting(romaji: &str) -> InputMethodEngine {
+    let mut e = lattice_engine();
+    type_keys(&mut e, romaji);
+    key(&mut e, Keysym::SPACE);
+    e
+}
+
+#[test]
+fn the_arrows_take_the_conversion_apart_and_move_between_phrases() {
+    let mut e = converting("kanjigazenzennyomenai");
+    assert_eq!(shown(&e), "[感じが全然読めない]");
+    // → goes to the first phrase, and on from there.
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "[感じが]全然読めない");
+    assert_eq!(e.preedit().unwrap().caret(), 0);
+    assert_eq!(listed(&e)[0], "感じが");
+    assert!(listed(&e).contains(&"漢字が".to_string()));
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "感じが[全然]読めない");
+    // The caret is where the focused phrase starts: the candidate window
+    // opens there.
+    assert_eq!(e.preedit().unwrap().caret(), 3);
+    assert!(listed(&e).contains(&"ぜんぜん".to_string()));
+    key(&mut e, Keysym::RIGHT);
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(
+        shown(&e),
+        "感じが全然[読めない]",
+        "no further than the last"
+    );
+    key(&mut e, Keysym::HOME);
+    assert_eq!(shown(&e), "[感じが]全然読めない");
+    key(&mut e, Keysym::LEFT);
+    assert_eq!(
+        shown(&e),
+        "[感じが]全然読めない",
+        "no further than the first"
+    );
+    key(&mut e, Keysym::END);
+    assert_eq!(shown(&e), "感じが全然[読めない]");
+    // ← from the whole conversion goes to the last phrase.
+    let mut e = converting("kanjigazenzennyomenai");
+    key(&mut e, Keysym::LEFT);
+    assert_eq!(shown(&e), "感じが全然[読めない]");
+}
+
+#[test]
+fn space_steps_through_the_focused_phrase_only_and_enter_commits_everything() {
+    let mut e = converting("kanjigazenzennyomenai");
+    key(&mut e, Keysym::RIGHT);
+    let list = listed(&e);
+    let at = list.iter().position(|t| t == "漢字が").unwrap();
+    for _ in 0..at {
+        key(&mut e, Keysym::SPACE);
+    }
+    assert_eq!(shown(&e), "[漢字が]全然読めない");
+    // Back and forth.
+    shifted(&mut e, Keysym::SPACE);
+    assert_ne!(shown(&e), "[漢字が]全然読めない");
+    key(&mut e, Keysym::DOWN);
+    assert_eq!(shown(&e), "[漢字が]全然読めない");
+    // Another phrase keeps what was picked for the first.
+    key(&mut e, Keysym::RIGHT);
+    let list = listed(&e);
+    let at = list.iter().position(|t| t == "ぜんぜん").unwrap();
+    for _ in 0..at {
+        key(&mut e, Keysym::SPACE);
+    }
+    assert_eq!(shown(&e), "漢字が[ぜんぜん]読めない");
+    let result = key(&mut e, Keysym::RETURN);
+    assert_eq!(
+        committed(&result).as_deref(),
+        Some("漢字がぜんぜん読めない")
+    );
+    assert!(e.state().is_empty());
+    // What was picked is learned word by word: the noun without its
+    // particle, the kana picked over the kanji.
+    let cache = e.learning.as_ref().unwrap();
+    assert_eq!(cache.chosen("かんじ"), ["漢字"]);
+    assert_eq!(cache.chosen("ぜんぜん"), ["ぜんぜん"]);
+    assert!(cache.chosen("かんじが").is_empty());
+    assert!(
+        cache.chosen("よめ").is_empty(),
+        "untouched phrases teach nothing"
+    );
+    // And used from then on.
+    type_keys(&mut e, "kanjigazenzennyomenai");
+    key(&mut e, Keysym::SPACE);
+    assert_eq!(shown(&e), "[漢字がぜんぜん読めない]");
+}
+
+#[test]
+fn a_candidate_can_be_picked_by_number_without_committing() {
+    let mut e = converting("kanjigayomenai");
+    key(&mut e, Keysym::RIGHT);
+    let list = listed(&e);
+    let at = list.iter().position(|t| t == "漢字が").unwrap();
+    assert!(at < 9);
+    let digit = char::from_digit(at as u32 + 1, 10).unwrap();
+    let result = e.process_key(&KeyEvent::new(
+        Keysym(digit as u32),
+        KeyModifiers {
+            control_key: true,
+            ..Default::default()
+        },
+        true,
+    ));
+    assert_eq!(committed(&result), None);
+    assert_eq!(shown(&e), "[漢字が]読めない");
+    // A click on the candidate window does the same.
+    let result = e.select_candidate_on_page(0);
+    assert_eq!(committed(&result), None);
+    assert_eq!(shown(&e), "[感じが]読めない");
+}
+
+#[test]
+fn shift_arrows_move_the_end_of_the_focused_phrase() {
+    // ここでは|きものを|ぬいだ → ここで|はきものを|ぬいだ
+    let mut e = lattice_engine();
+    use crate::core::engine::lattice::test_data::*;
+    let mut words = super::lattice::words();
+    words.push(("では", PARTICLE, 0, "では"));
+    e.dicts.lattice = Some(tiny(&words));
+    type_keys(&mut e, "kokodehakimonowonuida");
+    key(&mut e, Keysym::SPACE);
+    assert_eq!(shown(&e), "[ここでは着物を脱いだ]");
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "[ここでは]着物を脱いだ");
+    shifted(&mut e, Keysym::LEFT);
+    assert_eq!(shown(&e), "[ここで]履物を脱いだ");
+    // The phrase after it is a phrase of its own again.
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "ここで[履物を]脱いだ");
+    // Longer again.
+    key(&mut e, Keysym::LEFT);
+    shifted(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "[ここでは]着物を脱いだ");
+    shifted(&mut e, Keysym::LEFT);
+    let result = key(&mut e, Keysym::RETURN);
+    assert_eq!(committed(&result).as_deref(), Some("ここで履物を脱いだ"));
+    // The word the user cut out is learned, and found by itself next time.
+    assert_eq!(e.learning.as_ref().unwrap().chosen("はきもの"), ["履物"]);
+    type_keys(&mut e, "kokodehakimonowonuida");
+    key(&mut e, Keysym::SPACE);
+    assert_eq!(shown(&e), "[ここで履物を脱いだ]");
+    // Shift+arrow from the whole conversion enters and resizes at once.
+    let mut e = converting("kanjigayomenai");
+    shifted(&mut e, Keysym::LEFT);
+    assert_eq!(e.preedit().unwrap().text().chars().count(), 7);
+    assert!(shown(&e).starts_with('感') || shown(&e).contains('['));
+}
+
+#[test]
+fn escape_and_backspace_return_to_the_reading_and_typing_commits() {
+    let mut e = converting("kanjigayomenai");
+    key(&mut e, Keysym::RIGHT);
+    key(&mut e, Keysym::ESCAPE);
+    assert!(matches!(e.state(), InputState::Composing { .. }));
+    assert_eq!(e.preedit().unwrap().text(), "かんじがよめない");
+    key(&mut e, Keysym::SPACE);
+    key(&mut e, Keysym::RIGHT);
+    key(&mut e, Keysym::BACKSPACE);
+    assert!(matches!(e.state(), InputState::Composing { .. }));
+    // A printable key commits the phrases as they stand and starts the
+    // next composition.
+    e.config.commit_on_input = true;
+    key(&mut e, Keysym::SPACE);
+    key(&mut e, Keysym::RIGHT);
+    let list = listed(&e);
+    let at = list.iter().position(|t| t == "漢字が").unwrap();
+    for _ in 0..at {
+        key(&mut e, Keysym::SPACE);
+    }
+    let result = e.process_key(&press('e'));
+    assert_eq!(committed(&result).as_deref(), Some("漢字が読めない"));
+    assert_eq!(e.preedit().unwrap().text(), "え");
+    assert_eq!(e.learning.as_ref().unwrap().chosen("かんじ"), ["漢字"]);
+}
+
+#[test]
+fn a_focus_out_commit_takes_the_phrases_as_they_stand() {
+    let mut e = converting("kanjigayomenai");
+    key(&mut e, Keysym::RIGHT);
+    let list = listed(&e);
+    let at = list.iter().position(|t| t == "漢字が").unwrap();
+    for _ in 0..at {
+        key(&mut e, Keysym::SPACE);
+    }
+    assert_eq!(e.commit(), "漢字が読めない");
+    assert!(e.state().is_empty());
+}
+
+#[test]
+fn muhenkan_switches_the_kana_of_the_focused_phrase() {
+    let mut e = converting("kanjigayomenai");
+    key(&mut e, Keysym::RIGHT);
+    key(&mut e, Keysym::MUHENKAN);
+    assert_eq!(shown(&e), "[かんじが]読めない");
+    key(&mut e, Keysym::MUHENKAN);
+    assert_eq!(shown(&e), "[カンジガ]読めない");
+    // No dictionary has a word in Latin letters for かんじが: back to
+    // the hiragana.
+    key(&mut e, Keysym::MUHENKAN);
+    assert_eq!(shown(&e), "[かんじが]読めない");
+}
+
+#[test]
+fn control_backspace_forgets_what_was_learned_for_the_focused_phrase() {
+    let mut e = lattice_engine();
+    e.learning.as_mut().unwrap().record_chosen("かんじ", "漢字");
+    type_keys(&mut e, "kanjigayomenai");
+    key(&mut e, Keysym::SPACE);
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "[漢字が]読めない");
+    control(&mut e, Keysym::BACKSPACE);
+    assert!(e.learning.as_ref().unwrap().chosen("かんじ").is_empty());
+    // The phrase keeps its text; the list is rebuilt without the pick.
+    assert_eq!(shown(&e), "[漢字が]読めない");
+    assert_eq!(listed(&e)[1], "感じが");
+}
+
+#[test]
+fn marks_go_with_the_phrase_before_them_and_digits_stand_alone() {
+    let mut e = converting("kanjiga,yomenai.");
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "[感じが、]読めない。");
+    key(&mut e, Keysym::RIGHT);
+    assert_eq!(shown(&e), "感じが、[読めない。]");
+}
+
+#[test]
+fn without_the_lattice_the_arrows_drop_back_to_the_reading() {
+    let mut e = InputMethodEngine::new();
+    seed_model_cache(&mut e, "カンジ", "", &["漢字"]);
+    type_keys(&mut e, "kanji");
+    key(&mut e, Keysym::SPACE);
+    assert!(matches!(e.state(), InputState::Conversion { .. }));
+    key(&mut e, Keysym::LEFT);
+    assert!(matches!(e.state(), InputState::Composing { .. }));
+}
diff --git a/karukan-im/core/src/core/engine/tests/predictive.rs b/karukan-im/core/src/core/engine/tests/predictive.rs
index a35dd43..2711655 100644
--- a/karukan-im/core/src/core/engine/tests/predictive.rs
+++ b/karukan-im/core/src/core/engine/tests/predictive.rs
@@ -5,9 +5,9 @@ use super::*;
 #[test]
 fn predictive_dict_candidates_carry_full_reading() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]}]"#,
-    )));
+    ));
 
     let candidates = engine.lookup_dict_candidates("わせ");
     let waseda = candidates
@@ -20,9 +20,9 @@ fn predictive_dict_candidates_carry_full_reading() {
 #[test]
 fn predictive_needs_two_typed_chars() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]}]"#,
-    )));
+    ));
 
     assert!(
         engine
@@ -35,12 +35,12 @@ fn predictive_needs_two_typed_chars() {
 #[test]
 fn exact_matches_stay_ahead_of_predictive() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[
             {"reading":"わせ","candidates":[{"surface":"和瀬","score":5000.0}]},
             {"reading":"わせだ","candidates":[{"surface":"早稲田","score":100.0}]}
         ]"#,
-    )));
+    ));
 
     let candidates = engine.lookup_dict_candidates("わせ");
     let texts: Vec<&str> = candidates.iter().map(|c| c.text.as_str()).collect();
@@ -55,12 +55,12 @@ fn exact_matches_stay_ahead_of_predictive() {
 #[test]
 fn pending_romaji_narrows_predictive_candidates() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[
             {"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]},
             {"reading":"わせりん","candidates":[{"surface":"ワセリン","score":100.0}]}
         ]"#,
-    )));
+    ));
 
     for ch in "wase".chars() {
         engine.process_key(&press(ch));
@@ -88,9 +88,9 @@ fn pending_romaji_narrows_predictive_candidates() {
 #[test]
 fn dead_romaji_tail_suppresses_prediction() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]}]"#,
-    )));
+    ));
 
     for ch in "waseyk".chars() {
         engine.process_key(&press(ch));
@@ -109,7 +109,7 @@ fn dead_romaji_tail_suppresses_prediction() {
 #[test]
 fn conversion_list_gets_all_predictive_candidates() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[
             {"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]},
             {"reading":"わせだし","candidates":[{"surface":"早稲田市","score":2000.0}]},
@@ -117,7 +117,7 @@ fn conversion_list_gets_all_predictive_candidates() {
             {"reading":"わせだまえ","candidates":[{"surface":"早稲田前","score":4000.0}]},
             {"reading":"わせだえき","candidates":[{"surface":"早稲田駅","score":5000.0}]}
         ]"#,
-    )));
+    ));
 
     let conversion: Vec<String> = engine
         .build_conversion_candidates("わせ", "わせ", "", 1, LearningLookup::Use)
@@ -142,12 +142,12 @@ fn conversion_list_gets_all_predictive_candidates() {
 #[test]
 fn conversion_with_pending_keeps_narrowed_candidates() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[
             {"reading":"わせだ","candidates":[{"surface":"早稲田","score":1000.0}]},
             {"reading":"わせりん","candidates":[{"surface":"ワセリン","score":100.0}]}
         ]"#,
-    )));
+    ));
 
     for ch in "wased".chars() {
         engine.process_key(&press(ch));
@@ -193,9 +193,9 @@ fn conversion_texts(engine: &mut InputMethodEngine, romaji: &str) -> Vec<String>
 #[test]
 fn conversion_ranks_user_predictive_after_model() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"けいざいいみん","candidates":[{"surface":"経済移民","score":1000.0}]}]"#,
-    )));
+    ));
     seed_model_cache(&mut engine, "ケイザイ", "", &["経済"]);
 
     let texts = conversion_texts(&mut engine, "keizai");
@@ -207,12 +207,12 @@ fn conversion_ranks_user_predictive_after_model() {
 #[test]
 fn conversion_keeps_user_exact_match_ahead_of_model() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
             {"reading":"けいざい","candidates":[{"surface":"経財","score":1000.0}]},
             {"reading":"けいざいいみん","candidates":[{"surface":"経済移民","score":1000.0}]}
         ]"#,
-    )));
+    ));
     seed_model_cache(&mut engine, "ケイザイ", "", &["経済"]);
 
     let texts = conversion_texts(&mut engine, "keizai");
@@ -225,18 +225,18 @@ fn conversion_keeps_user_exact_match_ahead_of_model() {
 #[test]
 fn conversion_ranks_exact_matches_ahead_of_predictive_across_dictionaries() {
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
             {"reading":"けいざい","candidates":[{"surface":"経財","score":1000.0}]},
             {"reading":"けいざいいみん","candidates":[{"surface":"経済移民","score":1000.0}]}
         ]"#,
-    )));
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    ));
+    engine.dicts.system = Some(dict_from_json(
         r#"[
             {"reading":"けいざい","candidates":[{"surface":"軽罪","score":1000.0}]},
             {"reading":"けいざいがく","candidates":[{"surface":"経済学","score":1000.0}]}
         ]"#,
-    )));
+    ));
     seed_model_cache(&mut engine, "ケイザイ", "", &["経済"]);
 
     let texts = conversion_texts(&mut engine, "keizai");
diff --git a/karukan-im/core/src/core/engine/tests/prefer.rs b/karukan-im/core/src/core/engine/tests/prefer.rs
new file mode 100644
index 0000000..61c1c86
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/prefer.rs
@@ -0,0 +1,1391 @@
+//! Learning judged in context, counters after a number, and learned words
+//! inside a sentence (see `engine::prefer`). The model is stood in for by
+//! the two caches: its conversions and its log-probabilities.
+
+use super::*;
+
+const SYSTEM: &str = r#"[
+    {"reading":"さい","candidates":[{"surface":"最","score":0.0},{"surface":"再","score":1.0},{"surface":"才","score":2.0},{"surface":"歳","score":3.0},{"surface":"際","score":4.0}]},
+    {"reading":"みみ","candidates":[{"surface":"耳","score":0.0},{"surface":"mimi","score":1.0}]}
+]"#;
+const COUNTERS: &str = r#"[
+    {"reading":"〈数〉さい","candidates":[{"surface":"歳","score":0.0}]},
+    {"reading":"〈数〉かい","candidates":[{"surface":"回","score":0.0},{"surface":"階","score":1.0}]}
+]"#;
+
+fn engine(learned: &[(&str, &str)]) -> InputMethodEngine {
+    let mut engine = InputMethodEngine::new();
+    engine.config.prediction = false;
+    engine.config.alphabet_candidates = false;
+    engine.dicts.system = Some(dict_from_json(SYSTEM));
+    engine.dicts.user = Some(dict_from_json(COUNTERS));
+    let mut cache = karukan_engine::LearningCache::new(Default::default());
+    for (reading, surface) in learned {
+        cache.record(reading, surface);
+    }
+    engine.learning = Some(cache);
+    engine
+}
+
+fn score(engine: &mut InputMethodEngine, reading: &str, lctx: &str, scores: &[(&str, f32)]) {
+    for (surface, value) in scores {
+        engine.score_cache.insert(
+            crate::core::engine::cache::ModelRole::Main,
+            reading,
+            lctx,
+            surface,
+            *value,
+        );
+    }
+}
+
+/// The model as measured on jinen-v2-small: さい alone, and after 18.
+fn seed_sai(engine: &mut InputMethodEngine) {
+    seed_model_cache(engine, "サイ", "", &["最"]);
+    seed_model_cache(engine, "サイ", "18", &["才"]);
+    score(
+        engine,
+        "さい",
+        "",
+        &[("最", -1.32), ("再", -1.32), ("歳", -7.06), ("才", -5.30)],
+    );
+    score(
+        engine,
+        "さい",
+        "18",
+        &[("才", -0.40), ("歳", -2.15), ("再", -3.54)],
+    );
+}
+
+/// みみ alone, after 今日は, and inside two sentences.
+fn seed_mimi(engine: &mut InputMethodEngine) {
+    seed_model_cache(engine, "ミミ", "", &["耳"]);
+    seed_model_cache(engine, "ミミ", "今日は", &["耳"]);
+    seed_model_cache(engine, "ミミガスキ", "", &["耳が好き"]);
+    seed_model_cache(engine, "ミミヲスマス", "", &["耳を澄ます"]);
+    score(engine, "みみ", "", &[("耳", -0.61), ("ミミ", -2.66)]);
+    score(engine, "みみ", "今日は", &[("耳", -0.27), ("ミミ", -2.32)]);
+    score(
+        engine,
+        "みみがすき",
+        "",
+        &[("耳が好き", -0.04), ("ミミが好き", -4.36)],
+    );
+    score(
+        engine,
+        "みみをすます",
+        "",
+        &[("耳を澄ます", -0.29), ("ミミを澄ます", -7.27)],
+    );
+}
+
+fn type_keys(engine: &mut InputMethodEngine, romaji: &str) {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+}
+
+fn space(engine: &mut InputMethodEngine, romaji: &str) -> Vec<String> {
+    type_keys(engine, romaji);
+    engine.process_key(&press_key(Keysym::SPACE));
+    engine
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+fn live(engine: &mut InputMethodEngine, romaji: &str) -> String {
+    engine.live.enabled = true;
+    type_keys(engine, romaji);
+    engine.preedit().unwrap().text().to_string()
+}
+
+fn learned(engine: &InputMethodEngine, reading: &str) -> Vec<String> {
+    engine
+        .learning
+        .as_ref()
+        .unwrap()
+        .lookup(reading)
+        .into_iter()
+        .map(|(surface, _)| surface)
+        .collect()
+}
+
+#[test]
+fn learning_leads_when_nothing_is_on_the_left() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    assert_eq!(space(&mut e, "sai")[0], "再");
+}
+
+#[test]
+fn live_conversion_shows_what_was_learned() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    assert_eq!(live(&mut e, "sai"), "再");
+}
+
+#[test]
+fn a_number_on_the_left_overrules_learning() {
+    // 18|さい: the model's margin against 再 grows by 3.1 once 18 is there.
+    let mut e = engine(&[("さい", "再")]);
+    e.dicts.user = None;
+    seed_sai(&mut e);
+    e.set_surrounding_context("18", "");
+    let list = space(&mut e, "sai");
+    assert_eq!(&list[..2], ["才", "再"], "{list:?}");
+}
+
+#[test]
+fn a_counter_leads_after_a_number() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    e.set_surrounding_context("18", "");
+    let list = space(&mut e, "sai");
+    assert_eq!(list[0], "歳", "{list:?}");
+    assert!(list.contains(&"再".to_string()), "{list:?}");
+}
+
+#[test]
+fn a_counter_leads_in_live_conversion_and_inside_the_composition() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    assert_eq!(live(&mut e, "18sai"), "18歳");
+    engine_space_first(&mut e, "18歳");
+}
+
+fn engine_space_first(e: &mut InputMethodEngine, expected: &str) {
+    e.process_key(&press_key(Keysym::SPACE));
+    let first = e.candidates().unwrap().candidates()[0].text.clone();
+    assert_eq!(first, expected);
+}
+
+#[test]
+fn several_counters_are_left_to_the_model() {
+    let mut e = engine(&[]);
+    seed_model_cache(&mut e, "カイ", "3", &["会"]);
+    score(&mut e, "かい", "3", &[("回", -0.72), ("階", -0.71)]);
+    e.set_surrounding_context("3", "");
+    assert_eq!(space(&mut e, "kai")[0], "階");
+}
+
+#[test]
+fn context_that_does_not_object_keeps_learning() {
+    let mut e = engine(&[("みみ", "ミミ")]);
+    seed_mimi(&mut e);
+    e.set_surrounding_context("今日は", "");
+    assert_eq!(space(&mut e, "mimi")[0], "ミミ");
+}
+
+#[test]
+fn a_choice_after_a_number_is_kept_apart() {
+    let mut e = engine(&[("さい", "再")]);
+    e.dicts.user = None;
+    seed_sai(&mut e);
+    e.set_surrounding_context("18", "");
+    // 才, 再, then pick 歳 from the list and commit it.
+    let list = space(&mut e, "sai");
+    let at = list.iter().position(|t| t == "歳").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "〈数〉さい"), ["歳"]);
+    assert_eq!(learned(&e, "さい"), ["再"]);
+
+    // After another number it leads; alone, さい is still 再.
+    e.set_surrounding_context("20", "");
+    seed_model_cache(&mut e, "サイ", "20", &["才"]);
+    assert_eq!(space(&mut e, "sai")[0], "歳");
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.set_surrounding_context("", "");
+    assert_eq!(space(&mut e, "sai")[0], "再");
+}
+
+#[test]
+fn a_number_typed_with_its_counter_is_learned_without_the_number() {
+    let mut e = engine(&[]);
+    e.dicts.user = None;
+    seed_sai(&mut e);
+    let list = space(&mut e, "18sai");
+    let at = list
+        .iter()
+        .position(|t| t == "18歳")
+        .expect("18歳 in the list");
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "〈数〉さい"), ["歳"]);
+    assert!(learned(&e, "18さい").is_empty());
+    seed_model_cache(&mut e, "サイ", "20", &["才"]);
+    assert_eq!(space(&mut e, "20sai")[0], "20歳");
+}
+
+#[test]
+fn a_learned_word_is_used_inside_a_sentence() {
+    let mut e = engine(&[("みみ", "ミミ")]);
+    seed_mimi(&mut e);
+    assert_eq!(live(&mut e, "mimigasuki"), "ミミが好き");
+    e.process_key(&press_key(Keysym::SPACE));
+    let list: Vec<String> = e
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect();
+    assert_eq!(&list[..2], ["ミミが好き", "耳が好き"], "{list:?}");
+}
+
+#[test]
+fn a_sentence_that_objects_keeps_the_models_word() {
+    let mut e = engine(&[("みみ", "ミミ")]);
+    seed_mimi(&mut e);
+    assert_eq!(live(&mut e, "mimiwosumasu"), "耳を澄ます");
+    e.process_key(&press_key(Keysym::SPACE));
+    let list: Vec<String> = e
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect();
+    assert_eq!(&list[..2], ["耳を澄ます", "ミミを澄ます"], "{list:?}");
+}
+
+#[test]
+fn a_word_inside_a_compound_is_left_alone() {
+    // 最 in 最高 is not the さい that was learned as 再.
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    seed_model_cache(&mut e, "サイコウ", "", &["最高"]);
+    let list = space(&mut e, "saikou");
+    assert_eq!(list[0], "最高");
+    assert!(!list.iter().any(|t| t == "再高"), "{list:?}");
+}
+
+#[test]
+fn kana_inside_kana_is_left_alone() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    seed_model_cache(&mut e, "クダサイネ", "", &["くださいね"]);
+    assert_eq!(live(&mut e, "kudasaine"), "くださいね");
+}
+
+#[test]
+fn a_counter_opens_a_longer_reading() {
+    let mut e = engine(&[]);
+    seed_model_cache(&mut e, "サイノトキ", "18", &["才のとき"]);
+    e.set_surrounding_context("18", "");
+    assert_eq!(live(&mut e, "sainotoki"), "歳のとき");
+}
+
+#[test]
+fn live_text_committed_unchosen_is_not_learned() {
+    let mut e = engine(&[]);
+    seed_sai(&mut e);
+    assert_eq!(live(&mut e, "sai"), "最");
+    e.process_key(&press_key(Keysym::RETURN));
+    assert!(learned(&e, "さい").is_empty());
+}
+
+#[test]
+fn an_unchosen_commit_refreshes_what_is_already_learned() {
+    let mut e = engine(&[("さい", "再")]);
+    seed_sai(&mut e);
+    assert_eq!(live(&mut e, "sai"), "再");
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "さい"), ["再"]);
+    let count = e.learning.as_ref().unwrap().entry_count();
+    assert_eq!(count, 1);
+}
+
+#[test]
+fn a_learned_counter_can_be_deleted() {
+    let mut e = engine(&[("〈数〉さい", "才")]);
+    seed_sai(&mut e);
+    e.set_surrounding_context("18", "");
+    assert_eq!(space(&mut e, "sai")[0], "才");
+    e.process_key(&press_ctrl(Keysym::BACKSPACE));
+    assert!(learned(&e, "〈数〉さい").is_empty());
+}
+
+#[test]
+fn no_english_spelling_of_one_word() {
+    let mut e = engine(&[]);
+    seed_mimi(&mut e);
+    let list = space(&mut e, "mimigasuki");
+    assert!(!list.iter().any(|t| t.contains("mimi")), "{list:?}");
+}
+
+#[test]
+fn respellings_are_ranked_by_the_model() {
+    let json = r#"[{"reading":"たび","candidates":[{"surface":"旅","score":0.0},{"surface":"足袋","score":1.0},{"surface":"度","score":2.0}]}]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ソノタビニ", "", &["その旅に"]);
+    score(
+        &mut e,
+        "そのたびに",
+        "",
+        &[("その旅に", -0.6), ("その足袋に", -5.0), ("その度に", -0.5)],
+    );
+    let list = space(&mut e, "sonotabini");
+    assert_eq!(
+        &list[..3],
+        ["その旅に", "その度に", "その足袋に"],
+        "{list:?}"
+    );
+}
+
+#[test]
+fn a_wide_margin_in_context_is_not_excused_by_a_wide_margin_without() {
+    // A kanji-leaning persona: ミミ trails 耳 by 4.9 even alone, so the
+    // growth to 6.9 inside the sentence looks small. It is still too far.
+    let mut e = engine(&[("みみ", "ミミ")]);
+    seed_model_cache(&mut e, "ミミ", "", &["耳"]);
+    seed_model_cache(&mut e, "ミミヲスマス", "", &["耳をすます"]);
+    score(&mut e, "みみ", "", &[("耳", -0.02), ("ミミ", -4.90)]);
+    score(
+        &mut e,
+        "みみをすます",
+        "",
+        &[("耳をすます", -0.44), ("ミミをすます", -7.29)],
+    );
+    assert_eq!(live(&mut e, "mimiwosumasu"), "耳をすます");
+}
+
+#[test]
+fn space_starts_from_the_text_on_screen() {
+    // Live conversion showed one model answer, the list leads with another.
+    let mut e = engine(&[]);
+    seed_model_cache(&mut e, "ミミヲスマス", "", &["耳をすます", "耳を澄ます"]);
+    e.live.enabled = true;
+    type_keys(&mut e, "mimiwosumasu");
+    set_live_text(&mut e, "耳を澄ます");
+    engine_space_first(&mut e, "耳を澄ます");
+}
+
+#[test]
+fn a_far_fetched_respelling_is_not_offered() {
+    let json = r#"[{"reading":"たび","candidates":[{"surface":"旅","score":0.0},{"surface":"足袋","score":1.0},{"surface":"度","score":2.0}]}]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ソノタビニ", "", &["その旅に"]);
+    score(
+        &mut e,
+        "そのたびに",
+        "",
+        &[
+            ("その旅に", -0.6),
+            ("その足袋に", -20.0),
+            ("その度に", -0.5),
+        ],
+    );
+    let list = space(&mut e, "sonotabini");
+    assert!(list.contains(&"その度に".to_string()), "{list:?}");
+    assert!(!list.contains(&"その足袋に".to_string()), "{list:?}");
+}
+
+#[test]
+fn part_of_a_compound_is_not_respelled() {
+    // 輩 reads はい, but 後輩 is one word: no 後ハイ, 後杯.
+    let json = r#"[
+        {"reading":"はい","candidates":[{"surface":"ハイ","score":0.0},{"surface":"杯","score":1.0},{"surface":"輩","score":2.0}]},
+        {"reading":"こうはい","candidates":[{"surface":"後輩","score":0.0},{"surface":"交配","score":1.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "コウハイ", "", &["後輩"]);
+    let list = space(&mut e, "kouhai");
+    assert_eq!(&list[..2], ["後輩", "交配"], "{list:?}");
+    assert!(
+        !list.iter().any(|t| t == "後ハイ" || t == "後杯"),
+        "{list:?}"
+    );
+}
+
+#[test]
+fn a_word_left_in_hiragana_is_written_as_learned() {
+    let mut e = engine(&[("わたし", "私")]);
+    seed_model_cache(&mut e, "ワタシ", "", &["私"]);
+    seed_model_cache(&mut e, "ワタシハ", "", &["わたしは"]);
+    seed_model_cache(&mut e, "ソレデワタシハ", "", &["それでわたしは"]);
+    score(
+        &mut e,
+        "わたしは",
+        "",
+        &[("わたしは", -0.4), ("私は", -1.6)],
+    );
+    score(
+        &mut e,
+        "それでわたしは",
+        "",
+        &[("それでわたしは", -0.3), ("それで私は", -2.0)],
+    );
+    assert_eq!(live(&mut e, "watasiha"), "私は");
+    engine_space_first(&mut e, "私は");
+    for _ in 0..3 {
+        e.process_key(&press_key(Keysym::ESCAPE));
+    }
+    assert_eq!(live(&mut e, "soredewatasiha"), "それで私は");
+}
+
+#[test]
+fn hiragana_that_is_not_that_word_stays() {
+    // さい inside ください: not after a particle. にち inside こんにちは:
+    // far behind the model's own sentence.
+    let mut e = engine(&[("さい", "再"), ("にち", "日")]);
+    seed_model_cache(&mut e, "クダサイネ", "", &["くださいね"]);
+    seed_model_cache(&mut e, "コンニチハ", "", &["こんにちは"]);
+    score(
+        &mut e,
+        "こんにちは",
+        "",
+        &[("こんにちは", -0.1), ("こん日は", -9.0)],
+    );
+    assert_eq!(live(&mut e, "kudasaine"), "くださいね");
+    for _ in 0..3 {
+        e.process_key(&press_key(Keysym::ESCAPE));
+    }
+    assert_eq!(live(&mut e, "konnnitiha"), "こんにちは");
+}
+
+#[test]
+fn bare_kana_of_unknown_origin_does_not_outrank_a_real_spelling() {
+    // An older history: わたし → わたし written twenty times by commits
+    // nobody chose, わたし → 私 once.
+    let mut e = engine(&[("わたし", "私")]);
+    for _ in 0..20 {
+        e.learning.as_mut().unwrap().record("わたし", "わたし");
+    }
+    seed_model_cache(&mut e, "ワタシ", "", &["わたし"]);
+    assert_eq!(live(&mut e, "watasi"), "私");
+    engine_space_first(&mut e, "私");
+}
+
+#[test]
+fn the_last_pick_leads_whatever_was_used_more() {
+    let mut e = engine(&[]);
+    for _ in 0..5 {
+        e.learning.as_mut().unwrap().record("さい", "再");
+    }
+    seed_sai(&mut e);
+    let list = space(&mut e, "sai");
+    assert_eq!(list[0], "再");
+    let at = list.iter().position(|t| t == "際").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(space(&mut e, "sai")[0], "際");
+}
+
+const HASHI: &str = r#"[
+    {"reading":"はし","candidates":[{"surface":"橋","score":0.0},{"surface":"箸","score":1.0},{"surface":"端","score":2.0}]},
+    {"reading":"かわ","candidates":[{"surface":"川","score":0.0},{"surface":"皮","score":1.0}]}
+]"#;
+
+#[test]
+fn every_word_gets_its_dictionary_spellings_and_the_most_natural_leads() {
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(HASHI));
+    seed_model_cache(&mut e, "カワノハシヲワタル", "", &["皮の箸を渡る"]);
+    score(
+        &mut e,
+        "かわのはしをわたる",
+        "",
+        &[
+            ("皮の箸を渡る", -6.0),
+            ("川の箸を渡る", -4.0),
+            ("皮の橋を渡る", -3.0),
+            ("皮の端を渡る", -9.0),
+        ],
+    );
+    let list = space(&mut e, "kawanohasiwowataru");
+    // Both respellings beat the model's own sentence by more than the
+    // margin and go ahead of it, the likelier first.
+    assert_eq!(
+        &list[..4],
+        [
+            "皮の橋を渡る",
+            "川の箸を渡る",
+            "皮の箸を渡る",
+            "皮の端を渡る"
+        ],
+        "{list:?}"
+    );
+}
+
+#[test]
+fn word_alternatives_follow_the_models_sentence_without_scores() {
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(HASHI));
+    seed_model_cache(&mut e, "カワノハシヲワタル", "", &["川の橋を渡る"]);
+    let list = space(&mut e, "kawanohasiwowataru");
+    assert_eq!(list[0], "川の橋を渡る");
+    for text in ["皮の橋を渡る", "川の箸を渡る", "川の端を渡る"] {
+        assert!(list.contains(&text.to_string()), "{text} in {list:?}");
+    }
+}
+
+#[test]
+fn respelling_goes_on_from_the_improved_sentence() {
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(HASHI));
+    seed_model_cache(&mut e, "カワノハシヲワタル", "", &["皮の箸を渡る"]);
+    score(
+        &mut e,
+        "かわのはしをわたる",
+        "",
+        &[
+            ("皮の箸を渡る", -8.0),
+            ("川の箸を渡る", -6.5),
+            ("皮の橋を渡る", -5.0),
+            ("皮の端を渡る", -9.0),
+            ("川の橋を渡る", -0.5),
+            ("川の端を渡る", -7.0),
+        ],
+    );
+    let list = space(&mut e, "kawanohasiwowataru");
+    assert_eq!(
+        &list[..3],
+        ["川の橋を渡る", "皮の橋を渡る", "川の箸を渡る"],
+        "{list:?}"
+    );
+}
+
+#[test]
+fn what_was_just_committed_is_the_context_when_the_editor_reports_none() {
+    let mut e = engine(&[]);
+    e.learning = None;
+    seed_model_cache(&mut e, "カゼデ", "", &["風邪で"]);
+    seed_model_cache(&mut e, "ハナ", "風邪で", &["鼻"]);
+    seed_model_cache(&mut e, "ハナ", "", &["花"]);
+    type_keys(&mut e, "kazede");
+    e.process_key(&press_key(Keysym::SPACE));
+    e.process_key(&press_key(Keysym::RETURN));
+    // No surrounding text from the editor, as in a terminal.
+    e.set_surrounding_context("", "");
+    assert_eq!(space(&mut e, "hana")[0], "鼻");
+    e.process_key(&press_key(Keysym::RETURN));
+    // Enter reaches the editor: a new line, the context is gone.
+    e.process_key(&press_key(Keysym::RETURN));
+    e.set_surrounding_context("", "");
+    assert_eq!(space(&mut e, "hana")[0], "花");
+}
+
+#[test]
+fn the_editors_own_report_wins_over_the_engines_record() {
+    let mut e = engine(&[]);
+    seed_model_cache(&mut e, "カゼデ", "", &["風邪で"]);
+    seed_model_cache(&mut e, "ハナ", "庭に", &["花"]);
+    type_keys(&mut e, "kazede");
+    e.process_key(&press_key(Keysym::SPACE));
+    e.process_key(&press_key(Keysym::RETURN));
+    e.set_surrounding_context("庭に", "");
+    assert_eq!(space(&mut e, "hana")[0], "花");
+}
+
+#[test]
+fn a_word_gets_every_dictionary_spelling() {
+    // はなに: 鼻 is the dictionary's ninth spelling of はな.
+    let json = r#"[{"reading":"はな","candidates":[{"surface":"華","score":0.0},{"surface":"来栖華","score":1.0},{"surface":"ハナ","score":2.0},{"surface":"花","score":3.0},{"surface":"洟","score":4.0},{"surface":"端","score":5.0},{"surface":"葉名","score":6.0},{"surface":"波奈","score":7.0},{"surface":"鼻","score":8.0}]}]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ハナニ", "", &["花に"]);
+    score(
+        &mut e,
+        "はなに",
+        "",
+        &[
+            ("花に", -0.4),
+            ("華に", -3.0),
+            ("来栖華に", -20.0),
+            ("ハナに", -4.0),
+            ("洟に", -9.0),
+            ("端に", -5.0),
+            ("葉名に", -12.0),
+            ("波奈に", -13.0),
+            ("鼻に", -1.5),
+        ],
+    );
+    let list = space(&mut e, "hanani");
+    assert_eq!(&list[..3], ["花に", "鼻に", "華に"], "{list:?}");
+    assert!(!list.contains(&"来栖華に".to_string()), "{list:?}");
+}
+
+#[test]
+fn kanji_preference_lets_a_close_kanji_spelling_lead() {
+    let json = r#"[{"reading":"いろんな","candidates":[{"surface":"色んな","score":0.0}]},{"reading":"たんご","candidates":[{"surface":"単語","score":0.0},{"surface":"丹後","score":1.0}]}]"#;
+    let seed = |e: &mut InputMethodEngine| {
+        e.dicts.system = Some(dict_from_json(json));
+        seed_model_cache(e, "イロンナタンゴ", "", &["いろんな単語"]);
+        score(
+            e,
+            "いろんなたんご",
+            "",
+            &[
+                ("いろんな単語", -0.3),
+                ("色んな単語", -1.4),
+                ("いろんな丹後", -6.0),
+                ("色んな丹後", -7.5),
+            ],
+        );
+    };
+    let mut e = engine(&[]);
+    seed(&mut e);
+    assert_eq!(space(&mut e, "ironnnatango")[0], "いろんな単語");
+    let mut e = engine(&[]);
+    e.config.kanji_preference = 2.0;
+    seed(&mut e);
+    let list = space(&mut e, "ironnnatango");
+    assert_eq!(&list[..2], ["色んな単語", "いろんな単語"], "{list:?}");
+}
+
+#[test]
+fn a_choice_teaches_the_word_for_other_sentences() {
+    let json = r#"[{"reading":"いろんな","candidates":[{"surface":"色んな","score":0.0}]},{"reading":"たんご","candidates":[{"surface":"単語","score":0.0}]}]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "イロンナタンゴ", "", &["いろんな単語"]);
+    seed_model_cache(&mut e, "イロンナヒト", "", &["いろんな人"]);
+    score(
+        &mut e,
+        "いろんなひと",
+        "",
+        &[("いろんな人", -0.3), ("色んな人", -1.9)],
+    );
+    let list = space(&mut e, "ironnnatango");
+    let at = list.iter().position(|t| t == "色んな単語").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "いろんな"), ["色んな"]);
+    // Enter reached the editor's line; start afresh.
+    e.set_surrounding_context("", "");
+    e.reset();
+    assert_eq!(space(&mut e, "ironnnahito")[0], "色んな人");
+}
+
+#[test]
+fn a_commoner_kanji_word_leads_over_the_bare_kana() {
+    // Costs as in Mozc: 明日 3087 < あした 4339; ありがとう 646 < 有難う 2392.
+    let json = r#"[
+        {"reading":"あした","candidates":[{"surface":"明日","score":3087.0},{"surface":"あした","score":4339.0}]},
+        {"reading":"ありがとう","candidates":[{"surface":"ありがとう","score":646.0},{"surface":"有難う","score":2392.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "アシタ", "", &["あした"]);
+    seed_model_cache(&mut e, "アリガトウ", "", &["ありがとう"]);
+    score(&mut e, "あした", "", &[("あした", -0.4), ("明日", -2.6)]);
+    score(
+        &mut e,
+        "ありがとう",
+        "",
+        &[("ありがとう", -0.1), ("有難う", -2.6)],
+    );
+    assert_eq!(space(&mut e, "asita")[0], "明日");
+    for _ in 0..3 {
+        e.process_key(&press_key(Keysym::ESCAPE));
+    }
+    assert_eq!(space(&mut e, "arigatou")[0], "ありがとう");
+}
+
+#[test]
+fn live_conversion_shows_the_commoner_word_for_a_bare_reading() {
+    let json = r#"[{"reading":"ぼく","candidates":[{"surface":"僕","score":1354.0},{"surface":"朴","score":4566.0}]}]"#;
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ボク", "", &["朴"]);
+    score(&mut e, "ぼく", "", &[("朴", -1.5), ("僕", -1.6)]);
+    assert_eq!(live(&mut e, "boku"), "僕");
+    engine_space_first(&mut e, "僕");
+}
+
+/// Costs as in Mozc, scores as measured on jinen-v2-small.
+const NOTATION: &str = r#"[
+    {"reading":"いろんな","candidates":[{"surface":"いろんな","score":1603.0},{"surface":"色んな","score":1817.0}]},
+    {"reading":"いずれ","candidates":[{"surface":"何れ","score":931.0},{"surface":"いずれ","score":1853.0}]},
+    {"reading":"よろしく","candidates":[{"surface":"よろしく","score":2097.0},{"surface":"宜しく","score":2872.0}]},
+    {"reading":"たんご","candidates":[{"surface":"単語","score":2000.0}]},
+    {"reading":"ひと","candidates":[{"surface":"人","score":100.0}]}
+]"#;
+
+fn notation_engine() -> InputMethodEngine {
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(NOTATION));
+    seed_model_cache(&mut e, "イロンナタンゴ", "", &["いろんな単語"]);
+    seed_model_cache(&mut e, "イロンナヒト", "", &["いろんな人"]);
+    seed_model_cache(&mut e, "イズレニセヨ", "", &["いずれにせよ"]);
+    seed_model_cache(&mut e, "ヨロシクネ", "", &["よろしくね"]);
+    score(
+        &mut e,
+        "いろんな",
+        "",
+        &[("いろんな", -0.49), ("色んな", -0.96)],
+    );
+    score(&mut e, "いずれ", "", &[("いずれ", -0.14), ("何れ", -2.16)]);
+    score(
+        &mut e,
+        "いろんなたんご",
+        "",
+        &[("いろんな単語", -0.16), ("色んな単語", -2.05)],
+    );
+    score(
+        &mut e,
+        "いろんなひと",
+        "",
+        &[("いろんな人", -0.21), ("色んな人", -2.06)],
+    );
+    score(
+        &mut e,
+        "いずれにせよ",
+        "",
+        &[("いずれにせよ", -0.16), ("何れにせよ", -1.92)],
+    );
+    score(
+        &mut e,
+        "よろしくね",
+        "",
+        &[("よろしくね", -0.3), ("宜しくね", -1.4)],
+    );
+    e
+}
+
+#[test]
+fn a_common_kanji_spelling_leads_over_the_kana_the_model_left() {
+    let mut e = notation_engine();
+    let list = space(&mut e, "ironnnatango");
+    assert_eq!(&list[..2], ["色んな単語", "いろんな単語"], "{list:?}");
+    // Live conversion shows the same.
+    let mut e = notation_engine();
+    assert_eq!(live(&mut e, "ironnnatango"), "色んな単語");
+    engine_space_first(&mut e, "色んな単語");
+}
+
+#[test]
+fn kanji_the_model_minds_or_the_data_calls_rarer_does_not_lead() {
+    // 何れ: cheap in the data, but the model minds it for the bare word.
+    let mut e = notation_engine();
+    let list = space(&mut e, "izureniseyo");
+    assert_eq!(&list[..2], ["いずれにせよ", "何れにせよ"], "{list:?}");
+    // 宜しく: the kana is far commoner.
+    let mut e = notation_engine();
+    let list = space(&mut e, "yorosikune");
+    assert_eq!(&list[..2], ["よろしくね", "宜しくね"], "{list:?}");
+    // A sentence that falls too far behind keeps the kana.
+    let mut e = notation_engine();
+    score(&mut e, "いろんなたんご", "", &[("色んな単語", -3.2)]);
+    assert_eq!(space(&mut e, "ironnnatango")[0], "いろんな単語");
+    // Without frequency data in use there is nothing to go by.
+    let mut e = notation_engine();
+    e.config.word_prior = 0.0;
+    assert_eq!(space(&mut e, "ironnnatango")[0], "いろんな単語");
+}
+
+#[test]
+fn keeping_the_kana_is_a_choice_too() {
+    let mut e = notation_engine();
+    let list = space(&mut e, "ironnnatango");
+    assert_eq!(list[1], "いろんな単語", "{list:?}");
+    e.process_key(&press_key(Keysym::SPACE));
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "いろんな"), ["いろんな"]);
+    e.set_surrounding_context("", "");
+    e.reset();
+    assert_eq!(space(&mut e, "ironnnahito")[0], "いろんな人");
+}
+
+const COMPOUNDS: &str = r#"[
+    {"reading":"へんかん","candidates":[{"surface":"変換","score":0.0},{"surface":"返還","score":4725.0}]},
+    {"reading":"せいど","candidates":[{"surface":"制度","score":3456.0},{"surface":"精度","score":4122.0}]},
+    {"reading":"わるい","candidates":[{"surface":"悪い","score":1734.0}]}
+]"#;
+
+fn compound_engine(pair: f32) -> InputMethodEngine {
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(COMPOUNDS));
+    seed_model_cache(&mut e, "ヘンカンセイドガワルイ", "", &["返還制度が悪い"]);
+    score(
+        &mut e,
+        "へんかんせいどがわるい",
+        "",
+        &[
+            ("返還制度が悪い", -0.37),
+            ("変換精度が悪い", pair),
+            ("変換制度が悪い", -4.22),
+            ("返還精度が悪い", -5.88),
+        ],
+    );
+    e
+}
+
+#[test]
+fn a_compound_is_offered_as_every_pair_of_its_words() {
+    // The model is sure of its pair: the others are offered behind it.
+    let mut e = compound_engine(-2.9);
+    let list = space(&mut e, "hennkannseidogawarui");
+    assert_eq!(
+        &list[..4],
+        [
+            "返還制度が悪い",
+            "変換精度が悪い",
+            "変換制度が悪い",
+            "返還精度が悪い"
+        ],
+        "{list:?}"
+    );
+}
+
+#[test]
+fn a_far_commoner_homophone_leads_where_the_model_sees_no_difference() {
+    let mut e = compound_engine(-1.23);
+    let list = space(&mut e, "hennkannseidogawarui");
+    assert_eq!(&list[..2], ["変換精度が悪い", "返還制度が悪い"], "{list:?}");
+}
+
+#[test]
+fn a_chosen_compound_is_written_that_way_in_other_sentences() {
+    let mut e = compound_engine(-2.9);
+    seed_model_cache(&mut e, "ヘンカンセイドヲアゲル", "", &["返還制度を上げる"]);
+    seed_model_cache(&mut e, "ヘンカンセイド", "", &["返還制度"]);
+    score(
+        &mut e,
+        "へんかんせいど",
+        "",
+        &[("返還制度", -0.28), ("変換精度", -1.78)],
+    );
+    score(
+        &mut e,
+        "へんかんせいどをあげる",
+        "",
+        &[("返還制度を上げる", -0.3), ("変換精度を上げる", -1.9)],
+    );
+    let list = space(&mut e, "hennkannseidogawarui");
+    assert_eq!(list[1], "変換精度が悪い", "{list:?}");
+    e.process_key(&press_key(Keysym::SPACE));
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "へんかんせいど"), ["変換精度"]);
+    e.set_surrounding_context("", "");
+    e.reset();
+    assert_eq!(space(&mut e, "hennkannseidowoageru")[0], "変換精度を上げる");
+}
+
+/// Costs as in the system dictionary (20000 and up: no frequency known),
+/// scores as measured on jinen-v2-small.
+const FUNCTION_WORDS: &str = r#"[
+    {"reading":"まで","candidates":[{"surface":"迄","score":7615.0},{"surface":"まで","score":20000.0},{"surface":"マデ","score":20001.0}]},
+    {"reading":"から","candidates":[{"surface":"カラ","score":3228.0},{"surface":"殻","score":5260.0},{"surface":"から","score":6768.0}]},
+    {"reading":"どこ","candidates":[{"surface":"何処","score":216.0},{"surface":"どこ","score":729.0}]},
+    {"reading":"ない","candidates":[{"surface":"ない","score":0.0},{"surface":"無い","score":0.0}]},
+    {"reading":"なに","candidates":[{"surface":"何","score":100.0},{"surface":"なに","score":300.0}]},
+    {"reading":"〈仮名〉から","candidates":[{"surface":"から","score":0.0}]},
+    {"reading":"〈仮名〉まで","candidates":[{"surface":"まで","score":0.0}]},
+    {"reading":"〈仮名〉ない","candidates":[{"surface":"ない","score":0.0}]},
+    {"reading":"わたし","candidates":[{"surface":"わたし","score":0.0},{"surface":"私","score":263.0}]},
+    {"reading":"らせんがん","candidates":[{"surface":"螺旋丸","score":20000.0}]},
+    {"reading":"あっぷでーと","candidates":[{"surface":"アップデート","score":3844.0},{"surface":"upd8","score":20000.0}]}
+]"#;
+
+fn function_word_engine() -> InputMethodEngine {
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(FUNCTION_WORDS));
+    for (katakana, top) in [
+        ("マデ", "まで"),
+        ("カラ", "から"),
+        ("ドコ", "どこ"),
+        ("ナイ", "ない"),
+        ("ナニ", "なに"),
+        ("ワタシ", "わたし"),
+        ("ラセンガン", "螺旋岩"),
+        ("アップデート", "Update"),
+    ] {
+        seed_model_cache(&mut e, katakana, "", &[top]);
+    }
+    score(
+        &mut e,
+        "まで",
+        "",
+        &[("まで", -0.08), ("迄", -2.78), ("マデ", -4.54)],
+    );
+    score(
+        &mut e,
+        "から",
+        "",
+        &[("から", -0.37), ("カラ", -3.43), ("殻", -3.12)],
+    );
+    score(&mut e, "どこ", "", &[("どこ", -0.33), ("何処", -1.43)]);
+    score(&mut e, "ない", "", &[("ない", -0.58), ("無い", -1.40)]);
+    score(&mut e, "わたし", "", &[("わたし", -0.48), ("私", -2.89)]);
+    score(&mut e, "なに", "", &[("なに", -0.5), ("何", -1.2)]);
+    score(
+        &mut e,
+        "らせんがん",
+        "",
+        &[("螺旋岩", -0.86), ("螺旋丸", -3.98)],
+    );
+    score(
+        &mut e,
+        "あっぷでーと",
+        "",
+        &[
+            ("アップデート", -1.33),
+            ("あっぷでーと", -13.33),
+            ("Update", -0.5),
+        ],
+    );
+    e
+}
+
+#[test]
+fn words_written_in_kana_stay_in_kana() {
+    for (romaji, kana) in [
+        ("made", "まで"),
+        ("kara", "から"),
+        ("doko", "どこ"),
+        ("nai", "ない"),
+    ] {
+        let mut e = function_word_engine();
+        assert_eq!(space(&mut e, romaji)[0], kana, "{romaji}");
+        let mut e = function_word_engine();
+        assert_eq!(live(&mut e, romaji), kana, "{romaji} (live)");
+    }
+    // …while a word as usual in kanji as in kana is converted.
+    let mut e = function_word_engine();
+    assert_eq!(space(&mut e, "watasi")[0], "私");
+    let mut e = function_word_engine();
+    assert_eq!(space(&mut e, "nani")[0], "何");
+}
+
+#[test]
+fn a_dictionary_word_leads_over_a_compound_the_model_made_up() {
+    let mut e = function_word_engine();
+    let list = space(&mut e, "rasenngann");
+    assert_eq!(&list[..2], ["螺旋丸", "螺旋岩"], "{list:?}");
+    let mut e = function_word_engine();
+    assert_eq!(live(&mut e, "rasenngann"), "螺旋丸");
+    // Far-fetched in the model's eyes, the dictionary's word stays behind.
+    let mut e = function_word_engine();
+    score(&mut e, "らせんがん", "", &[("螺旋丸", -5.2)]);
+    assert_eq!(space(&mut e, "rasenngann")[0], "螺旋岩");
+}
+
+#[test]
+fn an_english_answer_gives_way_to_the_katakana() {
+    let mut e = function_word_engine();
+    let list = space(&mut e, "appude-to");
+    assert_eq!(list[0], "アップデート", "{list:?}");
+    assert!(!list.contains(&"Update".to_string()), "{list:?}");
+    let mut e = function_word_engine();
+    assert_eq!(live(&mut e, "appude-to"), "アップデート");
+}
+
+/// Costs as in the system dictionary, scores as measured on jinen-v2-small.
+const CUTS: &str = r#"[
+    {"reading":"くろ","candidates":[{"surface":"黒","score":2000.0}]},
+    {"reading":"くろき","candidates":[{"surface":"黒木","score":5000.0}]},
+    {"reading":"ちょう","candidates":[{"surface":"蝶","score":4500.0}]},
+    {"reading":"きちょう","candidates":[{"surface":"貴重","score":3000.0},{"surface":"きちょう","score":9000.0}]},
+    {"reading":"〈仮名〉き","candidates":[{"surface":"き","score":0.0}]}
+]"#;
+
+fn cut_engine() -> InputMethodEngine {
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(CUTS));
+    seed_model_cache(&mut e, "クロキチョウ", "", &["黒き蝶"]);
+    score(
+        &mut e,
+        "くろきちょう",
+        "",
+        &[("黒き蝶", -0.08), ("黒貴重", -6.51), ("黒木蝶", -12.53)],
+    );
+    e
+}
+
+#[test]
+fn the_reading_is_also_cut_into_words_at_other_places() {
+    let e = cut_engine();
+    // Cheapest cut first; the sentence itself is left out.
+    let texts = |e: &InputMethodEngine| -> Vec<String> {
+        e.lattice_alternatives("くろきちょう", "黒き蝶", true)
+            .into_iter()
+            .map(|recut| recut.text)
+            .collect()
+    };
+    assert_eq!(texts(&e), ["黒貴重", "黒木蝶"]);
+    // Without the frequency data there is no telling a likely cut.
+    let mut e = cut_engine();
+    e.config.word_prior = 0.0;
+    assert!(texts(&e).is_empty());
+}
+
+#[test]
+fn other_cuts_are_offered_where_the_model_does_not_find_them_far_fetched() {
+    let mut e = cut_engine();
+    let list = space(&mut e, "kurokityou");
+    assert_eq!(&list[..2], ["黒き蝶", "黒貴重"], "{list:?}");
+    assert!(!list.contains(&"黒木蝶".to_string()), "{list:?}");
+}
+
+#[test]
+fn a_long_sentence_is_recut_phrase_by_phrase() {
+    let json = r#"[
+        {"reading":"ここ","candidates":[{"surface":"ここ","score":0.0},{"surface":"此処","score":3000.0}]},
+        {"reading":"きもの","candidates":[{"surface":"着物","score":3000.0}]},
+        {"reading":"はきもの","candidates":[{"surface":"履物","score":4000.0}]},
+        {"reading":"ぬぐ","candidates":[{"surface":"脱ぐ","score":3000.0}]},
+        {"reading":"〈仮名〉で","candidates":[{"surface":"で","score":0.0}]},
+        {"reading":"〈仮名〉は","candidates":[{"surface":"は","score":0.0}]},
+        {"reading":"〈仮名〉を","candidates":[{"surface":"を","score":0.0}]},
+        {"reading":"〈仮名〉では","candidates":[{"surface":"では","score":0.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.dicts.system = Some(dict_from_json(json));
+    let reading = "ここではきものをぬぐすごくながいぶんしょうのさいご";
+    let sentence = "ここでは着物を脱ぐすごく長い文章の最後";
+    let found: Vec<String> = e
+        .lattice_alternatives(reading, sentence, true)
+        .into_iter()
+        .map(|recut| recut.text)
+        .collect();
+    assert!(
+        found.contains(&"ここで履物を脱ぐすごく長い文章の最後".to_string()),
+        "{found:?}"
+    );
+}
+
+/// What the user chose before speaks for a spelling of another word.
+fn persona_engine() -> InputMethodEngine {
+    let json = r#"[
+        {"reading":"たぶん","candidates":[{"surface":"たぶん","score":1500.0},{"surface":"多分","score":2696.0}]},
+        {"reading":"だいじょうぶ","candidates":[{"surface":"大丈夫","score":1000.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.config.auto_persona = true;
+    e.dicts.system = Some(dict_from_json(json));
+    let cache = e.learning.as_mut().unwrap();
+    cache.record_chosen("でき", "出来");
+    cache.record_chosen("いろんな", "色んな");
+    seed_model_cache(&mut e, "タブンダイジョウブ", "", &["たぶん大丈夫"]);
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "",
+        &[("たぶん大丈夫", -0.11), ("多分大丈夫", -0.25)],
+    );
+    e
+}
+
+#[test]
+fn the_users_own_words_speak_for_a_spelling_of_another_word() {
+    let mut e = persona_engine();
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "出来 色んな",
+        &[("たぶん大丈夫", -4.6), ("多分大丈夫", -0.2)],
+    );
+    let list = space(&mut e, "tabunndaijoubu");
+    assert_eq!(&list[..2], ["多分大丈夫", "たぶん大丈夫"], "{list:?}");
+    assert_eq!(e.learned_persona, "出来 色んな");
+    // Live conversion shows the same.
+    let mut e = persona_engine();
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "出来 色んな",
+        &[("たぶん大丈夫", -4.6), ("多分大丈夫", -0.2)],
+    );
+    assert_eq!(live(&mut e, "tabunndaijoubu"), "多分大丈夫");
+}
+
+#[test]
+fn the_persona_only_counts_for_what_it_changes() {
+    // The persona leaves the two as they were: nothing for it to say.
+    let mut e = persona_engine();
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "出来 色んな",
+        &[("たぶん大丈夫", -0.2), ("多分大丈夫", -0.3)],
+    );
+    assert_eq!(space(&mut e, "tabunndaijoubu")[0], "たぶん大丈夫");
+    // A small move is as often chance as meaning.
+    let mut e = persona_engine();
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "出来 色んな",
+        &[("たぶん大丈夫", -1.7), ("多分大丈夫", -0.25)],
+    );
+    assert_eq!(space(&mut e, "tabunndaijoubu")[0], "たぶん大丈夫");
+    // It speaks for 多分, but without it the model finds that far-fetched.
+    let mut e = persona_engine();
+    score(&mut e, "たぶんだいじょうぶ", "", &[("多分大丈夫", -3.4)]);
+    score(
+        &mut e,
+        "たぶんだいじょうぶ",
+        "出来 色んな",
+        &[("たぶん大丈夫", -4.6), ("多分大丈夫", -0.2)],
+    );
+    assert_eq!(space(&mut e, "tabunndaijoubu")[0], "たぶん大丈夫");
+    // Switched off, the learning record is not consulted this way.
+    let mut e = persona_engine();
+    e.config.auto_persona = false;
+    assert_eq!(space(&mut e, "tabunndaijoubu")[0], "たぶん大丈夫");
+    assert_eq!(e.learned_persona, "");
+}
+
+#[test]
+fn kanji_preference_shows_in_live_conversion_too() {
+    let json = r#"[{"reading":"いろんな","candidates":[{"surface":"色んな","score":0.0}]},{"reading":"たんご","candidates":[{"surface":"単語","score":0.0}]}]"#;
+    let mut e = engine(&[]);
+    e.config.kanji_preference = 2.0;
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "イロンナタンゴ", "", &["いろんな単語"]);
+    score(
+        &mut e,
+        "いろんなたんご",
+        "",
+        &[("いろんな単語", -0.3), ("色んな単語", -1.4)],
+    );
+    assert_eq!(live(&mut e, "ironnnatango"), "色んな単語");
+    engine_space_first(&mut e, "色んな単語");
+}
+
+#[test]
+fn a_picked_cut_teaches_its_words() {
+    let mut e = cut_engine();
+    let list = space(&mut e, "kurokityou");
+    assert_eq!(list[1], "黒貴重", "{list:?}");
+    e.process_key(&press_key(Keysym::SPACE));
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(learned(&e, "きちょう"), ["貴重"]);
+    // In another sentence the cut with that word leads, as long as the
+    // model does not find it far-fetched.
+    e.set_surrounding_context("", "");
+    e.reset();
+    let json = format!(
+        "{}{}",
+        &CUTS[..CUTS.len() - 1],
+        r#",{"reading":"しろ","candidates":[{"surface":"白","score":2000.0}]}]"#
+    );
+    e.dicts.system = Some(dict_from_json(&json));
+    seed_model_cache(&mut e, "シロキチョウ", "", &["白き蝶"]);
+    score(
+        &mut e,
+        "しろきちょう",
+        "",
+        &[("白き蝶", -0.3), ("白貴重", -3.9)],
+    );
+    seed_model_cache(&mut e, "キチョウ", "", &["貴重"]);
+    score(&mut e, "きちょう", "", &[("貴重", -0.2)]);
+    assert_eq!(space(&mut e, "sirokityou")[0], "白貴重");
+}
+
+const FORMS: &str = r#"[
+    {"reading":"はなす","candidates":[{"surface":"話す","score":100.0},{"surface":"離す","score":2000.0}]},
+    {"reading":"かいもの","candidates":[{"surface":"買い物","score":500.0}]},
+    {"reading":"かい","candidates":[{"surface":"会","score":500.0},{"surface":"貝","score":3000.0}]},
+    {"reading":"〈活〉はなせ","candidates":[{"surface":"話せ","score":100.0},{"surface":"離せ","score":2000.0},{"surface":"放せ","score":2500.0}]},
+    {"reading":"〈活〉かい","candidates":[{"surface":"買い","score":300.0},{"surface":"書い","score":400.0},{"surface":"飼い","score":3000.0}]}
+]"#;
+
+#[test]
+fn a_conjugated_word_gets_the_other_verbs_of_its_reading() {
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(FORMS));
+    seed_model_cache(&mut e, "ソノコトハハナセナイ", "", &["そのことは話せない"]);
+    let list = space(&mut e, "sonokotohahanasenai");
+    assert_eq!(list[0], "そのことは話せない");
+    for text in ["そのことは離せない", "そのことは放せない"] {
+        assert!(list.contains(&text.to_string()), "{text} in {list:?}");
+    }
+    // Left in kana by the model, the verb is offered in kanji.
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(FORMS));
+    seed_model_cache(&mut e, "ハナセナイ", "", &["はなせない"]);
+    let list = space(&mut e, "hanasenai");
+    assert!(list.contains(&"話せない".to_string()), "{list:?}");
+}
+
+#[test]
+fn a_conjugated_form_is_not_taken_for_a_word_or_part_of_one() {
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(FORMS));
+    // 買い in 買い物 is no conjugation going on: nothing follows in kana.
+    seed_model_cache(&mut e, "カイモノニイク", "", &["買い物に行く"]);
+    let list = space(&mut e, "kaimononiiku");
+    assert!(!list.iter().any(|t| t.contains("書い物")), "{list:?}");
+    // 会 is a word: no form stands in for it, and it for none.
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(FORMS));
+    seed_model_cache(&mut e, "カイニデル", "", &["会に出る"]);
+    let list = space(&mut e, "kainideru");
+    assert!(list.contains(&"貝に出る".to_string()), "{list:?}");
+    assert!(!list.iter().any(|t| t.contains("書い")), "{list:?}");
+    // Alone, the reading is not a form at all.
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(FORMS));
+    let list = space(&mut e, "kai");
+    assert!(!list.contains(&"書い".to_string()), "{list:?}");
+}
+
+#[test]
+fn kanji_preference_leaves_words_alone_that_are_as_good_as_always_kana() {
+    // Costs as in the system dictionary: ありがとう is far commoner than
+    // 有難う, ございます is a function word, すごい / 凄い are close.
+    let json = r#"[
+        {"reading":"ありがとう","candidates":[{"surface":"ありがとう","score":646.0},{"surface":"有難う","score":2392.0}]},
+        {"reading":"ございます","candidates":[{"surface":"御座います","score":3000.0}]},
+        {"reading":"〈仮名〉ございます","candidates":[{"surface":"ございます","score":0.0}]},
+        {"reading":"できる","candidates":[{"surface":"できる","score":0.0},{"surface":"出来る","score":804.0}]},
+        {"reading":"〈仮名〉できる","candidates":[{"surface":"できる","score":0.0}]},
+        {"reading":"すごい","candidates":[{"surface":"すごい","score":1867.0},{"surface":"凄い","score":2439.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.config.kanji_preference = 2.0;
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(
+        &mut e,
+        "アリガトウゴザイマス",
+        "",
+        &["ありがとうございます"],
+    );
+    score(
+        &mut e,
+        "ありがとうございます",
+        "",
+        &[
+            ("ありがとうございます", -0.1),
+            ("有難うございます", -1.2),
+            ("ありがとう御座います", -1.5),
+        ],
+    );
+    assert_eq!(live(&mut e, "arigatougozaimasu"), "ありがとうございます");
+    let list = space_again(&mut e);
+    assert_eq!(list[0], "ありがとうございます", "{list:?}");
+    assert!(list.contains(&"有難うございます".to_string()), "{list:?}");
+    // A word about as usual in kanji follows the preference.
+    let mut e = engine(&[]);
+    e.config.word_prior = 0.3;
+    e.config.kanji_preference = 2.0;
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "スゴイネ", "", &["すごいね"]);
+    score(
+        &mut e,
+        "すごいね",
+        "",
+        &[("すごいね", -0.2), ("凄いね", -1.3)],
+    );
+    assert_eq!(live(&mut e, "sugoine"), "凄いね");
+    // So does a function word whose kanji is not far behind: a matter of
+    // taste, and the preference is the user's taste.
+    seed_model_cache(&mut e, "デキルヨ", "", &["できるよ"]);
+    score(
+        &mut e,
+        "できるよ",
+        "",
+        &[("できるよ", -0.3), ("出来るよ", -1.4)],
+    );
+    e.reset();
+    assert_eq!(live(&mut e, "dekiruyo"), "出来るよ");
+}
+
+/// Space on what is already typed: the candidate texts.
+fn space_again(e: &mut InputMethodEngine) -> Vec<String> {
+    e.process_key(&press_key(Keysym::SPACE));
+    e.candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+#[test]
+fn kana_that_only_reads_like_a_word_does_not_hide_the_word_behind_it() {
+    // は|で of それはできない reads like 派手; できない begins inside it.
+    let json = r#"[
+        {"reading":"はで","candidates":[{"surface":"派手","score":3000.0}]},
+        {"reading":"できない","candidates":[{"surface":"出来ない","score":3000.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ソレハデキナイ", "", &["それはできない"]);
+    let list = space(&mut e, "sorehadekinai");
+    assert!(list.contains(&"それは出来ない".to_string()), "{list:?}");
+}
+
+#[test]
+fn kanji_preference_leaves_a_bare_word_alone_that_is_as_good_as_always_kana() {
+    let json = r#"[
+        {"reading":"そうする","candidates":[{"surface":"そうする","score":1893.0},{"surface":"奏する","score":4111.0}]},
+        {"reading":"たくさん","candidates":[{"surface":"たくさん","score":2148.0},{"surface":"沢山","score":3013.0}]}
+    ]"#;
+    let seed = |e: &mut InputMethodEngine| {
+        e.config.word_prior = 0.3;
+        e.config.kanji_preference = 2.0;
+        e.dicts.system = Some(dict_from_json(json));
+        seed_model_cache(e, "ソウスル", "", &["そうする"]);
+        seed_model_cache(e, "タクサン", "", &["たくさん"]);
+        score(e, "そうする", "", &[("そうする", -0.2), ("奏する", -1.0)]);
+        score(e, "たくさん", "", &[("たくさん", -0.2), ("沢山", -1.0)]);
+    };
+    let mut e = engine(&[]);
+    seed(&mut e);
+    assert_eq!(space(&mut e, "sousuru")[0], "そうする");
+    let mut e = engine(&[]);
+    seed(&mut e);
+    assert_eq!(space(&mut e, "takusann")[0], "沢山");
+}
+
+#[test]
+fn a_verb_is_found_inside_kana_that_also_reads_as_a_longer_word() {
+    // かいた is a place name too (頴田); the verb is 書い|た, 描い|た.
+    let json = r#"[
+        {"reading":"かいた","candidates":[{"surface":"頴田","score":8000.0}]},
+        {"reading":"〈活〉かい","candidates":[{"surface":"書い","score":400.0},{"surface":"描い","score":900.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "エヲカイタ", "", &["絵をかいた"]);
+    let list = space(&mut e, "ewokaita");
+    for text in ["絵を書いた", "絵を描いた", "絵を頴田"] {
+        assert!(list.contains(&text.to_string()), "{text} in {list:?}");
+    }
+}
+
+#[test]
+fn kana_that_begins_with_a_particle_does_not_hide_the_word_behind_it() {
+    // にの is a name too (ニノ); after 相談 it is に and the verb のっ|た.
+    let json = r#"[
+        {"reading":"そうだん","candidates":[{"surface":"相談","score":1500.0}]},
+        {"reading":"にの","candidates":[{"surface":"ニノ","score":4387.0}]},
+        {"reading":"〈活〉のっ","candidates":[{"surface":"乗っ","score":2196.0},{"surface":"載っ","score":2921.0}]}
+    ]"#;
+    let mut e = engine(&[]);
+    e.dicts.system = Some(dict_from_json(json));
+    seed_model_cache(&mut e, "ソウダンニノッタ", "", &["相談にのった"]);
+    let list = space(&mut e, "soudannninotta");
+    for text in ["相談に乗った", "相談に載った"] {
+        assert!(list.contains(&text.to_string()), "{text} in {list:?}");
+    }
+}
diff --git a/karukan-im/core/src/core/engine/tests/rank.rs b/karukan-im/core/src/core/engine/tests/rank.rs
new file mode 100644
index 0000000..e8fa1b1
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/rank.rs
@@ -0,0 +1,675 @@
+//! Ranking with the model, the lattice and the learning record together
+//! (`engine::rank`), and what Space and live conversion make of it
+//! (`engine::ranked`). The model is stood in for by its two caches.
+
+use super::lattice::lattice_engine;
+use super::*;
+use crate::core::engine::rank::{Purpose, word_before};
+
+fn score(engine: &mut InputMethodEngine, reading: &str, lctx: &str, scores: &[(&str, f32)]) {
+    for (surface, value) in scores {
+        engine.score_cache.insert(
+            crate::core::engine::cache::ModelRole::Main,
+            reading,
+            lctx,
+            surface,
+            *value,
+        );
+    }
+}
+
+fn ranked(
+    engine: &mut InputMethodEngine,
+    reading: &str,
+    lctx: &str,
+    beams: &[&str],
+) -> Vec<String> {
+    let beams: Vec<String> = beams.iter().map(|s| s.to_string()).collect();
+    engine
+        .rank(
+            reading,
+            lctx,
+            &beams,
+            Purpose::Space,
+            crate::core::engine::cache::ModelRole::Main,
+            true,
+        )
+        .unwrap()
+        .list
+        .into_iter()
+        .map(|r| r.text)
+        .collect()
+}
+
+fn type_keys(engine: &mut InputMethodEngine, romaji: &str) {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+}
+
+fn space(engine: &mut InputMethodEngine, romaji: &str) -> Vec<String> {
+    type_keys(engine, romaji);
+    engine.process_key(&press_key(Keysym::SPACE));
+    engine
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+fn committed(result: &EngineResult) -> Option<String> {
+    result.actions.iter().find_map(|action| match action {
+        EngineAction::Commit(text) => Some(text.clone()),
+        _ => None,
+    })
+}
+
+fn chosen(engine: &InputMethodEngine, reading: &str) -> Vec<String> {
+    engine.learning.as_ref().unwrap().chosen(reading)
+}
+
+#[test]
+fn without_a_model_the_lattice_decides() {
+    let mut e = lattice_engine();
+    let list = ranked(&mut e, "かんじがよめない", "", &[]);
+    assert_eq!(list[0], "感じが読めない");
+    assert!(list.contains(&"漢字が読めない".to_string()));
+}
+
+#[test]
+fn the_model_decides_between_real_words() {
+    // The lattice has 感じ as the commoner word; the model knows what is
+    // read.
+    let mut e = lattice_engine();
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("感じが読めない", -4.0), ("漢字が読めない", -0.3)],
+    );
+    let list = ranked(&mut e, "かんじがよめない", "", &["漢字が読めない"]);
+    assert_eq!(list[0], "漢字が読めない");
+    assert_eq!(list[1], "感じが読めない");
+}
+
+#[test]
+fn a_sentence_of_made_up_words_needs_the_model_to_be_very_sure() {
+    let mut e = lattice_engine();
+    // 完治 is no word of any dictionary. A little ahead in the model's
+    // eyes is not enough against real words ...
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("完治が読めない", -0.5), ("感じが読めない", -2.5)],
+    );
+    let list = ranked(&mut e, "かんじがよめない", "", &["完治が読めない"]);
+    assert_eq!(list[0], "感じが読めない");
+    // ... far ahead is.
+    let mut e = lattice_engine();
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("完治が読めない", -0.5), ("感じが読めない", -16.0)],
+    );
+    let list = ranked(&mut e, "かんじがよめない", "", &["完治が読めない"]);
+    assert_eq!(list[0], "完治が読めない");
+}
+
+#[test]
+fn a_sentence_that_drops_part_of_the_reading_falls_behind() {
+    let mut e = lattice_engine();
+    score(
+        &mut e,
+        "かんじが",
+        "",
+        &[("漢字", -0.1), ("感じが", -3.0), ("漢字が", -3.5)],
+    );
+    // The model dropped the が: 漢字 would have to stand for all four
+    // kana, which no dictionary says it does.
+    let list = ranked(&mut e, "かんじが", "", &["漢字"]);
+    assert_eq!(list[0], "感じが");
+    let at = |text: &str| list.iter().position(|t| t == text).unwrap();
+    assert!(at("漢字") > at("漢字が"));
+}
+
+#[test]
+fn what_the_user_picked_leads_unless_the_model_objects_strongly() {
+    let mut e = lattice_engine();
+    e.learning.as_mut().unwrap().record_chosen("かんじ", "漢字");
+    // 3 nats behind in the model's eyes: the pick still leads.
+    score(
+        &mut e,
+        "かんじにならない",
+        "",
+        &[("感じにならない", -0.3), ("漢字にならない", -3.3)],
+    );
+    let list = ranked(&mut e, "かんじにならない", "", &["感じにならない"]);
+    assert_eq!(list[0], "漢字にならない");
+    // 7 nats behind: the sentence plainly wants the other word, and 感じ
+    // is as everyday a word as 漢字.
+    score(
+        &mut e,
+        "かんじをかいた",
+        "",
+        &[("感じを書いた", -0.3), ("漢字を書いた", -7.3)],
+    );
+    let list = ranked(&mut e, "かんじをかいた", "", &["感じを書いた"]);
+    assert_eq!(list[0], "感じを書いた");
+}
+
+#[test]
+fn a_rare_word_once_picked_holds_against_more_than_an_everyday_one() {
+    // 幹事 is no everyday word in this data (6500): whoever picked it
+    // means it. 4 nats behind in the model's eyes and 3500 dearer in the
+    // lattice, it still leads — where 漢字, picked the same way, would
+    // have given way to 感じ.
+    let mut e = lattice_engine();
+    e.learning.as_mut().unwrap().record_chosen("かんじ", "幹事");
+    score(
+        &mut e,
+        "かんじにならない",
+        "",
+        &[("感じにならない", -0.3), ("幹事にならない", -4.3)],
+    );
+    let list = ranked(&mut e, "かんじにならない", "", &["感じにならない"]);
+    assert_eq!(list[0], "幹事にならない");
+    let mut e = lattice_engine();
+    e.learning.as_mut().unwrap().record_chosen("かんじ", "漢字");
+    score(
+        &mut e,
+        "かんじにならない",
+        "",
+        &[("感じにならない", -0.3), ("漢字にならない", -6.9)],
+    );
+    let list = ranked(&mut e, "かんじにならない", "", &["感じにならない"]);
+    assert_eq!(list[0], "感じにならない");
+}
+
+#[test]
+fn between_two_words_the_user_picked_the_model_decides() {
+    let mut e = lattice_engine();
+    {
+        let cache = e.learning.as_mut().unwrap();
+        cache.record_chosen("かんじ", "漢字");
+        cache.record_chosen("かんじ", "感じ");
+    }
+    // 感じ is the latest pick, and what the bare reading gives ...
+    assert_eq!(ranked(&mut e, "かんじ", "", &[])[0], "感じ");
+    // ... but the user writes 漢字 too: where the model prefers it by 3
+    // nats, it is the one.
+    score(
+        &mut e,
+        "かんじをかいた",
+        "",
+        &[("漢字を書いた", -0.3), ("感じを書いた", -3.3)],
+    );
+    let list = ranked(&mut e, "かんじをかいた", "", &["漢字を書いた"]);
+    assert_eq!(list[0], "漢字を書いた");
+    // Where the model cannot tell, the latest pick.
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("漢字が読めない", -1.0), ("感じが読めない", -1.2)],
+    );
+    let list = ranked(&mut e, "かんじがよめない", "", &["漢字が読めない"]);
+    assert_eq!(list[0], "感じが読めない");
+}
+
+#[test]
+fn what_was_picked_after_a_word_leads_after_that_word() {
+    let mut e = lattice_engine();
+    {
+        let cache = e.learning.as_mut().unwrap();
+        cache.record_chosen("かんじ", "漢字");
+        cache.record_after("絵", "かんじ", "感じ");
+    }
+    // After 絵の: 感じ, as picked there. Elsewhere: 漢字.
+    assert_eq!(ranked(&mut e, "えのかんじ", "", &[])[0], "絵の感じ");
+    assert_eq!(ranked(&mut e, "ここのかんじ", "", &[])[0], "ここの漢字");
+    // The word before can be in the text left of the reading: a kanji
+    // word, an English word, a number.
+    assert_eq!(ranked(&mut e, "かんじ", "絵の", &[])[0], "感じ");
+    assert_eq!(word_before("絵の"), "絵");
+    assert_eq!(word_before("Windows "), "Windows");
+    assert_eq!(word_before("Rustで"), "Rust");
+    assert_eq!(word_before("18"), "#");
+    assert_eq!(word_before("2025年"), "年");
+    assert_eq!(word_before("とてもいい"), "てもいい");
+    assert_eq!(word_before("そうだ。"), "");
+    assert_eq!(word_before(""), "");
+}
+
+#[test]
+fn a_very_rare_word_gives_way_to_a_far_commoner_one_when_the_model_hardly_minds() {
+    let mut e = InputMethodEngine::new();
+    e.config.alphabet_candidates = false;
+    use crate::core::engine::lattice::test_data::*;
+    e.dicts.lattice = Some(tiny(&[
+        ("きょうじゅう", NOUN, 5000, "今日中"),
+        ("きょうじゅう", NOUN, 8500, "凶獣"),
+        ("に", PARTICLE, 0, "に"),
+        ("やる", VERB, 2000, "やる"),
+    ]));
+    score(
+        &mut e,
+        "きょうじゅうにやる",
+        "",
+        &[("凶獣にやる", -0.8), ("今日中にやる", -4.1)],
+    );
+    let list = ranked(&mut e, "きょうじゅうにやる", "", &["凶獣にやる"]);
+    assert_eq!(list[0], "今日中にやる");
+    // Far behind in the model's eyes: the rare word is what was meant.
+    let mut e2 = InputMethodEngine::new();
+    e2.dicts.lattice = e.dicts.lattice.clone();
+    score(
+        &mut e2,
+        "きょうじゅうにやる",
+        "",
+        &[("凶獣にやる", -0.8), ("今日中にやる", -9.0)],
+    );
+    let list = ranked(&mut e2, "きょうじゅうにやる", "", &["凶獣にやる"]);
+    assert_eq!(list[0], "凶獣にやる");
+}
+
+#[test]
+fn common_kanji_leads_unasked_and_the_users_margin_reaches_further() {
+    use crate::core::engine::lattice::test_data::*;
+    let words = [
+        ("いろんな", ADVERB, 1600, "いろんな"),
+        ("いろんな", ADVERB, 1800, "色んな"),
+        ("きれい", NOUN, 2900, "きれい"),
+        ("きれい", NOUN, 3400, "綺麗"),
+        ("え", NOUN, 3000, "絵"),
+        ("むのう", NOUN, 4500, "無能"),
+        ("すぎる", BOUND_VERB, 0, "すぎる"),
+        ("すぎる", BOUND_VERB, 1, "過ぎる"),
+        ("ない", ADVERB, 0, "ない"),
+        ("ない", ADVERB, 0, "無い"),
+        ("かき", VERB, 2000, "書き"),
+        ("かい", VERB, 2600, "書い"),
+        ("て", PARTICLE, 0, "て"),
+        ("あげる", BOUND_VERB, 0, "あげる"),
+        ("あげる", BOUND_VERB, 1, "上げる"),
+        ("おまち", NOUN, 3500, "お待ち"),
+        ("ください", BOUND_VERB, 0, "ください"),
+        ("ください", BOUND_VERB, 800, "下さい"),
+    ];
+    let engine = || {
+        let mut e = InputMethodEngine::new();
+        e.config.alphabet_candidates = false;
+        e.dicts.lattice = Some(tiny(&words));
+        e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+        e
+    };
+    // Unasked: a common word, about as common in kanji, 2 nats behind.
+    let mut e = engine();
+    score(
+        &mut e,
+        "いろんなえ",
+        "",
+        &[("いろんな絵", -0.5), ("色んな絵", -2.5)],
+    );
+    assert_eq!(
+        ranked(&mut e, "いろんなえ", "", &["いろんな絵"])[0],
+        "色んな絵"
+    );
+    // Too far behind: the kana stays.
+    let mut e = engine();
+    score(
+        &mut e,
+        "いろんなえ",
+        "",
+        &[("いろんな絵", -0.5), ("色んな絵", -4.5)],
+    );
+    assert_eq!(
+        ranked(&mut e, "いろんなえ", "", &["いろんな絵"])[0],
+        "いろんな絵"
+    );
+    // A dearer kanji spelling: only with `kanji_preference`.
+    let mut e = engine();
+    score(&mut e, "きれい", "", &[("きれい", -0.5), ("綺麗", -2.0)]);
+    assert_eq!(ranked(&mut e, "きれい", "", &["きれい"])[0], "きれい");
+    e.config.kanji_preference = 2.0;
+    assert_eq!(ranked(&mut e, "きれい", "", &["きれい"])[0], "綺麗");
+    // The second half of a compound verb is kana unasked ...
+    let mut e = engine();
+    score(
+        &mut e,
+        "むのうすぎる",
+        "",
+        &[("無能すぎる", -0.2), ("無能過ぎる", -0.4)],
+    );
+    assert_eq!(
+        ranked(&mut e, "むのうすぎる", "", &["無能すぎる"])[0],
+        "無能すぎる"
+    );
+    // ... kanji within the user's margin ...
+    e.config.kanji_preference = 2.0;
+    assert_eq!(
+        ranked(&mut e, "むのうすぎる", "", &["無能すぎる"])[0],
+        "無能過ぎる"
+    );
+    // ... and without it once the user picked the kanji: in every form.
+    let mut e = engine();
+    score(
+        &mut e,
+        "むのうすぎる",
+        "",
+        &[("無能すぎる", -0.2), ("無能過ぎる", -0.4)],
+    );
+    e.learning.as_mut().unwrap().record_stem("す", "過", true);
+    assert_eq!(
+        ranked(&mut e, "むのうすぎる", "", &["無能すぎる"])[0],
+        "無能過ぎる"
+    );
+    // The same verb after て is an auxiliary, and those stay in kana
+    // whatever the margin (書き上げる, but 書いてあげる); so do the polite
+    // ones (お待ちください).
+    let mut e = engine();
+    e.config.kanji_preference = 5.0;
+    score(
+        &mut e,
+        "かきあげる",
+        "",
+        &[("書きあげる", -0.2), ("書き上げる", -0.4)],
+    );
+    score(
+        &mut e,
+        "かいてあげる",
+        "",
+        &[("書いてあげる", -0.2), ("書いて上げる", -0.4)],
+    );
+    score(
+        &mut e,
+        "おまちください",
+        "",
+        &[("お待ちください", -0.2), ("お待ち下さい", -0.4)],
+    );
+    assert_eq!(
+        ranked(&mut e, "かきあげる", "", &["書きあげる"])[0],
+        "書き上げる"
+    );
+    assert_eq!(
+        ranked(&mut e, "かいてあげる", "", &["書いてあげる"])[0],
+        "書いてあげる"
+    );
+    assert_eq!(
+        ranked(&mut e, "おまちください", "", &["お待ちください"])[0],
+        "お待ちください"
+    );
+    // Kanji nobody writes any more is never put there unasked.
+    let mut e = engine();
+    e.config.kanji_preference = 5.0;
+    score(&mut e, "ない", "", &[("ない", -0.2), ("無い", -0.4)]);
+    assert_eq!(ranked(&mut e, "ない", "", &["ない"])[0], "ない");
+    // Kana the user picked stays kana.
+    let mut e = engine();
+    e.config.kanji_preference = 5.0;
+    e.learning
+        .as_mut()
+        .unwrap()
+        .record_chosen("きれい", "きれい");
+    score(&mut e, "きれい", "", &[("きれい", -0.5), ("綺麗", -0.6)]);
+    assert_eq!(ranked(&mut e, "きれい", "", &["きれい"])[0], "きれい");
+}
+
+#[test]
+fn a_counter_follows_a_number() {
+    let mut e = lattice_engine();
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"〈数〉かい","candidates":[{"surface":"回","score":0.0},{"surface":"階","score":1.0}]}]"#,
+    ));
+    // かい alone is the cheapest word; after a number the counter.
+    assert_eq!(ranked(&mut e, "かい", "", &[])[0], "書い");
+    assert_eq!(ranked(&mut e, "かい", "3", &[])[0], "回");
+    // What was picked after a number is remembered for every number.
+    e.learn_word("かい", "階", "#", None, false);
+    assert_eq!(chosen(&e, "〈数〉かい"), ["階"]);
+    assert!(chosen(&e, "かい").is_empty());
+    assert_eq!(ranked(&mut e, "かい", "12", &[])[0], "階");
+    assert_eq!(ranked(&mut e, "かい", "", &[])[0], "書い");
+}
+
+#[test]
+fn space_lists_the_ranking_and_live_conversion_shows_its_leader() {
+    let mut e = lattice_engine();
+    seed_model_cache(&mut e, "カンジガヨメナイ", "", &["漢字が読めない"]);
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("感じが読めない", -4.0), ("漢字が読めない", -0.3)],
+    );
+    e.live.enabled = true;
+    type_keys(&mut e, "kanjigayomenai");
+    assert_eq!(e.preedit().unwrap().text(), "漢字が読めない");
+    e.process_key(&press_key(Keysym::SPACE));
+    let list: Vec<String> = e
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect();
+    assert_eq!(list[0], "漢字が読めない");
+    assert_eq!(list[1], "感じが読めない");
+    assert!(list.contains(&"かんじがよめない".to_string()));
+    assert!(list.contains(&"カンジガヨメナイ".to_string()));
+}
+
+#[test]
+fn live_conversion_works_from_the_lattice_alone_while_no_model_answers() {
+    let mut e = lattice_engine();
+    e.live.enabled = true;
+    type_keys(&mut e, "kanjigayomenai");
+    assert_eq!(e.preedit().unwrap().text(), "感じが読めない");
+}
+
+#[test]
+fn picking_a_candidate_teaches_its_words_and_they_serve_elsewhere() {
+    let mut e = lattice_engine();
+    let list = space(&mut e, "kanjigayomenai");
+    assert_eq!(list[0], "感じが読めない");
+    let at = list.iter().position(|t| t == "漢字が読めない").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    let result = e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(committed(&result).as_deref(), Some("漢字が読めない"));
+    assert_eq!(chosen(&e, "かんじ"), ["漢字"]);
+    // In another sentence, while typing and on Space.
+    e.live.enabled = true;
+    type_keys(&mut e, "kanjiwokaita");
+    assert_eq!(e.preedit().unwrap().text(), "漢字を書いた");
+    e.process_key(&press_key(Keysym::SPACE));
+    assert_eq!(
+        e.candidates().unwrap().selected_text(),
+        Some("漢字を書いた")
+    );
+    // The sentence is labelled as the user's own, and Ctrl+Backspace
+    // forgets the word.
+    assert_eq!(
+        e.candidates().unwrap().selected().unwrap().source,
+        Some(CandidateSource::Learning)
+    );
+    e.process_key(&KeyEvent::new(
+        Keysym::BACKSPACE,
+        KeyModifiers {
+            control_key: true,
+            ..Default::default()
+        },
+        true,
+    ));
+    assert!(chosen(&e, "かんじ").is_empty());
+    assert_eq!(
+        e.candidates().unwrap().selected_text(),
+        Some("感じを書いた")
+    );
+}
+
+#[test]
+fn a_verb_picked_in_one_form_is_learned_for_all_and_kana_picked_over_it_for_its_form() {
+    let mut e = lattice_engine();
+    let list = space(&mut e, "munousugiru");
+    assert_eq!(list[0], "無能すぎる");
+    let at = list.iter().position(|t| t == "無能過ぎる").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(e.learning.as_ref().unwrap().stem("す", "過"), Some(true));
+    // Another form of the verb.
+    assert_eq!(space(&mut e, "munousugita")[0], "無能過ぎた");
+    // The kana picked over it in this form: the kana here, and the
+    // form that was picked in kanji stays as picked.
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.reset();
+    let list = space(&mut e, "munousugita");
+    let at = list.iter().position(|t| t == "無能すぎた").unwrap();
+    for _ in 0..at {
+        e.process_key(&press_key(Keysym::SPACE));
+    }
+    e.process_key(&press_key(Keysym::RETURN));
+    assert_eq!(e.learning.as_ref().unwrap().stem("す", "過"), Some(false));
+    assert_eq!(space(&mut e, "munousugita")[0], "無能すぎた");
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.process_key(&press_key(Keysym::ESCAPE));
+    e.reset();
+    assert_eq!(space(&mut e, "munousugiru")[0], "無能過ぎる");
+}
+
+#[test]
+fn the_learning_free_conversion_ignores_what_was_picked() {
+    let mut e = lattice_engine();
+    e.learning.as_mut().unwrap().record_chosen("かんじ", "漢字");
+    type_keys(&mut e, "kanjigayomenai");
+    e.process_key(&press_key(Keysym::TAB));
+    assert_eq!(
+        e.candidates().unwrap().selected_text(),
+        Some("感じが読めない")
+    );
+}
+
+#[test]
+fn a_registered_word_stands_for_kana_no_dictionary_knows() {
+    let mut e = lattice_engine();
+    e.dicts.user = Some(dict_from_json(
+        r#"[{"reading":"ふーたお","candidates":[{"surface":"胡桃","score":0.0}]},
+            {"reading":"かんじが","candidates":[{"surface":"カン・ジガ","score":0.0}]}]"#,
+    ));
+    // The model has never seen 胡桃 read ふーたお and makes up フータオ:
+    // its low score for the registered word is no verdict on it.
+    score(
+        &mut e,
+        "ふーたお",
+        "",
+        &[("フータオ", -0.3), ("胡桃", -10.0)],
+    );
+    assert_eq!(ranked(&mut e, "ふーたお", "", &["フータオ"])[0], "胡桃");
+    score(
+        &mut e,
+        "ふーたおがよめない",
+        "",
+        &[("フータオが読めない", -0.4), ("胡桃が読めない", -12.0)],
+    );
+    assert_eq!(
+        ranked(&mut e, "ふーたおがよめない", "", &["フータオが読めない"])[0],
+        "胡桃が読めない"
+    );
+    // Kana the dictionaries do have words for: there the model's verdict
+    // stands, and a name that happens to read like them stays behind.
+    score(
+        &mut e,
+        "かんじがよめない",
+        "",
+        &[("感じが読めない", -0.4), ("カン・ジガ読めない", -12.0)],
+    );
+    assert_eq!(
+        ranked(&mut e, "かんじがよめない", "", &["感じが読めない"])[0],
+        "感じが読めない"
+    );
+}
+
+#[test]
+fn a_picked_spelling_holds_fully_against_the_kana_and_the_model_picks_among_kanji() {
+    use crate::core::engine::lattice::test_data::*;
+    let words = [
+        ("もの", NOUN, 1000, "もの"),
+        ("もの", NOUN, 1800, "者"),
+        ("もの", NOUN, 1900, "物"),
+        ("が", PARTICLE, 0, "が"),
+    ];
+    let engine = || {
+        let mut e = InputMethodEngine::new();
+        e.config.alphabet_candidates = false;
+        e.dicts.lattice = Some(tiny(&words));
+        e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+        e
+    };
+    // 物 was picked. It shares its reading with 者, an everyday word, so
+    // it holds against 者 by less — but against もの, the same word in
+    // kana, by the full weight: 6 nats behind and 900 dearer, it leads.
+    let mut e = engine();
+    e.learning.as_mut().unwrap().record_chosen("もの", "物");
+    score(
+        &mut e,
+        "ものが",
+        "",
+        &[("ものが", -0.2), ("物が", -6.2), ("者が", -9.0)],
+    );
+    assert_eq!(ranked(&mut e, "ものが", "", &["ものが"])[0], "物が");
+    // 者, where the model puts it 6 nats ahead of 物, leads all the same.
+    let mut e = engine();
+    e.learning.as_mut().unwrap().record_chosen("もの", "物");
+    score(
+        &mut e,
+        "ものが",
+        "",
+        &[("ものが", -9.0), ("物が", -6.2), ("者が", -0.2)],
+    );
+    assert_eq!(ranked(&mut e, "ものが", "", &["者が"])[0], "者が");
+    // Nothing picked, `kanji_preference`: the cheapest kanji is not the
+    // only one asked about — the model likes 物 here, and 物 it is.
+    let mut e = engine();
+    e.config.kanji_preference = 2.0;
+    score(
+        &mut e,
+        "ものが",
+        "",
+        &[("ものが", -0.2), ("者が", -5.0), ("物が", -1.0)],
+    );
+    assert_eq!(ranked(&mut e, "ものが", "", &["ものが"])[0], "物が");
+}
+
+#[test]
+fn the_lattices_cut_with_the_models_words_is_a_candidate() {
+    use crate::core::engine::lattice::test_data::*;
+    let words = [
+        ("かんじ", NOUN, 3000, "感じ"),
+        ("かんじ", NOUN, 3900, "漢字"),
+        ("のに", PARTICLE, 0, "のに"),
+        ("の", PARTICLE, 0, "の"),
+        ("に", NOUN, 2000, "2"),
+    ];
+    let mut e = InputMethodEngine::new();
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(&words));
+    // The model knows the talk is about 漢字 and then loses its way
+    // (のに → の2); the lattice knows のに and only that 感じ is commoner.
+    // Neither wrote 漢字のに — the lattice's cut with the model's word.
+    score(
+        &mut e,
+        "かんじのに",
+        "",
+        &[("漢字の2", -0.5), ("漢字のに", -1.0), ("感じのに", -4.0)],
+    );
+    let list = ranked(&mut e, "かんじのに", "", &["漢字の2"]);
+    assert_eq!(list[0], "漢字のに");
+    assert!(list.contains(&"感じのに".to_string()));
+}
diff --git a/karukan-im/core/src/core/engine/tests/record.rs b/karukan-im/core/src/core/engine/tests/record.rs
new file mode 100644
index 0000000..5da6fbb
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/record.rs
@@ -0,0 +1,332 @@
+//! What the learning record may and may not do (revision 13): a pick
+//! says how a word is written, not that the word is wherever its kana
+//! turn up; a symbol can be a word; the words of what the user writes
+//! about; the words written a moment ago; a pick against another cut of
+//! the kana.
+
+use super::*;
+use crate::core::engine::cache::ModelRole;
+use crate::core::engine::lattice::test_data::*;
+use crate::core::engine::rank::Purpose;
+
+fn engine(words: &[(&str, u16, i16, &str)]) -> InputMethodEngine {
+    let mut e = InputMethodEngine::new();
+    e.config.prediction = false;
+    e.config.alphabet_candidates = false;
+    e.dicts.lattice = Some(tiny(words));
+    e.learning = Some(karukan_engine::LearningCache::new(Default::default()));
+    e
+}
+
+fn score(engine: &mut InputMethodEngine, lctx: &str, reading: &str, scores: &[(&str, f32)]) {
+    for (surface, value) in scores {
+        engine
+            .score_cache
+            .insert(ModelRole::Main, reading, lctx, surface, *value);
+    }
+}
+
+fn ranked(
+    engine: &mut InputMethodEngine,
+    lctx: &str,
+    reading: &str,
+    beam: &str,
+    purpose: Purpose,
+) -> Vec<String> {
+    engine
+        .rank(
+            reading,
+            lctx,
+            &[beam.to_string()],
+            purpose,
+            ModelRole::Main,
+            true,
+        )
+        .unwrap()
+        .list
+        .into_iter()
+        .map(|r| r.text)
+        .collect()
+}
+
+fn live(engine: &mut InputMethodEngine, reading: &str, beam: &str) -> String {
+    ranked(engine, "", reading, beam, Purpose::Live)[0].clone()
+}
+
+const CHIRYOU: [(&str, u16, i16, &str); 7] = [
+    ("ちりょう", NOUN, 1500, "治療"),
+    ("ち", NOUN, 3000, "血"),
+    ("りょう", NOUN, 2500, "量"),
+    ("りょう", NOUN, 2000, "両"),
+    ("りょう", NOUN, 3000, "寮"),
+    ("し", VERB, 500, "し"),
+    ("て", PARTICLE, 0, "て"),
+];
+
+#[test]
+fn a_pick_does_not_cut_a_word_in_two() {
+    // 量 was picked for りょう three times, 血 for ち once. ちりょうして is
+    // still 治療して: the picks say how りょう and ち are written where
+    // they are words, and here they are not.
+    let mut e = engine(&CHIRYOU);
+    for _ in 0..3 {
+        e.learning.as_mut().unwrap().record_chosen("りょう", "量");
+    }
+    e.learning.as_mut().unwrap().record_chosen("ち", "血");
+    score(
+        &mut e,
+        "",
+        "ちりょうして",
+        &[
+            ("治療して", -0.1),
+            ("血量して", -20.5),
+            ("血両して", -21.0),
+            ("ち量して", -15.9),
+        ],
+    );
+    assert_eq!(live(&mut e, "ちりょうして", "治療して"), "治療して");
+    // Where りょう is the word, the pick is the spelling.
+    score(
+        &mut e,
+        "",
+        "りょう",
+        &[("両", -0.3), ("量", -2.0), ("寮", -2.5)],
+    );
+    assert_eq!(live(&mut e, "りょう", "両"), "量");
+}
+
+#[test]
+fn the_lattice_is_not_searched_for_sentences_made_of_picks() {
+    // With every piece of the reading picked once, the cheapest
+    // sentences the lattice names are still the ones made of the words
+    // the reading is.
+    let mut e = engine(&CHIRYOU);
+    e.learning.as_mut().unwrap().record_chosen("りょう", "量");
+    e.learning.as_mut().unwrap().record_chosen("ち", "血");
+    let lattice = e.lattice("ちりょうして").unwrap();
+    let first = &lattice.nbest(
+        crate::core::engine::lattice::Edge::Closed,
+        crate::core::engine::lattice::Edge::Closed,
+        1,
+    )[0];
+    assert_eq!(first.text(), "治療して");
+}
+
+#[test]
+fn a_noun_picked_for_a_reading_is_not_how_its_particle_is_written() {
+    // 手 was picked for て. して is not し手.
+    let words = [
+        ("し", VERB, 500, "し"),
+        ("て", PARTICLE, 0, "て"),
+        ("て", NOUN, 2000, "手"),
+        ("みぎ", NOUN, 2000, "右"),
+        ("の", PARTICLE, 0, "の"),
+    ];
+    let mut e = engine(&words);
+    e.learning.as_mut().unwrap().record_chosen("て", "手");
+    score(&mut e, "", "して", &[("して", -0.1), ("し手", -6.0)]);
+    assert_eq!(live(&mut e, "して", "して"), "して");
+    // Picked right after 右の once, it is what stands there.
+    score(
+        &mut e,
+        "",
+        "みぎのて",
+        &[("右のて", -1.0), ("右の手", -4.5)],
+    );
+    assert_eq!(live(&mut e, "みぎのて", "右のて"), "右のて");
+    e.learning.as_mut().unwrap().record_after("右", "て", "手");
+    assert_eq!(live(&mut e, "みぎのて", "右のて"), "右の手");
+}
+
+#[test]
+fn the_latest_pick_leads_an_older_one_whatever_the_model_knows_of_them() {
+    // ｼﾞｮｳｺﾞ was picked, and then the kana. The kana is the latest word
+    // on じょうご, though the model has more to say for the other.
+    let words = [
+        ("じょうご", NOUN, 4500, "上戸"),
+        ("じょうご", NOUN, 4700, "じょうご"),
+    ];
+    let mut e = engine(&words);
+    e.learning
+        .as_mut()
+        .unwrap()
+        .record_chosen("じょうご", "ｼﾞｮｳｺﾞ");
+    e.learning
+        .as_mut()
+        .unwrap()
+        .record_chosen("じょうご", "じょうご");
+    score(
+        &mut e,
+        "",
+        "じょうご",
+        &[("上戸", -0.8), ("じょうご", -2.6), ("ｼﾞｮｳｺﾞ", -9.0)],
+    );
+    assert_eq!(live(&mut e, "じょうご", "上戸"), "じょうご");
+}
+
+#[test]
+fn a_symbol_picked_for_a_reading_is_a_word() {
+    // ♥ for はーと, picked from the list: remembered, and shown the next
+    // time — alone and in a sentence.
+    let words = [
+        ("はーと", NOUN, 2500, "ハート"),
+        ("だいすき", NOUN, 2000, "大好き"),
+    ];
+    let mut e = engine(&words);
+    let lattice = e.lattice("はーと").unwrap();
+    let edge = crate::core::engine::lattice::Edge::Closed;
+    let shown = lattice.price("ハート", edge, edge).unwrap();
+    let chosen = lattice.price("♥", edge, edge).unwrap();
+    e.learn_difference(&lattice, &shown, &chosen, "");
+    assert_eq!(e.learning.as_ref().unwrap().chosen("はーと"), ["♥"]);
+    score(&mut e, "", "はーと", &[("ハート", -0.1), ("♥", -7.0)]);
+    assert_eq!(live(&mut e, "はーと", "ハート"), "♥");
+    score(
+        &mut e,
+        "",
+        "だいすきはーと",
+        &[("大好きハート", -0.1), ("大好き♥", -9.0)],
+    );
+    assert_eq!(live(&mut e, "だいすきはーと", "大好きハート"), "大好き♥");
+}
+
+#[test]
+fn a_word_of_what_the_user_writes_about_is_an_everyday_word() {
+    // 漏瑚 (a name of a story) leads the rare 上戸; 由基 does not lead 雪.
+    let words = [("じょうご", NOUN, 6500, "上戸"), ("ゆき", NOUN, 2500, "雪")];
+    let mut e = engine(&words);
+    let topic = dict_from_json(
+        r#"[{"reading":"じょうご","candidates":[{"surface":"漏瑚","score":1.0}]},
+            {"reading":"ゆき","candidates":[{"surface":"由基","score":1.0}]}]"#,
+    );
+    e.dicts.user = Some(topic.clone());
+    // In any user dictionary the model's answer leads ...
+    score(&mut e, "", "じょうご", &[("上戸", -0.8), ("漏瑚", -15.0)]);
+    assert_eq!(live(&mut e, "じょうご", "上戸"), "上戸");
+    // ... in the dictionary of what they write about, the name does,
+    // where the other word is a rare one.
+    e.dicts.topic = Some(topic);
+    assert_eq!(live(&mut e, "じょうご", "上戸"), "漏瑚");
+    score(&mut e, "", "ゆき", &[("雪", -0.3), ("由基", -15.0)]);
+    let list = ranked(&mut e, "", "ゆき", "雪", Purpose::Space);
+    assert_eq!(list[0], "雪");
+    assert!(list.contains(&"由基".to_string()), "{list:?}");
+}
+
+#[test]
+fn a_noun_written_a_moment_ago_is_the_one_meant_again() {
+    let words = [
+        ("こうえん", NOUN, 2000, "公園"),
+        ("こうえん", NOUN, 2600, "講演"),
+        ("を", PARTICLE, 0, "を"),
+        ("きく", VERB, 1500, "聴く"),
+    ];
+    let mut e = engine(&words);
+    score(&mut e, "", "こうえん", &[("公園", -0.4), ("講演", -1.6)]);
+    assert_eq!(live(&mut e, "こうえん", "公園"), "公園");
+    // 講演を聴く was committed as live conversion showed it.
+    e.remember_recent("こうえんをきく", "講演を聴く");
+    assert_eq!(live(&mut e, "こうえん", "公園"), "講演");
+    // A pick says more.
+    e.learn_word("こうえん", "公園", "", None, false);
+    assert_eq!(live(&mut e, "こうえん", "公園"), "公園");
+}
+
+#[test]
+fn a_pick_against_another_cut_is_remembered_for_that_place() {
+    // おまえなにしに: the model and the lattice read お前・な・西・に. The
+    // user picked お前・何・し・に; after お前, なに is 何 from then on.
+    let words = [
+        ("おまえ", NOUN, 2000, "お前"),
+        ("な", AUX, 0, "な"),
+        ("にし", NOUN, 2200, "西"),
+        ("に", PARTICLE, 0, "に"),
+        ("なに", NOUN, 1100, "何"),
+        ("し", VERB, 500, "し"),
+    ];
+    let mut e = engine(&words);
+    let scores = [("お前な西に", -1.0), ("お前何しに", -4.5)];
+    score(&mut e, "", "おまえなにしに", &scores);
+    assert_eq!(live(&mut e, "おまえなにしに", "お前な西に"), "お前な西に");
+    let lattice = e.lattice("おまえなにしに").unwrap();
+    let edge = crate::core::engine::lattice::Edge::Closed;
+    let shown = lattice.price("お前な西に", edge, edge).unwrap();
+    let chosen = lattice.price("お前何しに", edge, edge).unwrap();
+    e.learn_difference(&lattice, &shown, &chosen, "");
+    assert_eq!(
+        e.learning
+            .as_ref()
+            .unwrap()
+            .recut("お前", "なに")
+            .as_deref(),
+        Some("何")
+    );
+    assert_eq!(live(&mut e, "おまえなにしに", "お前な西に"), "お前何しに");
+}
+
+#[test]
+fn kana_picked_over_a_verb_once_is_one_more_spelling_and_twice_a_habit() {
+    let words = [
+        ("いっ", VERB, 1500, "行っ"),
+        ("いっ", VERB, 1800, "いっ"),
+        ("いく", VERB, 1500, "行く"),
+        ("いく", VERB, 1800, "いく"),
+    ];
+    let mut e = engine(&words);
+    let weight = |e: &InputMethodEngine, reading: &str, surface: &str| {
+        e.lattice(reading)
+            .unwrap()
+            .words_at(0)
+            .iter()
+            .find(|n| n.surface == surface)
+            .map(|n| n.learned)
+    };
+    // いっ picked over 行っ once: the kana is a way they write いっ; 行っ
+    // and 行く are not turned down.
+    e.learn_word("いっ", "いっ", "", Some("行っ"), false);
+    assert_eq!(e.learning.as_ref().unwrap().stem("い", "行"), Some(false));
+    assert_eq!(weight(&e, "いっ", "いっ"), Some(1.0));
+    assert_eq!(weight(&e, "いっ", "行っ"), Some(0.0));
+    assert_eq!(weight(&e, "いく", "行く"), Some(0.0));
+    // Twice: that is how they write the verb.
+    e.learn_word("いっ", "いっ", "", Some("行っ"), false);
+    assert_eq!(weight(&e, "いっ", "行っ"), Some(-1.0));
+    assert_eq!(weight(&e, "いく", "行く"), Some(-1.0));
+}
+
+#[test]
+fn kana_picked_over_a_verb_is_not_kana_wanted_for_a_noun() {
+    // かれ picked over 枯れ turns the verb's stem down. かれ, the pronoun,
+    // is not "wanted in kana" for that.
+    let words = [
+        ("かれ", VERB, 2500, "枯れ"),
+        ("かれ", VERB, 2600, "かれ"),
+        ("かれ", NOUN, 1200, "彼"),
+        ("かれ", NOUN, 2900, "かれ"),
+    ];
+    let mut e = engine(&words);
+    e.learn_word("かれ", "かれ", "", Some("枯れ"), false);
+    assert_eq!(e.learning.as_ref().unwrap().stem("か", "枯"), Some(false));
+    let lattice = e.lattice("かれ").unwrap();
+    let kind = |n: &&crate::core::engine::lattice::Node| lattice.kind(n);
+    let kana: Vec<(u8, f32)> = lattice
+        .words_at(0)
+        .iter()
+        .filter(|n| n.surface == "かれ")
+        .map(|n| (kind(&n), n.learned))
+        .collect();
+    assert!(
+        kana.contains(&(5, 1.0)),
+        "the verb's kana is wanted: {kana:?}"
+    );
+    assert!(kana.contains(&(0, 0.0)), "the noun's is not: {kana:?}");
+}
+
+#[test]
+fn one_kana_alone_is_left_as_typed_while_typing() {
+    let mut e = engine(&[("な", NOUN, 4300, "名"), ("な", PARTICLE, 100, "な")]);
+    score(&mut e, "", "な", &[("な", -0.6), ("名", -1.2)]);
+    assert_eq!(e.live_ranked("な", "", "名").as_deref(), Some("な"));
+    // (Space converts it.)
+    assert!(ranked(&mut e, "", "な", "名", Purpose::Space).contains(&"名".to_string()));
+}
diff --git a/karukan-im/core/src/core/engine/tests/rewriter.rs b/karukan-im/core/src/core/engine/tests/rewriter.rs
index c63cd13..8ba85d0 100644
--- a/karukan-im/core/src/core/engine/tests/rewriter.rs
+++ b/karukan-im/core/src/core/engine/tests/rewriter.rs
@@ -33,7 +33,7 @@ fn conversion_texts(reading: &str) -> Vec<String> {
 }
 
 /// Build a one-entry user dictionary and load it.
-fn user_dict_with(reading: &str, surface: &str) -> Dictionary {
+fn user_dict_with(reading: &str, surface: &str) -> std::sync::Arc<Dictionary> {
     dict_from_json(&format!(
         r#"[{{"reading":"{reading}","candidates":[{{"surface":"{surface}","score":1.0}}]}}]"#
     ))
@@ -126,7 +126,7 @@ fn rewriter_does_not_expand_dictionary_candidates() {
     // (wrongly) fed dictionary candidates, those three variants would
     // appear even though the user typed only hiragana.
     let mut engine = composing_engine("てすと");
-    engine.dicts.user = Some(std::sync::Arc::new(user_dict_with("てすと", ",")));
+    engine.dicts.user = Some(user_dict_with("てすと", ","));
 
     let texts: Vec<String> = engine
         .build_conversion_candidates("てすと", "てすと", "", 9, LearningLookup::Use)
diff --git a/karukan-im/core/src/core/engine/tests/shared_dicts.rs b/karukan-im/core/src/core/engine/tests/shared_dicts.rs
new file mode 100644
index 0000000..bd64610
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/shared_dicts.rs
@@ -0,0 +1,75 @@
+//! Engines in one process share the loaded system dictionary.
+
+use std::sync::{Arc, Mutex, MutexGuard};
+
+use super::*;
+
+/// The dictionary cache is process-wide and these tests run in parallel:
+/// without this lock one test's load evicts the other's cached copy.
+static CACHE_TESTS: Mutex<()> = Mutex::new(());
+
+fn serial() -> MutexGuard<'static, ()> {
+    CACHE_TESTS
+        .lock()
+        .unwrap_or_else(|poisoned| poisoned.into_inner())
+}
+
+fn write_dict(dir: &std::path::Path, name: &str, json: &str) -> std::path::PathBuf {
+    let dict = dict_from_json(json);
+    let path = dir.join(name);
+    dict.save(&path).unwrap();
+    path
+}
+
+#[test]
+fn test_engines_share_one_system_dictionary() {
+    let _serial = serial();
+    let dir = tempfile::tempdir().unwrap();
+    let path = write_dict(
+        dir.path(),
+        "dict.bin",
+        r#"[{"reading":"あい","candidates":[{"surface":"愛","score":1.0}]}]"#,
+    );
+    let path = path.to_str().unwrap();
+
+    let mut first = InputMethodEngine::new();
+    first.init_system_dictionary(Some(path));
+    let mut second = InputMethodEngine::new();
+    second.init_system_dictionary(Some(path));
+
+    let a = first.dicts.system.as_ref().expect("loaded");
+    let b = second.dicts.system.as_ref().expect("loaded");
+    assert!(
+        Arc::ptr_eq(a, b),
+        "the second engine must reuse the first copy"
+    );
+}
+
+#[test]
+fn test_rebuilt_dictionary_is_reloaded() {
+    let _serial = serial();
+    let dir = tempfile::tempdir().unwrap();
+    let path = write_dict(
+        dir.path(),
+        "dict.bin",
+        r#"[{"reading":"あい","candidates":[{"surface":"愛","score":1.0}]}]"#,
+    );
+    let path_str = path.to_str().unwrap().to_string();
+
+    let mut first = InputMethodEngine::new();
+    first.init_system_dictionary(Some(&path_str));
+
+    // Rebuild the file with different content (and so a different size).
+    write_dict(
+        dir.path(),
+        "dict.bin",
+        r#"[{"reading":"あい","candidates":[{"surface":"愛","score":1.0},{"surface":"藍","score":2.0}]},
+            {"reading":"うえ","candidates":[{"surface":"上","score":1.0}]}]"#,
+    );
+    let mut second = InputMethodEngine::new();
+    second.init_system_dictionary(Some(&path_str));
+
+    let fresh = second.dicts.system.as_ref().expect("loaded");
+    assert!(!Arc::ptr_eq(first.dicts.system.as_ref().unwrap(), fresh));
+    assert!(fresh.exact_match_search("うえ").is_some());
+}
diff --git a/karukan-im/core/src/core/engine/tests/source_filter.rs b/karukan-im/core/src/core/engine/tests/source_filter.rs
index a9ba927..a0cb975 100644
--- a/karukan-im/core/src/core/engine/tests/source_filter.rs
+++ b/karukan-im/core/src/core/engine/tests/source_filter.rs
@@ -279,12 +279,12 @@ fn test_dictionary_view_prefix_matches_from_one_char() {
     // The dictionary views are full browsers: predictive matches kick in
     // from the very first char, unlike the mixed list's 2-char guard.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
         {"reading":"あ","candidates":[{"surface":"亜","score":1.0}]},
         {"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}
     ]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press_key(Keysym::SPACE));
@@ -309,12 +309,12 @@ fn test_typing_narrows_within_the_filtered_view() {
     // fzf-style: typing while a source view is active keeps the view and
     // narrows it with the grown reading.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
         {"reading":"あ","candidates":[{"surface":"亜","score":1.0}]},
         {"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}
     ]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press_key(Keysym::SPACE));
@@ -341,12 +341,12 @@ fn test_backspace_widens_within_the_filtered_view() {
     // The mirror of typing-refine: Backspace shrinks the reading and the
     // view re-expands; emptying the buffer exits cleanly.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
         {"reading":"あ","candidates":[{"surface":"亜","score":1.0}]},
         {"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}
     ]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -371,12 +371,12 @@ fn test_ctrl_h_widens_within_the_filtered_view() {
     // Ctrl+H follows the same filtered-view branch as Backspace, not the
     // plain cancel: the view stays open and the reading shrinks.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
         {"reading":"あ","candidates":[{"surface":"亜","score":1.0}]},
         {"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}
     ]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -767,12 +767,12 @@ fn test_dictionary_view_merges_both_dictionaries_user_first() {
     let mut engine = InputMethodEngine::new();
     // Deterministic model result (a cache hit stands in for the model).
     seed_model_cache(&mut engine, "アイ", "", &["合い"]);
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0}]}]"#,
-    )));
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    ));
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading":"あい","candidates":[{"surface":"藍","score":1.0},{"surface":"愛","score":2.0}]}]"#,
-    )));
+    ));
 
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -1138,10 +1138,10 @@ fn test_conversion_aux_counter_uses_the_beam_budget() {
 }
 
 #[test]
-fn test_verbose_toggle_keeps_what_conversion_needs() {
-    // Ctrl+Shift+V only adds or removes the debug details. What the user
+fn test_verbose_keeps_what_conversion_needs() {
+    // `[display] verbose` only adds the debug details. What the user
     // needs to convert — the state, the reading, the candidate's source —
-    // stays either way.
+    // is there either way.
     let mut engine = engine_with_learned("あい", "愛");
     engine.process_key(&press('a'));
     engine.process_key(&press('i'));
@@ -1151,9 +1151,9 @@ fn test_verbose_toggle_keeps_what_conversion_needs() {
     assert!(quiet.contains("📝"), "candidate source: {quiet}");
     assert!(!quiet.contains("推論"), "timing is a detail: {quiet}");
 
-    // The toggle re-renders the line being looked at, so the details show
-    // now rather than on the next keystroke.
-    let loud = last_aux_text(&engine.process_key(&press_ctrl_shift(Keysym::KEY_V))).expect("aux");
+    engine.process_key(&press_key(Keysym::ESCAPE));
+    engine.config.verbose = true;
+    let loud = last_aux_text(&engine.process_key(&press_key(Keysym::SPACE))).expect("aux");
     assert!(loud.contains("[変換]"), "state: {loud}");
     assert!(loud.contains("あい"), "reading: {loud}");
     assert!(loud.contains("📝"), "candidate source: {loud}");
@@ -1187,12 +1187,12 @@ fn test_filtered_view_aux_shows_what_is_being_typed() {
     // selected candidate's own reading, which for a predictive entry runs
     // past what was typed and left no sign of the actual input.
     let mut engine = InputMethodEngine::new();
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.user = Some(dict_from_json(
         r#"[
         {"reading":"わせだ","candidates":[{"surface":"早稲田","score":1.0}]},
         {"reading":"わせだだいがく","candidates":[{"surface":"早稲田大学","score":1.0}]}
     ]"#,
-    )));
+    ));
     for c in ['w', 'a', 's', 'e', 'd', 'a'] {
         engine.process_key(&press(c));
     }
diff --git a/karukan-im/core/src/core/engine/tests/user_dict_order.rs b/karukan-im/core/src/core/engine/tests/user_dict_order.rs
new file mode 100644
index 0000000..4caff15
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/user_dict_order.rs
@@ -0,0 +1,78 @@
+//! Where user-dictionary candidates land in the Space conversion list:
+//! exact matches lead, predictive completions follow the model.
+
+use super::*;
+
+fn engine_with_user_dict(json: &str) -> InputMethodEngine {
+    let mut engine = InputMethodEngine::new();
+    engine.converters.kanji = None;
+    engine.dicts.user = Some(dict_from_json(json));
+    engine
+}
+
+fn type_and_convert(engine: &mut InputMethodEngine, romaji: &str) {
+    for ch in romaji.chars() {
+        engine.process_key(&press(ch));
+    }
+    engine.process_key(&press_key(Keysym::SPACE));
+    assert!(matches!(engine.state(), InputState::Conversion { .. }));
+}
+
+fn texts(engine: &InputMethodEngine) -> Vec<String> {
+    engine
+        .candidates()
+        .unwrap()
+        .candidates()
+        .iter()
+        .map(|c| c.text.clone())
+        .collect()
+}
+
+#[test]
+fn test_predictive_user_dict_follows_the_model() {
+    // さと + Space must not select the completion 悟 (さとる) over the
+    // model's answer for さと itself.
+    let mut engine = engine_with_user_dict(
+        r#"[{"reading":"さとる","candidates":[{"surface":"悟","score":0.0}]}]"#,
+    );
+    seed_model_cache(&mut engine, "サト", "", &["里"]);
+    type_and_convert(&mut engine, "sato");
+
+    assert_eq!(engine.candidates().unwrap().selected_text(), Some("里"));
+    let list = texts(&engine);
+    let model_at = list.iter().position(|t| t == "里").unwrap();
+    let predictive_at = list
+        .iter()
+        .position(|t| t == "悟")
+        .expect("the completion stays in the list");
+    assert!(model_at < predictive_at, "list: {list:?}");
+}
+
+#[test]
+fn test_exact_user_dict_match_still_leads() {
+    let mut engine = engine_with_user_dict(
+        r#"[{"reading":"さと","candidates":[{"surface":"郷","score":0.0}]}]"#,
+    );
+    seed_model_cache(&mut engine, "サト", "", &["里"]);
+    type_and_convert(&mut engine, "sato");
+
+    assert_eq!(engine.candidates().unwrap().selected_text(), Some("郷"));
+}
+
+#[test]
+fn test_exact_system_matches_precede_predictive_user_entries() {
+    // ほし + Space: the system dictionary's exact 星 must not be pushed down
+    // by user-dictionary completions such as ほしの → 星野.
+    let mut engine = engine_with_user_dict(
+        r#"[{"reading":"ほしの","candidates":[{"surface":"星野","score":0.0}]}]"#,
+    );
+    engine.dicts.system = Some(dict_from_json(
+        r#"[{"reading":"ほし","candidates":[{"surface":"星","score":1.0}]}]"#,
+    ));
+    type_and_convert(&mut engine, "hosi");
+
+    let list = texts(&engine);
+    let exact_at = list.iter().position(|t| t == "星").expect("exact match");
+    let predictive_at = list.iter().position(|t| t == "星野").expect("completion");
+    assert!(exact_at < predictive_at, "list: {list:?}");
+}
diff --git a/karukan-im/core/src/core/engine/tests/width.rs b/karukan-im/core/src/core/engine/tests/width.rs
index 55c3301..4e020ce 100644
--- a/karukan-im/core/src/core/engine/tests/width.rs
+++ b/karukan-im/core/src/core/engine/tests/width.rs
@@ -210,12 +210,12 @@ fn dictionary_surfaces_keep_the_width_they_were_written_at() {
         ..WidthRules::default()
     });
     engine.converters.kanji = None;
-    engine.dicts.system = Some(std::sync::Arc::new(dict_from_json(
+    engine.dicts.system = Some(dict_from_json(
         r#"[{"reading":"かぶ","candidates":[{"surface":"Yahoo!","score":1.0}]}]"#,
-    )));
-    engine.dicts.user = Some(std::sync::Arc::new(dict_from_json(
+    ));
+    engine.dicts.user = Some(dict_from_json(
         r#"[{"reading":"かぶ","candidates":[{"surface":"１２３号","score":1.0}]}]"#,
-    )));
+    ));
 
     type_keys(&mut engine, "kabu");
     let result = engine.process_key(&press_key(Keysym::SPACE));
diff --git a/karukan-im/core/src/core/engine/tests/word_swap.rs b/karukan-im/core/src/core/engine/tests/word_swap.rs
new file mode 100644
index 0000000..57e5588
--- /dev/null
+++ b/karukan-im/core/src/core/engine/tests/word_swap.rs
@@ -0,0 +1,61 @@
+//! Word-swap candidates: one word of the model's sentence replaced by its
+//! other dictionary spellings.
+
+use super::super::swap::word_swaps;
+use super::*;
+
+fn dict() -> std::sync::Arc<Dictionary> {
+    dict_from_json(
+        r#"[
+            {"reading":"たび","candidates":[{"surface":"旅","score":1.0},{"surface":"度","score":2.0},{"surface":"足袋","score":3.0}]},
+            {"reading":"でき","candidates":[{"surface":"出来","score":1.0}]},
+            {"reading":"に","candidates":[{"surface":"二","score":1.0}]}
+        ]"#,
+    )
+}
+
+#[test]
+fn swaps_the_word_before_the_shared_kana_tail() {
+    let d = dict();
+    let out = word_swaps(&[&d], "なになにのたびに", "何々の旅に", false);
+    assert_eq!(
+        out[..2],
+        ["何々の度に".to_string(), "何々の足袋に".to_string()]
+    );
+}
+
+#[test]
+fn spells_a_kana_word_with_the_dictionary() {
+    let d = dict();
+    let out = word_swaps(&[&d], "できていない", "できていない", false);
+    assert_eq!(out.first().map(String::as_str), Some("出来ていない"));
+}
+
+#[test]
+fn leaves_one_char_readings_alone() {
+    let d = dict();
+    let out = word_swaps(&[&d], "なになにのたびに", "何々の旅に", false);
+    assert!(!out.iter().any(|c| c.contains('二')), "{out:?}");
+}
+
+#[test]
+fn nothing_when_the_sentence_does_not_spell_the_word() {
+    let d = dict();
+    assert!(word_swaps(&[&d], "たびに", "TABIに", false).is_empty());
+    assert!(word_swaps(&[], "たびに", "旅に", false).is_empty());
+}
+
+#[test]
+fn skips_glosses_and_repeated_names() {
+    let d = dict_from_json(
+        r#"[
+            {"reading":"しろこ","candidates":[{"surface":"シロコ","score":1.0},{"surface":"砂狼シロコ","score":2.0},{"surface":"白子","score":3.0}]},
+            {"reading":"えんたく","candidates":[{"surface":"円卓","score":1.0},{"surface":"円卓（円卓）","score":2.0},{"surface":"円タク","score":3.0}]}
+        ]"#,
+    );
+    let out = word_swaps(&[&d], "すなおおかみしろこ", "砂狼シロコ", false);
+    assert!(out.contains(&"砂狼白子".to_string()), "{out:?}");
+    assert!(!out.iter().any(|c| c.contains("砂狼砂狼")), "{out:?}");
+    let out = word_swaps(&[&d], "えんたく", "円卓", false);
+    assert_eq!(out, ["円タク".to_string()]);
+}
diff --git a/karukan-im/core/src/core/engine/types.rs b/karukan-im/core/src/core/engine/types.rs
index 69eef2a..646bb3a 100644
--- a/karukan-im/core/src/core/engine/types.rs
+++ b/karukan-im/core/src/core/engine/types.rs
@@ -109,10 +109,28 @@ pub struct EngineConfig {
     pub timeout_ms: u64,
     /// Conversion strategy mode (adaptive, light, main)
     pub strategy: StrategyMode,
-    /// Show the detailed aux line (Ctrl+Shift+V toggles it).
+    /// Show the detailed aux line.
     pub verbose: bool,
     /// Whether live conversion is enabled at engine startup
     pub live_conversion: bool,
+    /// Whether a printable keystroke during an unfiltered conversion commits
+    /// the selection and starts the next composition (MS-IME / mozc style)
+    /// instead of refining the reading in place
+    pub commit_on_input: bool,
+    /// Offer candidates whose reading extends the typed one (predictive
+    /// dictionary/learning completions); `false` keeps exact readings only
+    pub prediction: bool,
+    /// Offer Latin-only dictionary surfaces for a reading typed in kana
+    pub alphabet_candidates: bool,
+    /// Margin (nats) within which a conversion with more kanji leads; 0 = off
+    pub kanji_preference: f32,
+    /// Weight of the collocation data when telling namesakes apart; 0 = off
+    pub collocation: f32,
+    /// Weight of dictionary word frequency for a single-word reading; 0 = off
+    pub word_prior: f32,
+    /// Put the user's own chosen words (from the learning record) in
+    /// front of the left context, after `persona`.
+    pub auto_persona: bool,
     /// When the candidate window (aux line included) opens
     pub candidate_window: CandidateWindow,
     /// Which symbol the `,` `.` `/` `[` `]` keys type
@@ -152,6 +170,13 @@ impl EngineConfig {
             strategy: settings.conversion.strategy,
             verbose: settings.display.verbose,
             live_conversion: settings.conversion.live_conversion,
+            commit_on_input: settings.conversion.commit_on_input,
+            prediction: settings.conversion.prediction,
+            alphabet_candidates: settings.conversion.alphabet_candidates,
+            kanji_preference: settings.conversion.kanji_preference,
+            collocation: settings.conversion.collocation,
+            word_prior: settings.conversion.word_prior,
+            auto_persona: settings.conversion.auto_persona,
             candidate_window: settings.display.candidate_window,
             symbol: settings.symbol.style(),
             width: settings.width,
@@ -180,6 +205,17 @@ impl Default for EngineConfig {
             strategy: StrategyMode::default(),
             verbose: false,
             live_conversion: false,
+            // The engine default keeps the refine-in-place behaviour; the
+            // shipped config.toml default (default.toml) turns it on.
+            commit_on_input: false,
+            // Engine defaults keep upstream's behaviour; the shipped
+            // default.toml turns both off.
+            prediction: true,
+            alphabet_candidates: true,
+            kanji_preference: 0.0,
+            collocation: DEFAULT_COLLOCATION,
+            word_prior: 0.0,
+            auto_persona: false,
             candidate_window: CandidateWindow::default(),
             symbol: SymbolStyle::default(),
             width: WidthRules::default(),
@@ -318,16 +354,43 @@ impl LiveConversion {
     }
 }
 
-/// Dictionary store: system, user, and future cache dictionaries
+/// What a nat of the collocation data's affinity counts for next to the
+/// model's score (see `colloc`), unless the settings say otherwise. More
+/// than 1: where the model puts the wrong one of two words read alike
+/// first, it does so by 3 to 5 nats, and the lattice adds its 1 to 3 for
+/// the commoner word; what the words around say is seldom more than 2 to
+/// 4 nats apart. 3 is what put most of 254 test sentences right (247,
+/// from 234 without the data; 244 at 2, 249 at 4) and as many of 254
+/// others it was not chosen on as 4 does (252, from 241; 251 at 2), with
+/// none of 529 sentences of other kinds wrong that were right before.
+pub const DEFAULT_COLLOCATION: f32 = 3.0;
+
+/// Dictionary store: system, user, and future cache dictionaries.
 ///
-/// `Arc` allows the (expensive-to-load) merged user dictionary to be shared
-/// across per-context engine instances via a process-global cache.
+/// Both are shared (`Arc`): fcitx5 runs one engine per input context, and
+/// `init.rs` hands every engine in the process the same loaded copy.
 #[derive(Default)]
 pub(in crate::core) struct Dictionaries {
     /// System dictionary for yada double-array trie lookup
     pub system: Option<std::sync::Arc<Dictionary>>,
     /// User dictionary (merged from user_dict_paths)
     pub user: Option<std::sync::Arc<Dictionary>>,
+    /// The part of the user dictionaries that is the user's own: the
+    /// words they registered by hand (`[conversion] own_dictionary`).
+    /// They are in `user` as well.
+    pub own: Option<std::sync::Arc<Dictionary>>,
+    /// The part of the user dictionaries that holds the words of what
+    /// the user writes about (`[conversion] topic_dictionary`). They are
+    /// in `user` as well.
+    pub topic: Option<std::sync::Arc<Dictionary>>,
+    /// Word lattice data (`lattice.bin`): words with parts of speech and
+    /// connection costs. Without it the engine converts as it did before
+    /// there was one (see `lattice`).
+    pub lattice: Option<std::sync::Arc<karukan_engine::LatticeData>>,
+    /// Collocation data (`colloc.bin`): which words stand near which in
+    /// real text, for telling words that are read alike apart (see
+    /// `rank`). Only used with the lattice.
+    pub colloc: Option<std::sync::Arc<karukan_engine::CollocData>>,
 }
 
 /// Conversion model dispatch strategy based on input length
diff --git a/karukan-im/core/src/core/keycode.rs b/karukan-im/core/src/core/keycode.rs
index c8e8c17..4da5cfb 100644
--- a/karukan-im/core/src/core/keycode.rs
+++ b/karukan-im/core/src/core/keycode.rs
@@ -45,6 +45,8 @@ impl Keysym {
     /// same value). Delivered by fcitx5 for the key right of Space on JIS
     /// keyboards.
     pub const HENKAN: Keysym = Keysym(0xff23);
+    /// 無変換 key (XK_Muhenkan), left of Space on JIS keyboards.
+    pub const MUHENKAN: Keysym = Keysym(0xff22);
 
     // Space
     pub const SPACE: Keysym = Keysym(0x0020);
diff --git a/karukan-im/core/src/server/mod.rs b/karukan-im/core/src/server/mod.rs
index e52f01e..9ec7357 100644
--- a/karukan-im/core/src/server/mod.rs
+++ b/karukan-im/core/src/server/mod.rs
@@ -117,6 +117,14 @@ impl ImServer {
                     .set_surrounding_text_at(&params.text, params.cursor_pos);
                 Ok(json!({}))
             }
+            // For the test tools: see `InputMethodEngine::inspect`.
+            "inspect" => {
+                let text = |key: &str| params.get(key).and_then(Value::as_str).unwrap_or("");
+                let count = params.get("count").and_then(Value::as_u64).unwrap_or(1) as usize;
+                Ok(self
+                    .engine
+                    .inspect(text("what"), text("reading"), text("text"), count))
+            }
             "save_learning" => {
                 self.engine.save_learning();
                 Ok(json!({}))
diff --git a/karukan-im/fcitx5/fcitx5-addon/src/karukan.cpp b/karukan-im/fcitx5/fcitx5-addon/src/karukan.cpp
index 70b88e6..bb3a690 100644
--- a/karukan-im/fcitx5/fcitx5-addon/src/karukan.cpp
+++ b/karukan-im/fcitx5/fcitx5-addon/src/karukan.cpp
@@ -203,7 +203,26 @@ void KarukanState::updateUI() {
 
         Text preedit;
         if (preeditText && preeditLen > 0) {
-            preedit.append(std::string(preeditText, preeditLen), TextFormatFlag::Underline);
+            // A conversion taken apart into phrases singles out the focused
+            // phrase: it is drawn highlighted, the rest underlined.
+            uint32_t highlightStart = karukan_engine_get_preedit_highlight_start(rustEngine_);
+            uint32_t highlightEnd = karukan_engine_get_preedit_highlight_end(rustEngine_);
+            if (highlightStart < highlightEnd && highlightEnd <= preeditLen) {
+                if (highlightStart > 0) {
+                    preedit.append(std::string(preeditText, highlightStart),
+                                   TextFormatFlag::Underline);
+                }
+                preedit.append(
+                    std::string(preeditText + highlightStart, highlightEnd - highlightStart),
+                    TextFormatFlag::HighLight);
+                if (highlightEnd < preeditLen) {
+                    preedit.append(
+                        std::string(preeditText + highlightEnd, preeditLen - highlightEnd),
+                        TextFormatFlag::Underline);
+                }
+            } else {
+                preedit.append(std::string(preeditText, preeditLen), TextFormatFlag::Underline);
+            }
             preedit.setCursor(static_cast<int>(preeditCaret));
         }
 
diff --git a/karukan-im/fcitx5/include/karukan.h b/karukan-im/fcitx5/include/karukan.h
index fd8c6e6..2621cf6 100644
--- a/karukan-im/fcitx5/include/karukan.h
+++ b/karukan-im/fcitx5/include/karukan.h
@@ -104,6 +104,14 @@ uint32_t karukan_engine_get_preedit_len(const KarukanEngine* engine);
  */
 uint32_t karukan_engine_get_preedit_caret(const KarukanEngine* engine);
 
+/*
+ * Get the highlighted part of the preedit as a byte range [start, end):
+ * the focused phrase of a conversion taken apart into phrases. Both are 0
+ * when nothing is singled out.
+ */
+uint32_t karukan_engine_get_preedit_highlight_start(const KarukanEngine* engine);
+uint32_t karukan_engine_get_preedit_highlight_end(const KarukanEngine* engine);
+
 /* --- Commit text --- */
 
 /*
diff --git a/karukan-im/fcitx5/src/ffi/mod.rs b/karukan-im/fcitx5/src/ffi/mod.rs
index 63fd4b6..6f33a3e 100644
--- a/karukan-im/fcitx5/src/ffi/mod.rs
+++ b/karukan-im/fcitx5/src/ffi/mod.rs
@@ -66,6 +66,9 @@ fn init_logging() {
 struct PreeditCache {
     text: CString,
     caret_bytes: u32,
+    /// The focused phrase of a conversion taken apart into phrases, as a
+    /// byte range of `text`; `(0, 0)` when nothing is singled out.
+    highlight_bytes: (u32, u32),
     dirty: bool,
 }
 
@@ -155,6 +158,26 @@ impl KarukanEngine {
                         .map(|(i, _)| i)
                         .unwrap_or(preedit.text().len());
                     self.preedit.caret_bytes = caret_bytes as u32;
+                    // A highlight over part of the text is the focused
+                    // phrase. One over all of it is the plain conversion,
+                    // which is drawn as it always was.
+                    let chars = preedit.text().chars().count();
+                    let byte_at = |at: usize| {
+                        preedit
+                            .text()
+                            .char_indices()
+                            .nth(at)
+                            .map_or(preedit.text().len(), |(i, _)| i) as u32
+                    };
+                    self.preedit.highlight_bytes = preedit
+                        .attributes()
+                        .iter()
+                        .find(|a| {
+                            a.attr_type == karukan_im::core::preedit::AttributeType::Highlight
+                                && a.start < a.end
+                                && (a.start > 0 || a.end < chars)
+                        })
+                        .map_or((0, 0), |a| (byte_at(a.start), byte_at(a.end)));
                     self.preedit.text = CString::new(preedit.text()).unwrap_or_default();
                     self.preedit.dirty = true;
                 }
diff --git a/karukan-im/fcitx5/src/ffi/query.rs b/karukan-im/fcitx5/src/ffi/query.rs
index 850f074..a3e3d9d 100644
--- a/karukan-im/fcitx5/src/ffi/query.rs
+++ b/karukan-im/fcitx5/src/ffi/query.rs
@@ -34,6 +34,24 @@ pub extern "C" fn karukan_engine_get_preedit_caret(engine: *const KarukanEngine)
     engine.preedit.caret_bytes as c_uint
 }
 
+/// Get the start of the highlighted part of the preedit in bytes: the
+/// focused phrase of a conversion taken apart into phrases. Start and end
+/// are both 0 when nothing is singled out.
+#[unsafe(no_mangle)]
+pub extern "C" fn karukan_engine_get_preedit_highlight_start(
+    engine: *const KarukanEngine,
+) -> c_uint {
+    let engine = ffi_ref!(engine, 0);
+    engine.preedit.highlight_bytes.0 as c_uint
+}
+
+/// Get the end (exclusive) of the highlighted part of the preedit in bytes.
+#[unsafe(no_mangle)]
+pub extern "C" fn karukan_engine_get_preedit_highlight_end(engine: *const KarukanEngine) -> c_uint {
+    let engine = ffi_ref!(engine, 0);
+    engine.preedit.highlight_bytes.1 as c_uint
+}
+
 /// Check if there's a commit pending
 #[unsafe(no_mangle)]
 pub extern "C" fn karukan_engine_has_commit(engine: *const KarukanEngine) -> c_int {
diff --git a/karukan-im/fcitx5/src/ffi/tests.rs b/karukan-im/fcitx5/src/ffi/tests.rs
index ef2ee9d..7077712 100644
--- a/karukan-im/fcitx5/src/ffi/tests.rs
+++ b/karukan-im/fcitx5/src/ffi/tests.rs
@@ -36,7 +36,7 @@ impl TestEngine {
         let ptr = karukan_engine_new();
         assert!(!ptr.is_null());
         // The context tests read the aux line, which only carries the
-        // debug details in verbose mode (Ctrl+Shift+V).
+        // debug details in verbose mode.
         karukan_engine_process_key(ptr, XKB_KEY_V, MOD_CTRL_SHIFT, 0);
         Self(ptr)
     }
-- 
2.43.0

PATCH_EOF
echo "$PATCH_SHA256  karukan-kz.patch" | sha256sum --check --quiet \
    || die "書き出したパッチが壊れています。スクリプトをもう一度ダウンロードしてください。"

cat > PKGBUILD <<'PKGBUILD_EOF'
# Local package built by karukan-kz-install.sh — not from the AUR.
# Upstream Karukan (togatoga/karukan) plus the karukan-kz patch:
#   - [conversion] commit_on_input: typing during a conversion commits it
#   - 無変換 switches the kana type (カタカナ → ﾊﾝｶｸ → ひらがな), like mozc / MS-IME
#   - exact dictionary matches rank before predictive completions, and
#     predictive user-dictionary entries no longer outrank the model
#   - every input context shares one loaded copy of the dictionaries
#   - larger dictionary load limits, for extended system dictionaries
#   - word swaps: dictionary spellings for one word inside the model's sentence
#   - learned completions of longer past readings rank after the model
#   - [conversion] prediction / alphabet_candidates: exact readings only, no
#     Latin-only candidates for kana (shipped default: both off)
#   - ＠ character lookups (＠こいし): the dictionary's list, no model output
#   - learning judged in context by the model's own log-probabilities, used in
#     live conversion and inside sentences; counters after a number (18さい → 18歳);
#     unchosen commits are no longer learned; word swaps ranked by the model
#   - beams and swaps the main model finds far-fetched are dropped, a word inside
#     a compound is never swapped (後輩 → 後ハイ), and a learned spelling replaces
#     a word the model left in hiragana (わたしは → 私は)
#   - learning keeps only what was picked from the candidates (marked in a fifth
#     column; the last pick leads); a kana-to-same-kana row of unknown origin no
#     longer outranks a real spelling, and unchosen commits are not recorded at all
#   - every word of the model's sentence gets its dictionary spellings, all are
#     scored by the model, and what it finds clearly more natural leads
#   - revision 8: word frequency (Mozc costs stored in the system dictionary)
#     steadies bare words (ぼく → 僕, わたし → 私) while function words and
#     こそあど words stay in kana; common kanji spellings and far commoner
#     homophones lead where the model allows (色んな単語, 変換精度が悪い); a kanji
#     compound is offered as every pair of its words; a dictionary word leads
#     over a compound the model made up (螺旋丸); an English answer gives way to
#     katakana (アップデート); a choice teaches the word, not only the phrase;
#     what was just committed is the left context when the editor reports none;
#     plain symbols come before pictographs (はーと → ♡ ♥ ❤); live conversion
#     follows the same rules; scoring runs on a unified KV cache
#   - revision 9: the reading is also cut into words at other places (a word
#     lattice over the dictionaries; くろきちょう: 黒き蝶 → 黒木町, 黒基調; a long
#     sentence phrase by phrase) and the model judges those cuts with the rest;
#     the user's own chosen words (the learning record) judge between the
#     model's first answers as a persona (auto_persona); kanji_preference and
#     the persona show in live conversion too; sentences being scored share
#     the tokens they begin with, and a long sentence gets fewer alternatives
#     ; conjugated forms (話せ, 書い) are looked up under a mark so that a
#     conjugated verb gets the other verbs of its reading (離せない, 描いた)
#   - revision 10: a real word lattice (lattice.bin: words with parts of speech
#     and connection costs, Mozc's open data) next to the model. Candidates are
#     the model's beams plus the lattice's cheapest sentences, ranked by the
#     model's score, the lattice's price and the learning record together, in
#     live conversion too; a conversion can be taken apart into phrases (文節)
#     with the arrow keys and each phrase given its own candidates and length;
#     learning is word by word, with what was picked after which word, an
#     inflecting word in all its forms, and one learning record shared by every
#     input field; scoring is one decode call on a persistent context
#   - revision 11: collocation data (colloc.bin: how often two words stand
#     near each other in real text) tells words that are read alike apart by
#     the words around them, in the sentence and in the text before the caret
#     (あついほん → 厚い本, 猫を|かう → 飼う)
# Based on the AUR karukan-git PKGBUILD by koh11235813.
pkgname=karukan-kz-git
pkgver=0
pkgrel=1
pkgdesc="Karukan Japanese IME (fcitx5) with the karukan-kz patch: commit on typing, 無変換 kana switching, shared dictionaries"
arch=('x86_64')
url="https://github.com/togatoga/karukan"
license=('MIT OR Apache-2.0')
options=('!lto')
depends=('fcitx5' 'openssl' 'oniguruma')
makedepends=('cmake' 'extra-cmake-modules' 'rust' 'libxkbcommon' 'patchelf' 'clang' 'git')
optdepends=('fcitx5-configtool: GUI configuration tool')
provides=('karukan' 'karukan-git')
conflicts=('karukan' 'karukan-git')
source=("karukan::git+https://github.com/togatoga/karukan.git"
        "karukan-kz.patch")
b2sums=('SKIP'
        '@PATCH_B2SUM@')

# The upstream commit this patch was written and tested against. When the
# patch no longer applies to the newest upstream, this commit is built.
_tested=bc3247c0549a07804a2961d44f6d75b55c416757

# Revision of the karukan-kz patch itself; it ends the package version
# (…kz13), so `pacman -Q karukan-kz-git` tells which patch is installed.
_kzrev=13

# Upstream layout, relative to the repository root
_crate="karukan-im/fcitx5"
_addondir="$_crate/fcitx5-addon"

prepare() {
    cd "$srcdir/karukan"
    if [[ ${KZ_FORCE_TESTED:-0} == 1 ]]; then
        git checkout -q "$_tested"
        git apply "$srcdir/karukan-kz.patch"
        msg2 "karukan-kz patch applied to the tested commit ${_tested:0:7} (requested)"
    elif git apply --3way "$srcdir/karukan-kz.patch"; then
        msg2 "karukan-kz patch applied to the newest upstream ($(git rev-parse --short HEAD))"
    else
        warning "the patch does not apply to the newest upstream; building the tested commit ${_tested:0:7}"
        git reset -q --hard
        git checkout -q "$_tested"
        git apply "$srcdir/karukan-kz.patch"
    fi
    rm -rf target
    cargo fetch --locked --target "$CARCH-unknown-linux-gnu"
}

pkgver() {
    cd "$srcdir/karukan"
    local desc cargo_ver=""
    if desc=$(git describe --long --abbrev=7 2>/dev/null); then
        printf '%s.kz%s' "$desc" "$_kzrev" | sed 's/^v//;s/\([^-]*-g\)/r\1/;s/-/./g'
    else
        [[ -f $_crate/Cargo.toml ]] &&
            cargo_ver=$(grep -m1 '^version' "$_crate/Cargo.toml" | cut -d'"' -f2)
        printf '%sr%s.g%s.kz%s' "${cargo_ver:+$cargo_ver.}" "$(git rev-list --count HEAD)" "$(git rev-parse --short=7 HEAD)" "$_kzrev"
    fi
}

build() {
    export LLAMA_BUILD_SHARED_LIBS=1
    export RUSTONIG_SYSTEM_LIBONIG=1
    export RUSTONIG_DYNAMIC_LIBONIG=1

    cd "$srcdir/karukan/$_addondir"
    cmake -B build -DCMAKE_INSTALL_PREFIX=/usr
    cmake --build build -j"$(nproc)"

    # The dictionary tool, built with the same flags so it reuses the
    # compiled dependencies (llama.cpp included) instead of rebuilding them.
    cd "$srcdir/karukan"
    cargo build --release --locked -p karukan-cli --bin karukan-dict
}

check() {
    cd "$srcdir/karukan"
    cargo test --release --locked -p karukan-im --lib -- core::engine::tests::commit_on_input \
        core::engine::tests::user_dict_order core::engine::tests::shared_dicts \
        core::engine::tests::word_swap \
        core::engine::tests::muhenkan \
        core::engine::tests::exact_only \
        core::engine::tests::prefer \
        core::engine::prefer::tests \
        core::engine::tests::lattice \
        core::engine::tests::rank \
        core::engine::tests::phrase \
        core::engine::tests::colloc \
        core::engine::tests::own \
        core::engine::tests::record \
        config::settings::tests::test_exact_only_defaults_and_override \
        core::engine::tests::learning::exact_learning_still_comes_first \
        core::engine::tests::learning::ctrl_delete_removes_prefix_matched_entry_by_full_reading \
        config::settings::tests::test_commit_on_input_default_and_override \
        --test-threads=1
    cargo test --release --locked -p karukan-engine --lib -- lattice:: learning:: colloc:: \
        --test-threads=1
}

package() {
    cd "$srcdir/karukan/$_addondir"
    DESTDIR="$pkgdir" cmake --install build
    local -A seen_libs=()
    local -a bundled_libs=()
    while IFS= read -r -d '' lib; do
        local base
        base="$(basename "$lib")"
        case "$base" in
            libllama*.so*|libggml*.so*)
                [[ -n ${seen_libs["$base"]+x} ]] && continue
                seen_libs["$base"]=1
                bundled_libs+=("$lib")
                ;;
        esac
    done < <(find "$srcdir/karukan/target/release/build" \
        -path '*/llama-cpp-sys-2-*/out/lib/lib*.so*' \
        \( -type f -o -type l \) -print0)

    if (( ${#bundled_libs[@]} == 0 )); then
        echo "error: could not find llama/ggml shared libraries to bundle" >&2
        return 1
    fi

    install -d "$pkgdir/usr/lib/fcitx5"
    for lib in "${bundled_libs[@]}"; do
        cp -a "$lib" "$pkgdir/usr/lib/fcitx5/"
    done

    while IFS= read -r -d '' elf; do
        patchelf --set-rpath '$ORIGIN' "$elf"
    done < <(find "$pkgdir/usr/lib/fcitx5" -maxdepth 1 -type f -name '*.so*' -print0)

    install -Dm755 "$srcdir/karukan/target/release/karukan-dict" "$pkgdir/usr/bin/karukan-dict"
    # Only if the tool links llama/ggml: point it at the bundled copies.
    if readelf -d "$pkgdir/usr/bin/karukan-dict" | grep -Eq 'NEEDED.*lib(llama|ggml)'; then
        patchelf --set-rpath /usr/lib/fcitx5 "$pkgdir/usr/bin/karukan-dict"
    fi

    install -Dm644 "$srcdir/karukan/LICENSE-MIT" \
        "$pkgdir/usr/share/licenses/$pkgname/LICENSE-MIT"
    install -Dm644 "$srcdir/karukan/LICENSE-APACHE" \
        "$pkgdir/usr/share/licenses/$pkgname/LICENSE-APACHE"
}
PKGBUILD_EOF
patch_b2sum=$(b2sum karukan-kz.patch | cut -d' ' -f1)
sed -i "s/@PATCH_B2SUM@/$patch_b2sum/" PKGBUILD

if [[ $mode == tested ]]; then
    export KZ_FORCE_TESTED=1
    say "動作確認済みの版（${KZ_VERSION}）にパッチを当てて作ります"
else
    say "最新の Karukan にパッチを当てて作ります（当たらなければ動作確認済みの版を使います）"
fi
say "ビルドには数分〜十数分かかります。途中で sudo のパスワードを聞かれます。"
say "「karukan-git と衝突しています。karukan-git を削除しますか？」と聞かれたら y を押してください。"

# --syncdeps: 足りないビルド用ツールを入れる / --install: できたら入れる
# --force: 同じ版でも作り直す / --clean: 作業ファイルを片付ける
makepkg --syncdeps --install --force --clean

say "インストールが終わりました: $(pacman -Q karukan-kz-git)"
# setup.sh restarts Fcitx5 itself and prints its own summary.
[[ ${KZ_FROM_SETUP:-0} == 1 ]] && exit 0
cat <<'DONE'

  次にやること: Fcitx5 を再起動して、新しい Karukan を読み込ませます。
    システム設定 → キーボード → 仮想キーボード を「なし」にして適用し、
    もう一度「Fcitx 5」に戻して適用してください。

  変換中に文字を打つと確定するようになります。元の動きに戻したいときは
  ~/.config/karukan-im/config.toml の [conversion] に
    commit_on_input = false
  と書いてください。

  Karukan を新しくしたいときは、このスクリプトをもう一度実行してください。
DONE
