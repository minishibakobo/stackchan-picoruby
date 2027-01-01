# 見終わった、どのtestも落ちない変更

`GEM=<名前> tools/mutation_box.sh`で残る変更のうち、見て、そのままにすると決めた物と理由。動かし方は`README.md`の「Tests」。
ここに無い変更が残ったら、値まで見るtestを足すか、理由を付けてここへ書く。

| `GEM` | 変更 | 検出 | 時間切れ | 残り |
|---|---|---|---|---|
| `drb-ble` | 124 | 120 | 0 | 4 |
| `si12t` | 64 | 61 | 0 | 3 |
| `ft6336` | 39 | 38 | 0 | 1 |
| `es7210` | 77 | 77 | 0 | 0 |
| `aw88298` | 69 | 68 | 0 | 1 |
| `stackchan-led` | 172 | 148 | 0 | 24 |
| `stackchan-robot` | 1480 | 1418 | 1 | 61 |
| `stackchan-controller` | 2160 | 2026 | 28 | 106 |
| `stackchan-camera` | 94 | 72 | 10 | 12 |
| `stackchan-feeling` | 226 | 222 | 0 | 4 |
| `stackchan_logic` | 1478 | 1328 | 14 | 136 |

時間切れも、testが気付いた変更に数える（間違ったcodeが終わらなくなった）。

## どのgemにもある、意味の無い変更

- **`initialize`で`nil`か`false`を入れる行を`nil`にする**: 未設定のinstance変数も`nil`で、どちらも偽。初期値を`0`から`1`にする物も、読む前に必ず上書きされるなら同じ。
- **端の比較を`<`から`<=`、`>`から`>=`にする**: `x = MAX if x > MAX`は、`x == MAX`の時にも同じ値を入れるだけ。`while i < size`が1つ余分に回っても、`nil`の名前に当たって何も足さない所も同じ。
- **`s[2, s.length - 2]`の長さを伸ばす**: 切り出しは文字列の端で止まる。
- **誰も読まない返り値を変える**: 鎖で呼ぶための`self`、tokenの列に入れる`true`。
- **待ち時間の初期値を`0`から`1`にする**: 一度に足す値（50、200、300 ms等）より小さく、上限を超える回が変わらない。

## gemごと

### `drb-ble`、device用のgem

- `drb-ble.rb`: `byteslice(0, 4)`を5にする（`unpack("N")`は4 byteしか読まない）。残りの3件は切り出しの長さ。
- `si12t`: 最も強いzoneを選ぶ初期値と比較。最初のzoneが必ず1度は選ばれる。
- `ft6336`: 点の数を見る前の端の比較。
- `aw88298`: 速さの表の最後の値。表のどの値にも合わない時は、最後の番号になる。
- `stackchan-led`: 初期値、消えている時の色、取り得る色では重ならない桁の数、返り値。

### `stackchan-robot`

- `stackchan-robot.rb`の`serve`: testは`run`を置き換えて、BLEを始めない。その次の行は人が読むlog。
- `boot.rb`: `begin`の中で必ず入れ直す`nil`と`false`。
- `camera.rb`の`stop`が`@quality`、`@on_since`、`@seen`を消す行: 止まっている間は読まれず、`start`が同じ物を消す。`@look_at`の初期値は、最初の絵の前に入れ直す。
- `dispatcher.rb`: 端の比較。`selftest`の`@head.nil?`は、外しても、例外から同じ`ERROR`の答えになる。
- `handle.rb`の`@speaker`: 読む所が無い。
- `ear.rb`の`return unless @open`: 閉じた耳からは0 byteしか読めない。
- `remote.rb`、`screen.rb`: 最も遅かった時間の比較。`remote.rb`の`@touched_at.shift`は時間切れ（終わらなくなる）。
- `sound_motion.rb`の四捨五入の`50`: 音の大きさは5の倍数で、51でも同じ段になる。

### `stackchan-controller`

- `adpcm.rb`、`auto_demo.rb`、`calibration.rb`: 端の比較、上書きされる初期値。`calibration.rb`の`<`と`>`を外す条件は、`split`と`to_i`が余分な字を読まない。
- `central.rb`の`@log_fn`: 呼ぶ所が無い。`raise ... unless @connected`は、外しても、続く呼び出しが同じ例外を出す。`reset_link`の`@drb_inbox.clear`は、呼び出しのたびに先頭でも消す。`pair.split(":", 2)`は、値に`:`が無い。待つ回数の`- 1`は、渡す時間が`POLLING_UNIT_MS`の倍数。
- `cli.rb`の`$stdout.flush`: testは`StringIO`に書く。
- `daemon.rb`の`join`: processが終わるまで待つだけの行。`tasks[0]`は、どの係を待っても同じ。
- `gatt.rb`: 切り出しの長さ。
- `hearing.rb`の、始まる前の音を捨てる式: 話が始まる回は、必ず前の12 blockと声の4 blockが残る。
- `radio.rb`の`return nil unless event`: 次の行は文字列だけを通し、`nil`をそのまま返す。
- `session.rb`: 待ち時間と空きの初期値、`size`が0の時も同じになる比較、音量の両端の比較、使われない返り値（`wait_for_room`）。

### `stackchan-camera`、`stackchan-feeling`

- `stackchan_camera.c`: kernelが必ず書き込む答えの初期値、`jpeg_part`の境目（写真の終わりちょうどは、次の行でも0 byteになる）、報告を入れる配列の長さ。
- `stackchan_feeling.c`: 配列の長さ、0を足すだけの境目、`'0'`を`'0'`にする境目、確かさがちょうど下限の時。

### `stackchan_logic`

- `adpcm.rb`、`barge.rb`: 端の比較、上書きされる初期値。
- `camera.rb`: 上書きされる初期値。起動、停止、撮影の番号は、同じか違うかだけを見るので、1つ飛んでもよい。`LOOK`の前の`@looking`と、`closed`の`@thumbs`、`@photo_size`は、停止の番号が先に古い絵を隠す。絵の番号は2で割った余りだけを使う。
- `stream.rb`: 上書きされる初期値と状態の名前の番号。待つ時間は16 msごとに数えるので、5000と5001は同じ回。環が空の時は、どこから始めても同じ。
- `ear.rb`: 上書きされる初期値、作業用の配列の長さ、端の比較。下位のbitの和の初期値は、16384分の1の差。似ている度合いを測る窓の長さの1は、8000分の1の差。`compare`と`probe_lag`の前の確かめは、後の`probe_score`がもう一度確かめる。
- `stackchan_logic.rb`の、報告の前の`GC.start`: 結果は変わらず、memoryを片付ける時だけが変わる。
- `stackchan_desk.c`の`desk = NULL`: 閉じた後に読む所が無い。
