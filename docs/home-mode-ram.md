# 家モード(HomeKitとMuse)の内蔵RAM

1つのfirmwareに「iPhoneモード」(今のBLE)と「家モード」(Wi-FiでHomeKitとMuse)を入れ、内蔵RAMに収まるかを測った。robotとMacは使っていない。

> この文書の値は、声がmio-hyo、読みがpicoruby-yomiに替わる前に測った。替わった後の値は`docs/home-mode-voice.md`にあり、flashは約4.5 MB、内蔵RAMの最小の空きは約23 KB増えた。

## 見立て

**QEMUの測定では収まる。** 家モードの最小の空きは83,896 byteで、測った時のacceptanceの下限40,000 byteより約44 KB多い。今の検査の定義(`check/definition.yml`)では、この値は参考で、合否を決めない。組み込んだ直後は、MuseへのTLS接続が内蔵RAMの不足で失敗していた。

QEMUで動かないもの(Wi-Fiの電波、BLE、実物の画面)を加えても、見積もりでは下限を守れる。ただし確かめるにはrobotが要る。

## 形

- 起動時にNVSの`stackchan`/`home`を読み、どちらかのモードで動く。切り替えは再起動。同時には動かない。
- iPhoneモードのappに「家モードへ」の命令、家モードのswitchに「iPhoneモードへ」がある。
- 家モードではrobotのappがそのまま動き、BLEの代わりにHomeKitのswitchとMuseの命令がrobotを動かす。カメラは開かない。マイクはMuseとの通話の間だけ動かす(`docs/home-mode-voice.md`)。この文書の値は、通話を足す前に、マイクの無い形で測った。
- `HOME_MODE=1`を付けた時だけ、この組み合わせをbuildする。付けなければ今までと同じfirmwareになる。
- Muse Gadget SDK、HomeKit SDK、2つのgemは`tools/home/*.pin`のcommitを取ってきて、変更せずに使う。
- HomeKitの設定コードは最初の起動で乱数から作り、NVSに置いて画面に出す。repoには無い。

## 減った量

単位はbyte。「最小」は`heap_caps_get_minimum_free_size()`で、検査の`internal_least`と同じ物。TLS接続1本とHomeKit接続4本を保ったまま測った。各行は、上の行に1つだけ足した値。

| | 変更 | 空き 前→後 | 最小 前→後 | PSRAMの増分 | 失うもの | 採否 |
|---|---|---|---|---|---|---|
| s0 | 組み込んだ直後 | 29,787(TLSは失敗) | 18,584 | — | — | 基準 |
| p1 | TLSの確保をPSRAMへ | →30,207(TLSは成功) | →16,212 | 37 KB | 暗号の速さ(未測定) | 採用 |
| p2 | 家モードだけ、1 KBを超えるmallocをPSRAMへ(元は16 KB) | 30,207→43,423 | 16,212→31,584 | 13 KB | 少しの速さ | 採用 |
| p3 | Wi-FiとlwIPをPSRAMへ、bufferの数は既定のまま | 43,423→24,611(TLSは失敗) | 31,584→19,288 | — | — | 戻した。送信bufferが固定になり、受信も16個に増えて逆に減った |
| p4 | mDNSのtaskと確保をPSRAMへ | 43,423→48,203 | 31,584→31,620 | 5 KB | なし | 採用 |
| p5 | BLE host、Muse SDKの静的bufferをPSRAMへ | 48,203→90,539 | 31,620→51,376 | 42 KB | BLEの速さ(未測定)。両方のモードに効く | 採用 |
| u1 | 設定が済んだ後、Bluetoothの静的RAMを返す | 90,863→92,203 | 51,736→53,096 | なし | 設定をやり直す時は再起動が要る(SDKは元から再起動する) | 採用 |
| u2 | マイクの受信DMAと耳のtaskを作らない | 92,203→104,811 | 53,096→65,704 | なし | 家モードでrobotの声の聞き取り | 採用。通話を足した時に戻した |
| u3 | Museのtunnelを外す | 104,811→104,791 | 65,704→65,684 | なし | Museから家のLANへの接続 | 戻した。使い始めた時の約6 KBしか減らない |
| b1 | Wi-Fiの高速化コードをflashへ | 104,811→122,147 | 65,704→83,044 | なし | Wi-Fiの速さ(未測定) | 採用 |
| b2 | Wi-Fiの固定受信bufferを10→6個 | 122,147→128,971 | 83,044→89,864 | なし | 混んだ時の受信 | 採用 |
| b3 | p3をbufferの数を絞って再度。固定の送信6個、受信6個 | 128,971→124,059 | 89,864→84,148 | 61 KB | 5.7 KB減る | 採用(下の理由) |
| | **最後の設定で測り直し** | **123,807** | **83,896** | | | |

- u1の「前」は、同じfirmware(p5)を「設定済み」の状態で測り直した値。p5までは設定前の状態で測った。
- b3は空きを減らすが採った。p2の後は1.6 KBの送信bufferもmallocでPSRAMへ行き、Wi-FiのDMAが届かないおそれがある。b3では送信bufferが内蔵RAMに固定され、受信の山(最大32個、51 KB)はPSRAMへ行く。
- 「最小」は区画ごとの最小の合計で、同時に起きたとは限らない。全部の割り当てを見張ると、一番減った瞬間の空きは115,659だった。
- Muse SDKの「task stackをPSRAMへ」は使えない。命令とrodataをPSRAMへ置く設定(8.5 MBのimageが8 MBのPSRAMに入らない)か、flashの自動中断(このflashが対応するか不明)が要る。HomeKitのHTTP taskはNVSに書くので、stackは内蔵RAMに要る。
- NimBLEの確保先をPSRAMにする設定は試していない。BLEが動く時だけ効くのでQEMUで測れず、iPhoneモードの動きも変わる。
- 静的な内蔵RAM: 235,821 → 175,629。

### ほかの状態

| | 空き | 最小 | |
|---|---|---|---|
| Museのtunnelも使った時 | 118,239 | 83,896 | 測定 |
| マイクの受信DMAと耳のtaskも置いた時 | 107,787 | 67,876 | 測定。QEMUではI2Sが動かず、反響の除去は入っていない。入れた値は`docs/home-mode-voice.md` |
| 実際に一番減った瞬間 | 115,659 | | 測定(最後の設定、割り当てを見張るbuild) |

### 見積もり(QEMUで動かない物)

| | 内蔵RAM | 根拠 |
|---|---|---|
| Wi-Fiの接続と電波の調整 | 0〜-10 KB | 同じSDKのDualKeyでは、同じ場面のQEMUより実機の方が約10〜28 KB多く空いていた。QEMUだけにあるEthernetのdriverが13,480 byteを使うのが一因。安全のため減る方で見る |
| Wi-Fiの通信の山 | 小さい | 受信はPSRAM、送信は固定6個で、確保済み |
| 実物の画面 | -数KB | QEMUでは画面を偽物に替えた。SPIのbusは本物 |
| 最初の設定中のBLE | -30〜-60 KB | SDKの注記では、controllerが30 KBの連続した領域を使う。NimBLEの分は測っていないので、倍まで見た。設定中はHomeKitもMuseも始めないので、その時の空き約174 KBから引く |
| カメラ | -22 KB | DMA 16 KB、task 4 KB、ほか。家モードでは開かない |

合わせると、robotでの家モードの最小は約70〜84 KBの見立て。下限までの余裕は30 KB以上ある。

## iPhoneモード

QEMUの検査(3台の起動、gemのload、appの評価)は、基準、p5、最後の3つのfirmwareで通った。段階ごとではなく、iPhoneモードに届く変更をまとめたこの3点で確かめた。

| | 空き | 最小 |
|---|---|---|
| 今のfirmware(ESP-IDF 6.0.3) | 232,311 | 198,728 |
| 家モードを組み込んだ直後 | 184,379 | 146,188 |
| p5まで | 228,111 | 189,920 |
| 最後の設定 | 245,487 | 207,296 |

組み込むだけで約50 KB減るが、最後の設定では今より約9〜13 KB多い。`HOME_MODE`を付けない今までのfirmwareはQEMUの検査を通り、空きも今までと同じ、`bin/picorake test`は全件pass。

## 途中で見つけて直した物

Muse SDKは、設定の時と解除の時に、自分の知らないdata領域とNVSを全部消す。そのままでは、Museの設定をした時にrobotのapp(`storage`)が消え、モードもiPhoneに戻る。SDKの「残す物」の一覧へbuildの時に`storage`とモードを足し、解除の後もappと家モードが残ることをQEMUで確かめた。HomeKitのペアリングは今まで通り消える。

## 確かめていない事

- robotでの起動、Wi-Fi、BLEでのMuseの設定、本物のHomeアプリ。QEMUではEthernetと検査用のcontrollerを使った。
- 本物のMuseのserver。検査ではTLS接続とSDKと同じ大きさのbufferで代えた。
- USB console向けの設定でのbuildと、robotへの書き込み。`HOME_MODE=1`の書き込みは、確かめるまで止めてある。
- PSRAMに置いた物の速さ。とくにiPhoneモードのBLE。
- p2の後、1 KBを超えるmallocをDMAに渡すdriverが無いこと。Wi-Fiは手当てしたが、ほかは実機で見るしかない。
- flashの空きは、測った時は約4%だった。今は51%ある。

### 計測の仕掛け(`bench/home/`)

- QEMUには電波が無いので、`esp_wifi_start()`と`nimble_port_init()`だけを空にした。Wi-FiのRAMの大半を取る`esp_wifi_init()`は本物。
- `run.rb`の引数: `new`は設定前の状態で測る。`reset`は、設定の解除の後もappが残るかだけを見る。
- `CONFIG_HEAP_USE_HOOKS=y`のbuildでは、一番減った瞬間の空きも出す。
- Museのsessionは、SDKの`noise_control.cpp`と同じtaskのstackとbufferの大きさで再現した。

## 人が決める事

1. robotで確かめるか。その時は、この組み合わせのfirmwareを焼くことになる。
2. 家モードでのマイクの使い方。Museとの通話の間だけ使う試作がある(`docs/home-mode-voice.md`)。
3. BLEのcontrollerをflashから動かす設定(約20 KB)は試していない。iPhoneモードの動きが変わるため。今は要らない。

## やり直し方

```sh
HOME_MODE=1 KEEP_VM=1 ruby tools/device.rb home:bench_build
HOME_MODE=1 ruby bench/home/run.rb NAME [new|reset]
HOME_MODE=1 bin/picorake r2p2:qemu_check
```

1つ目に`EXTRA_SDKCONFIG=file`を付けると、設定を1つだけ変えて測れる。結果は`build/home/bench/NAME.json`。
