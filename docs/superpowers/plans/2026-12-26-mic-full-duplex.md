# マイクの開発計画: robotが話しながら人の声を聞く

issue #53の「2. マイク」を、作業の単位まで下ろした計画。画面タッチとカメラは[touch-and-camera](2026-12-26-touch-and-camera.md)。

- 「確認」はsourceで見たもの、「仮定」はまだ確かめていないもの。行番号はcommit `974b1ab`、ESP-IDF v5.5.4、esp-sr v3.0.0のもの。
- 始める前に、robotのfirmwareをこのbranchの先頭に揃える。`acceptance:app`は、firmwareの元になるfileが書き込み時と違うと止まる。

pathの略記:
- `SND`=`mrbgems/picoruby-stackchan-sound`
- `ROB`=`mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot`
- `CTL`=`mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller`
- `IDF`=`<ESP-IDF>/components/esp_driver_i2s`

## 0. 土台になる事実（確認）

1. TXとRXを1回の`i2s_new_channel(&cfg, &tx, &rx)`で作ると、その場で両方向になる（`IDF/i2s_common.c:1064-1066`）。2つの初期化には同じ構造体を渡す。
2. **読み書きが遅れると、IDFは古いbufferをqueueから黙って捨てる**（RXは`i2s_common.c:639-646`、TXは`:679-686`で、別々に）。taskで「N個読んだらN個書く」だけでは、1回の遅れで録音と参照の位置がずれ、戻らない。位置はDMAのbufferの番号で合わせる（1.3）。
3. 公式firmwareは、TXをSTD、RXをTDMにして1つのportで開いている（m5stack/StackChanの`firmware/main/hal/board/cores3_audio_codec.cc:107,178-181`）。MIC3を参照に使う道は残っている。
4. Koyoriは、音の受け手が`false`を返すと合成をやめる（`koyori.cpp:75`）。声の中止にlibraryの変更は要らない。

## 1. 設計

```
core 0                          | core 1
picoruby_task (8 KB,内蔵)       | voice task  prio+2, 16 KB PSRAM（今のtask）
 LinkLoop 20 ms                 |  Koyori 24k ─┐
  Remote#say/stream_push ──────>|  ADPCM   8k ─┴ x2/x6 FIR ─> play ring 48k (16,384 B PSRAM)
  Remote#hear_read <─┐          |                                  │ 空なら無音
  I2C（全部VMだけ）  │          | I2S ISR（5 msごと）              v
NimBLE               │          |  on_sent: DMAへ書く ＋ 同じ音を ref ring[n+6] へ (16,384 B PSRAM)
                     │          |  on_recv: MIC1を          mic ring[m]   へ (16,384 B PSRAM)
                     │          |                                  │ 1,536 frames（32 ms）で起こす
                     │          | ear task prio+3, 6,144 B 内蔵     v
                     │          |  1/3 FIR(mic,ref) → 遅れ補正 → esp_aec 512 → 判定 → 1/2 → ADPCM
                     └──────────|<─ heard ring（132 B × 248個 = 32,736 B PSRAM、約7.9秒）
                                |  割り込み成立 → play ringを空にし、voice taskへcut
                                | multicore worker prio+1（今のまま）
```

### 1.1 所有者（問1）
- **I2S**: 新しい`StackchanDuplex`が、起動時に1回だけ48 kHzで開く。以後は閉じない。
  - `IDF`の割り込みは、初期化を呼んだcoreに付く（仮定）。今はVMが`I2S.new`を呼ぶのでcore 0になる。そこでear taskの中で開き、`isr_core`を報告に出して確かめる。
- **無音**: ISRが足す。鳴らす側は、鳴らす時だけ書く。
- **`speak`と`play`**: `stackchan_voice_port_write(samples,count)`にrateの引数を足す。呼ぶのは`SND/engine/overlay/src/stackchan_voice.cpp:46,58`と`SND/src/stackchan_stream.c:105,113`だけ。中でx2かx6にしてplay ringへ入れ、いっぱいなら待つ。
- **`late`**: 声は、書いた時刻と長さから計算している（`stackchan_voice.cpp:44,48`）ので、式は変えない。streamはringの残りで数える（`stackchan_stream.c:142-143`）ので、これも変えない。DMAへ渡す音が本当に切れた回数は、新しい`starved`で数える。
- **`level`**: 今の遅れは11 block固定で（`stackchan_stream.c:13`）、play ringを挟むと合わなくなる。計算をDMAに入れる所へ移し、遅れを6 block（30 ms）に固定する。
- **`report`**: 文字列の形は変えない。最後の無音の後、ringとDMAが空になるまで待ってから終わりにする。待たないと`sounding`が早く`false`になる。
- **`AW88298#rate=`**: `ROB/voice.rb:14,20`から呼ぶのをやめる。`Boot`は`i2s: nil, rate: 48000`で作り、`init_amp(48000)`を1回呼ぶ。register 0x06は`0x14C8`になる（`aw88298.rb:10-16`から計算）。
- **`play_ulaw`**: robotからは呼ばれていない。使うのは`bench/aot_ab.rb:66,70`とtestだけなので、残す。
- **`picoruby-i2s`**: F1ではgemを残し、使わない。同じI2S_NUM_1を使うので、両方を開かない。

### 1.2 メモリ

| 置き場所 | 内訳 | 計 |
|---|---|---|
| 内蔵RAMの増分 | RXのDMA 5,760（6×240×4）、earのstack 6,144、AEC 約12,700、AECの入出力 3,072、FIRの状態 約1,000 | 約28.7 KB |
| PSRAMの増分 | ring 3本 49,152、heard 32,736、AEC 約108,600、診断録音 256,000（16 kHzのmicとrefを4秒） | 約447 KB |

内蔵RAMの最少は、110 KBから約81 KBになる見込み。TXのDMA 5,760 Bは今と同じ。

### 1.3 参照の位置合わせ（問2）
- DMAは今の既定と同じ6個×240 frames（`IDF/include/driver/i2s_common.h:22-31`）。48 kHzで1個5 ms、全部で30 ms。
- read/writeのqueueは使わず、`on_recv`と`on_sent`の中でcopyする。IDFは、callbackの中でbufferを書き換える使い方を想定している（`i2s_common.c:674-677`）。
- n番目の送信完了で書いたbufferは、n+6番目に鳴る。その番号でref ringに置く。録音はm番目で置く。**番号が同じなら同じ時刻**で、taskが遅れても変わらない。
- 割り込みがまとまった時は、`dma_buf`の並びから飛んだ数を出し、番号を進めて`skip`を増やす。30 ms以上空いた時は時刻から番号を出し、`resync`を増やす。
- ear taskが遅れた時は、micとrefを同じframe数だけ飛ばし、`ear_drop`を増やす。位置は保たれる。
- 開く順は、RXをenableしてからTX。後で初期化したRXがslaveになる（`i2s_std.c:292-298`）ので、TXのclockで同時に始まる見込み（仮定。10回の起動で確かめる）。
- 残りの遅れはアンプ、録音の部品、空気の分。`hear_probe`が雑音を鳴らし、16 kHzで0〜1,023 sampleの相互相関から出す。値はappの定数にし、起動時に`StackchanEar.set(:delay, n)`で渡す。参照は32 sample（2 ms）だけ早めに置く。AECの長さは4×32 ms。

### 1.4 esp-srの入れ方（問3）
**gemの中でobjectだけを`libmruby.a`に入れる。** R2P2-ESP32は変えない。

v3.0.0のarchiveをmemory上で読み、`aec_create_from_config`・`aec_process`・`esp_aec_sr_s16`から参照をたどった結果:
- 必要なobjectは**24個、19,264 B、書き換え領域0 B**。
- 外に要るのはlibc、`heap_caps_*`、`esp_log_*`、`esp_aec_handle_from_mode`、`dl_fft`だけ。
- `esp_aec_handle_from_mode`は、`&esp_aec_sr_s16`を返す1関数を自分で書けば足りる（元の`src/esp_aec_models.c`もFD_LOW_COSTではそれを返すだけ）。
- `dl_fft`はsource配布（MIT）。IDFのheaderを5つ使うが、libmrubyのcompileにはIDFのinclude pathが無い。小さい代わりのheaderを`overlay`に置く。`engine/overlay/mcu/.../fft.h`と同じやり方。

| 方法 | 判断 |
|---|---|
| `idf_component.yml` | 不採用。横断層のR2P2-ESP32を変える。esp-dl、cjson、spiffsと全libraryが付く。`dependencies.lock`はgitignoreされていて（`vendor/R2P2-ESP32/.gitignore:6`）固定できない |
| c-mrbgemの`Build.fetch` | 不採用。repo全体を取る（GitHubの表示で約481 MB） |
| `ports/esp32` | 不採用。globは`*.c`だけで（`CMakeLists.txt:104-107`）、`.S`と`.a`が入らない |
| gemの`spec.objs` | **採用。** `spec.objs`は`libmruby.a`に入る（mrubyの`gem.rb:119`） |

- **固定**: `SND/aec/mrbgem.rake`にcommitとsha256を書く。Koyoriも`engine/mrbgem.rake:4-5`で固定していて、`mrbgems/picoruby-stackchan-sound`は`FIRMWARE_INPUTS`に入っている（`acceptance/runner.rb:42-43`）。`lock.yml`の変更は要らない。
  - `libaecnet.a` `aca381b04c670fc4a2424d11607fcd840eccaafa2044d31a5998302d25a9f8f5`
  - `libesp_audio_processor.a` `4547cc254418e521b6933e5279752c7d9402e02297ce5c97a8aa23121fc9253f`
  - `libdl_lib.a` `e3d25879e3831804bd418a32393efbade85fac17e3d2df5ccaa0314c485da248`
- **appの大きさ**: 今3,670,304 B、残り524,000 B。増加はdl_fft込みで60 KB以下の見込み（仮定）。
- **CI**: `firmware.yml`がそのままbuildする。`gh workflow run firmware.yml`で確かめる。
- **QEMU**: S3のSIMD命令が動くかは未確認。WP5の実験にする。
- **license**: libraryは「Espressif製品での使用に限る」MIT。binaryはcommitせず、`docs/upstream-license-note.md`に書く。

### 1.5 ES7210（問4）
- **Rubyのgem**（`picoruby-es7210`）にする。app側に入るので、registerの値を直してもfirmwareを書かずに済む。
- I2Cに触るのはVMだけ。`picoruby-i2c`は、途中の書き込みを排他なしの共有変数に持つ（`ports/esp32/i2c.c:19-21,63-70,114-122`）。Cのtaskが同時に触ると壊れる。
- 値はM5Unifiedの`_microphone_enabled_cb_cores3`（`M5Unified.inl:1087-1125`、reset込み30回の書き込み）。0x04/0x05が`0x0100`=256で、MCLK 256倍（12.288 MHz）と合う（値の意味は推測）。
- 順番は、duplexを開いてMCLKを出してから、ES7210を初期化する。
- **G0**: MCLKのpinはRubyから渡す（`StackchanDuplex.open(0)`、`-1`で出さない）。`serve`はbootの前に5秒待つ（`stackchan-robot.rb`の`sleep_ms 5000`）ので、その間はG0が空いている。困ったらappだけで戻せる。

### 1.6 Macへ運ぶ道（問5）
**pullにする。** `hear_read(max)`がStringを返す。
- 通知を自分から送る形は採らない。`BLE_peripheral_notify`は、bufferが無い時も送信が失敗した時も、何も返さず捨てる（`picoruby-ble/ports/esp32/ble_peripheral.c:138-149`）。
- 返事も同じ道を通り、`DrbChannel#service`は間を空けずに全部送る（`ROB/drb_channel.rb:23-26`）。NimBLEのmbufは12+24個（sdkconfig:741-744）。**1回1,980 B（180 Bの通知で約12個）を上限にする。** `MAX_REQUEST` 4,096は、受け取る側だけの上限（`drb-ble.rb:27,60`）。
- 1個は32 ms分で132 B: predictor 2、index 1、flag 1（話し声、robotが発声中、切れた）、ADPCM 128。前の1個を失っても戻せる。毎秒4,125 B、1回15個で480 ms分。
- Mac側は`Session#listen`が250 msごとに引き、待つ間は`unlocked`で手放す。`Session#stream`と同じ形なので、`stream_push`とほかの命令が間に入れる。引くたびに`used!`でkeepaliveの時刻が進む（`CTL/link.rb:48,117-121`）。
- 切断したら聞くのをやめる。`LinkLoop#disconnected`から`hear_stop`を呼ぶ。

### 1.7 割り込み（問6）
- **場所はear taskのC。** VMは描画で詰まる。kernelに出すと、32 msごとにVMが音を運ぶことになる。置き場所は「5. 持ち主が決めること」の1で決める。
- 特徴は32 msごとに3つ: 消した後の音量`e`、参照の音量`r`、部屋の雑音`n`（ゆっくり追う最小値）。
- 話し声とする条件: `e`が`n`+12 dBより大きく、かつ`r`から予想した消し残り+6 dBより大きい。消し残りの比は、robotだけが話す録音から決める。
- 5個中4個（約160 ms）で−12 dBに下げ、14個中10個（約450 ms）で止める。初めの値で、録音を使ってhostで直す。下げるのは参照に残す前なので、参照は実際の音と合う。
- **Koyoriの中止**: `speak()`と`rest()`がcutの印を見て`false`を返す。状態`CUT = 5`を足し、reportは`cut,…`。play ringも空にするので、残る音はDMAの30 msだけ。
- **Mac側の直し**: 今の`chat`は`tell(reply) || say(reply)`（`CTL/session.rb:172`）。cutを失敗とみなすと、**止めた返事をMacの声で最初から話し直す。** `<voice:cut`は話した扱いにする。streamも、robotが止めた後の`-1`で例外になる（`session.rb:210-213`）ので、`cut:1`を見て静かに終える。

## 2. 作業の順番

各WPは、testを先に書いて失敗を見てから実装する。

### WP0: firmwareを書かずに分かること

**測ってある結果**

| 問い | 結果 |
|---|---|
| robot→Macの速さ | 毎秒約30 KB。約2.9 KBの返事と短い返事を交互に8回ずつ送らせ、中央値の差が約0.09秒。timeout 0回 |
| 8 kHz・4 bitの音は文字になるか | 日本語4文とも16 kHzの時と同じ内容（`say`の声。部屋の音ではない） |
| 文字にする道具 | AppleのSpeechAnalyzerを呼ぶ小さなcommandで足りる。`bash0C7/bash0C7-homepage`の`tools/speech-mac/main.swift`がその形 |

**残り**
- **目的**: ES7210が答えるか、常駐から音声認識を呼べるかを知る。
- **file**: `apps/robot/app.rb`（一時的なremote `mic_id`）、`pc/sidecar/transcribe/main.swift`、`pc/sidecar/service.rb`。
- **先に書くtest**: `test/sidecar/`に`Service#transcribe`（偽のcommand）。
- **手順**: `mic_id`はI2C `0x40`の`0xFD`と`0xFE`を読む。appだけを送る。
- **確かめる**: `SUITE=sidecar bin/picorake test`、`stackchan remote mic_id`
- **合格**: `0x40`が応答する。launchdの常駐から呼んだ認識が、許可の画面なしで文字を返す。
- **失敗したら**: `0x40`が応答しないのは、MCLKが無いためかもしれない。F1で見直す。許可の画面が出るなら、`StackchanPico.app`の権限の設定に足す。
- 終わったら一時的なremoteを消す。

### WP1: 48 kHzのduplexの芯
- **file**: 新規`SND/include/stackchan_duplex.h`、`SND/src/stackchan_duplex.c`（純粋なC。ring、番号、x2・x6・1/3・1/2のFIR）、`SND/ports/esp32/stackchan_duplex.c`（I2Sを開き、callbackを付けるだけ）、`SND/src/mruby/stackchan_duplex.c`。
- **先に書くtest**: `test-host/duplex_test.rb`と`test-host/fixtures/duplex_line.c`。`dout`を決まった遅れで`din`へ戻す線を作る。
  1. 鳴らさない間は無音で、数が合う。
  2. callbackを1〜5回飛ばしても、ずれが同じ。
  3. earを300 ms止めても、ずれが同じで`ear_drop`が増える。
  4. 440 Hzを24k→48k→16kに通し、振幅の差1 dB以内、折り返し−50 dB以下。
- **確かめる**: `bin/picorake test:host`
- **合格**: ずれの誤差0 sample。
- **失敗したら**: ISRの中の計算を減らし、copyと番号だけにする。

### WP2: 声とstreamをつなぐ
- **file**: `SND/engine/overlay/src/stackchan_voice_port.h`・`stackchan_voice.cpp`、`SND/src/stackchan_stream.c`、`SND/ports/esp32/stackchan_voice.c`（優先度を+2）、`ROB/voice.rb`、`ROB/boot.rb`、`test-host/fixtures/stream_player.c`、新規`test/fake_stackchan_duplex.rb`、`lib/qemu_gate.rb`。
- **先に書くtest**: `test/device/voice_test.rb`を「rateを変えない」に直す。`test-host/stream_test.rb`は今の`late`・`gone`・`played_ms`を保ち、levelは48 kHzのblockで見る。
- **注意**: `boot.rb`に`puts`を足さない。PY32の`puts`は動かさない。
- **確かめる**: `bin/picorake test`、`bin/picorake test:host`、`bin/picorake r2p2:qemu_check`
- **合格**: 全件pass、QEMU PASS。

### WP3: ES7210のgem
- **file**: 新規`mrbgems/picoruby-es7210/{mrbgem.rake,mrblib/es7210.rb,test/es7210_test.rb,sig/es7210.rbs}`、`tools/device.rb`の`DEVICE_GEM_DIRS`、`test/picotest/harness.rb`、`ROB/boot.rb`。
- **先に書くtest**: `FakeI2C`で、書く順と値がM5Unifiedの表と同じ。初期化に失敗しても、スピーカーは使える。
- **確かめる**: `bin/picorake test`

### WP4: ear task、`hear_*`、診断録音
- **file**: 新規`SND/src/stackchan_ear.c`、`SND/ports/esp32/stackchan_ear.c`、`SND/src/mruby/stackchan_ear.c`、`ROB/remote.rb`（`hear_open`・`hear_read`・`hear_stop`・`hear`・`hear_set`・`hear_probe`・`hear_take`）、`ROB/link_loop.rb`、`ROB/ticker.rb`（聞いている印を画面とLEDに出す）、`CTL/adpcm.rb`（`decode`）。
- **先に書くtest**: `test-host/ear_test.rb`（Cのblockを`Adpcm#decode`で戻す、1個失っても次から合う、既知の遅れを当てる）。`test/device/`に、切断で止まるtestと、`BUILT_INS`の一覧（`drb_channel_test.rb:137`）。
- **`hear`の1行**: `<hear:on,isr_core,skip,resync,starved,ear_drop,delay,aec_us,aec_us_max,e,r,n,cuts,lost,internal_least>`
- **合格**: 遅れの誤差±1 sample。戻した音の誤差は、今のstream testと同じ実効値40未満。

### WP5: AECを入れる
- **file**: 新規`SND/aec/mrbgem.rake`、`SND/aec/overlay/`（代わりのheader、`esp_aec_handle_from_mode`）、`SND/mrbgem.rake`、`docs/upstream-license-note.md`、`lib/qemu_gate.rb`（probeでAECを1回回す）。
- **先に書くtest**: `test-host/`で、sha256が違えばbuildを止める。
- **手順**: AECは`hear_set("aec", 0|1)`で切れるようにする。まずlinkを通し、`R2P2-ESP32.bin`の差を記録する。次にQEMUで、合成した反響を消す。
- **確かめる**: `bin/picorake r2p2:qemu_check`、`gh workflow run firmware.yml`
- **合格**: 未解決symbol 0。appの増加100 KB以下。QEMUで反響が15 dB以上減る。
- **失敗したら**: QEMUが命令を知らない時は、probeから計算を外し、linkだけを見る。linkが通らない時は、2.6.2で同じ表を作り直す。

### WP6: 割り込みと中止
- **file**: 新規`SND/src/stackchan_barge.c`、`SND/engine/overlay/src/stackchan_voice.{h,cpp}`、`SND/src/stackchan_stream.c`、`test/fake_stackchan_voice.rb`。
- **先に書くtest**: `test-host/barge_test.rb`。`e`・`r`・`n`の列で、robotだけなら止まらない、人の声なら450 msで止まる、短い物音では止まらない。`stream_test.rb`に、cutで`cut:1`。
- **合格**: 全件pass。

### WP7: Macの会話
- **file**: `CTL/session.rb`（`listen`、cutの扱い）、`CTL/central.rb`、`CTL/cli.rb`、`apps/mac/app.rb`、`pc/sidecar/service.rb`、対応する`sig/`。
- **先に書くtest**: `test/pc/session_test.rb`（cutで`say`に進まない、streamのcutで例外にならない、聞く間にほかの命令が入る）、`passing_radio.rb`で回帰。
- **確かめる**: `SUITE=pc bin/picorake test`

## 3. firmwareの書き込み

**予定は2回。** WP1〜WP6を1回目にまとめる。マイク、AEC、割り込みは初め切っておき、remoteで1つずつ入れる。registerの値、遅れ、しきい値はappか`hear_set`で変え、書き直さない。

### F1（WP1〜WP6）で測ること。上から順に、落ちたら止まる

| # | 問い | 方法 | 合格 |
|---|---|---|---|
| 1 | 48 kHzで今まで通り鳴るか | マイクを切って`tell`と`play` | `late:0`、`starved:0`、`isr_core:1` |
| 2 | G0で困らないか | reset 10回、flashの読み出し1回、電源の入れ直し1回 | 全部起動する |
| 3 | 録音に欠けがないか | マイクだけ10分 | `skip`・`resync`・`ear_drop`が0 |
| 4 | ずれは一定か | `hear_probe`を10回、声と曲を挟んで10回、再起動10回 | 同じ起動の中で±1、起動の間で±16 sample（16 kHz） |
| 5 | AECは間に合うか | 話しながら`aec 1` | `aec_us_max` ≤ 16,000、声の`late:0` |
| 6 | メモリ | `voice`・`hear`・`stack_free` | `internal_least` ≥ 70 KB、`stack_free`が始める前より200 B以上減らない（今は3,668 B） |
| 7 | 声は消えるか | robotだけ20文を録って文字にする | 出る文字0、`e`が20 dB以上下がる |
| 8 | 人の声は残るか | 50 cmから20文、robotの発声中 | 16文以上が文字になる |
| 9 | 割り込めるか | 人が10回、robotだけ10分 | 9回以上、話し始めから600 ms以内。誤って止まる回数0 |
| 10 | 送れるか | 聞きながら顔とLEDの命令 | 毎秒4,125 B以上、`lost:0`、命令が届く |

7〜9の録音は`hear_take`でMacへ引き、同じCに`barge_test.rb`で通してしきい値を決める。

### F2（調整後の版）
F1で見つかったCの直しを1つにまとめる。`r2p2:qemu_check`の後に`/stackchan-device-acceptance`を通す。Cの直しが無ければ、F1の版でacceptanceを通し、F2は書かない。

**戻り先**: 7か8が落ちたら、まず音量を下げ、次に`AEC_NLP_LEVEL_VERYAGGR`、次にMIC3のTDM。それでも足りなければ、話している間は聞かない形にする。

## 4. 危険と、いちばん安い確かめ方

| 危険 | 早い実験 |
|---|---|
| 通知が黙って消える | F1の10。`lost`で数える |
| AECのlinkが通らない、大きすぎる | WP5のbuildだけ |
| QEMUがSIMD命令を知らない | WP5のprobe |
| quadのPSRAMでAECが遅い。声の約54%と足して75%以上 | F1の5。`aec_us_max`で分かる |
| RXとTXが同時に始まらない | F1の4 |
| 声の合成がAECに押される | WP1のtestで、書く側を10 ms止める。play ringは約170 ms分 |
| スピーカーが歪んで消し残る | F1の7を、音量を3段で |
| G0でresetや書き込みが困る | F1の2。appだけで`-1`に戻せる |
| BLEの経路のstackが減る（#31） | F1の6。`hear_read`はC関数1つだけにする |
| 部屋の声が文字にならない | F1の8。WP0の結果と比べる |

## 5. 持ち主が決めること

1. **割り込みの判定をCのear taskに置く。** 推奨: 置く。VMが描画中でも0.5秒ほどで止められる。この場合、マイクは`picoruby-multicore`を使わない。
2. **firmwareの書き込みを2回（F1と、必要な時のF2）認める。** 推奨: 認める。1回目に全部入れ、機能は切った状態から始める。
3. **調整の間だけ、部屋の声の録音をMacの`tmp/`に置く。** 推奨: 置き、しきい値を決めたら消す。robotの中はRAMだけにする。

## 6. 仮定のままのもの
- 割り込みが、初期化を呼んだcoreに付くこと。
- MIC1が左のslotに出ること（F1で左右を録って確かめる）。
- FIRのCPUは数%という見積もり。
- Appleの音声認識を、launchdの常駐から許可の画面なしで使えること（WP0で確かめる）。
