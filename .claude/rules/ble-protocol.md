---
paths:
  - "mrbgems/picoruby-drb-ble/**"
  - "mrbgems/picoruby-stackchan-controller/**"
  - "mrbgems/picoruby-stackchan-robot/**"
  - "apps/**"
  - "pc/**"
---

# BLEプロトコルと実装制約

## dRuby over BLE単一経路

- controllerとrobot間の命令・応答・頭タッチ・音声はすべてdRuby over BLEを通る。robotのGATT表はdRuby pair（`6e400004` write / `6e400005` notify、Nordic UART base `6e40xxxx`）のみ持ち例外経路は、実験branch `claude/ble-live`の映像だけ（次の項）。末尾にService Changed（`0x1801`/`0x2A05` indicate）を持つが、bondしないcentralは接続ごとにdiscoveryし直す前提でindicationは送らない。
- **例外（実験branch `claude/ble-live`の中だけ）**: カメラの映像とその音は、dRubyではなくL2CAPのchannel（PSM 0xD1）で送る。始める、止める、数を読む命令（`live_start`/`live_stop`/`live`）はdRubyのまま。形式はMOQT（`mrbgems/picoruby-moqt/README.md`）、その下のstreamの区切りは独自（`mrbgems/picoruby-sdu-streams/README.md`）、順番と見られる相手の確認（画面の番号を入れるpairing）は`mrbgems/picoruby-stackchan-live/README.md`。マイクは会話と同時に使わせず、後から来た方を断る（会話が先なら相手にPUBLISH_DONE、映像の音が先なら`hear_open`が`false`）。pairingを求めるのは映像の道だけで、dRubyの接続はbondもpairingもしないまま。このbranchを取り込むと人が決めるまで、ほかのbranchにこの例外は無い。
- `mrbgems/picoruby-drb-ble`がDRbのTCP streamをそのまま180B chunkで流す。4096B超のrequestは捨てる（`DRbBle::Responder::MAX_REQUEST`）。
- **版の照合**: controllerは接続の最後に`about`（`<about:version:X,commit:Y>`）を聞き、`StackChan::VERSION`と違えばlinkを捨てて`OtherVersion`を上げる（`Central#meet`）。`about`を持たないrobotも同じ扱い。`busy`とは別の、理由の文が入ったerrorになる。robotの版とcommitは`app.mrb`を作る時に刻む（`tools/device.rb`の`version_source`）。
- frontは`StackChan::Robot::Remote`:
  - `Dispatcher#handle_to`経由: `command`だけ（行Arrayを返し、1行目が`.\n`か`?\n`、2行目がdetail）。
  - `Dispatcher`非経由: `touches`（溜まったタッチのArray、上限16、3秒で捨てる、返して空にする。頭は整数のzone、画面は`[x, y]`）、`screen`（画面タッチの読み取り回数と失敗数）、`camera_start(秒)`/`camera_stop`/`camera_shoot(画質)`/`camera_size`（0は撮影中、-1は失敗）/`camera_part(at)`（2048Bずつ）/`camera`、`hear_open`/`hear_read`（132Bのblockを15個まで）/`hear_stop`/`hear_set(名前, 値)`/`hear_probe`/`hear_record(sample数)`/`hear_tape(at)`/`hear`、`pace`（VMの1周の最長と100 msを超えた回数を`<pace:rounds:N,slowest_ms:N,over_100_ms:N>`の1行で返し、数え直す）、`stack_free`、`memory`（mruby heapの`PicoRubyVM.memory_statistics`を`<memory:total:N,used:N,free:N,max_free:N,frag:N,…>`の1行で返す）、`servo_health`、`amp_volume`（AW88298の音量をdBで書いて今の値を返す、引数なしは読むだけ）、`stream_open`/`stream_push`/`stream_finish`/`stream_stop`/`sounding`、`stream`（最後のstreamの結果を`<stream:idle,late:N,gone:N,played_ms:N,cut:N>`の1行で返す）、`say`（文を渡すとrobotが自分で合成して話す。話し始めたら`true`、音が鳴っている間は`false`。2つ目の引数は音量の千分率）、`voice`（最後に話した文の結果を`<voice:done,…>`の1行で返す。辞書に無い語と音の無い文字は飛ばして残りを話す。人に話しかけられて止めた文は`cut`）、`bot.remote`のhandler。
- controllerのreply待ちは3s。超過で`TimeoutError`、1行目が`?\n`かrobot側例外で`DeviceError`（`Central#remote_call`）。

## 命令の語彙・姿勢・音声・CLI

- `command`の語彙（Hash。`SendBuilder`が組む）: `yaw`は`"YL"`/`"YR"`（0〜100、排他、YL優先）、`pitch`は`"PU"`（0〜100、上のみ）、`timing`は`"T"`（ms）か`"V"`（速度）、`"F"`（顔の番号）、`"L" "R" "G" "B" "S" "M"`（LED）、`"text"`（字幕）。単独で`"torque"`（`on`/`off`）、`"selftest" => "run"`、`"read" => "pos"`（`calibrate`用）。robotは全体を確かめてから動かす。知らないkeyや範囲外の値が1つでもあれば、何も変えずに`?`を返す（`Dispatcher#refused?`）。
- cold-bootはtorque OFF+`Face::Closed`。正面に合わせて`torque`を`on`にする。
- **位置detailの意味**: `<YL_actual:N,PU_actual:N>`（右向き`<YR_actual:N,PU_actual:N>`）は**受信時点の姿勢**（移動後ではない）。`unknown`=キャリブレーション要。移動後の値には`read`（`<yaw_raw:N,pitch_raw:N>`）か次コマンドのdetailを使う。
- **音**: 声はいつもrobotが作る（`say`）。MacとApple機器からは曲やfileの音だけを送り、robotはスピーカーとして鳴らす。その音は`stream_open(字幕)`→`stream_push(4 bitのADPCM 2048B)`を繰り返し→`stream_finish`→`sounding`を300 msごとにpoll（`Session#stream`）。`stream_push`は残りの空きbyte数を返し、入らない時は1 byteも入れず`-1`を返す（空文字を送れば空きだけ聞ける）。合間にほかの命令が入ってよい。`stream_stop`はringに残った音を捨ててすぐ終わる。止めた後の`stream_push`は`-1`なので、送る側（`Session#stop`）は先に自分のloopへ印を付けてから`stream_stop`を送る。`stream_open`と`say`は、声かstreamが鳴っている間は`false`を返し、送る側が空くまで待つ（`when_speaker_is_free`）。8 kHzのADPCMは毎秒4 KBで、`send_chunk`の間隔（180 Bを20 msごと）から決まる毎秒9 KBより小さく保つ。
- **robot→controllerの大きいdata**: robotから自分では送らず、controllerが小分けに取りに来る。robotのnotifyはNimBLEのbufferが無いと黙って捨てられるため、1回の返事を2 KBほど（180Bの通知で12個）に抑える。
- **割り込み**: 人が話しかけてrobotが黙った返事（`cut`）は、話した扱いにする（`Session#tell`）。最初から言い直さないため。`Session#converse`は、robotが話している間も`hear_read`を続け、`cut`ならその時の人の声を次の発話として使い、そうでなければ自分の声の残りとして捨てる。
- **CLIとController engine**:
  - Mac daemonは2つのtaskで接続を受ける（`Daemon::CALLERS`）。`tell`・`play`・`listen`が終わりを待つ間も、別のCLIの命令がlinkの空きに入る。
  - built-in actionは`connect`/`status`/`calibrate`/`amp_volume`（`Controller::BUILTINS`）。`remote`/`touch`はCLI専用verb（`CLI::BUILTIN_VERBS`）。
  - face名は`angry / joy / neutral / sad / smile / surprised`（`SendBuilder::FACES`）。`closed`は番号を持たず、cold-bootと`torque off`で出る。
  - exit code: `6`=calibration needed、`7`=verify fail、`8`=busy（別centralが握っているか到達不能、次actionでだけ再接続試行）。
  - `stackchan remote command YL=50 PU=30 T=500`はfront直接呼び出し（1行目`?`でexit 1）。`stackchan touch listen --count N --timeout SEC`は`touch zone=N (back|right|left)`を出しN回でexit 0、timeoutまたはlink解放でexit 1。

## 周期・状態機械・スレッド・計測

- **周期**: robot link loop 20ms（`LinkLoop::TICK_MS`）、touch/LED poll 50ms（`Ticker`）、Mac daemon 250ms（`Daemon::TICK_MS`）、iOS/watchOS 1s。
- **Link状態機械（`Link`: `released → held → quiet` / `busy`）**:
  - robotはcentralのMTU交換完了（`0xB5`）から計測し、dRuby pairのCCCD writeとdRuby通信が`release_after`（15s）無ければ切断する。MTU交換しないcentralは通信まで見えない（Apple各OSは必ず交換）。
  - controllerは最初のactionで接続し`held`、held中だけ1sごとに`touches`を呼ぶkeepalive、最終actionから`c.hold` msで`quiet`（keepalive停止しrobot解放を待つ）。`quiet`で始まったactionは`held`に戻してから走る（合成やAIの返事を待つ間もkeepaliveが続く）。切断packet（`[0x3E,0x01,0x05]`）をdrainで見たら`released`へ。link生存中のACK timeoutはlinkを捨てない。keepalive ACK timeoutで喪失未確認なら`quiet`へ。`touch listen` poll中はhold延長。
  - connectはdRuby TXのCCCDを要求し、discovery完了前に見つからなければ`ConnectionError`→`busy`（exit 8、`Central#resolve_handles`）。
- **event drainとthread安全性**:
  - `pop`の結果に関わらず毎tick `_event_popped`を呼ぶ。`BLE#start`はoverrideしない。
  - btstack/NimBLE threadとmain taskが同時にmruby heapを触るとcrashする。device main taskは`picoruby-ble` event queueの`pop`と`pop_write_value`からのみ受け取る（`peripheral.rb`）。
- **環境切り分け・計測**:
  - Mac BLE検証は`stackchan` CLIで自律実行する（人にiPhoneを頼まない）。scanで見えない・古いGATT表を使う時は`sudo pkill bluetoothd`。
  - BLE検証中にserial monitorを並走させない（port openのDTR/RTSでdeviceがresetする）。
  - レイテンシは同一セッション内2点でのみ比較する（セッション間で15〜25%ぶれる）。描画コストはprimitive数に比例し`SPI#write`回数では説明できない。
