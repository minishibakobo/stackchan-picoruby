# 画面タッチとカメラの開発計画

issue #53の「1. 画面タッチ」と「3. カメラ」を、作業の単位まで下ろした計画。マイクは[mic-full-duplex](2026-12-26-mic-full-duplex.md)。

- 「確認」はsourceで見たもの、「仮定」はまだ確かめていないもの。行番号はcommit `974b1ab`、ESP-IDF v5.5.4、esp32-camera v2.2.0のもの。
- **タッチはfirmwareを書かない。** driverとrobot engineはRubyで、`app.mrb`に入る（`tools/device.rb:70-81`）。appの送信だけで終わる。
- **カメラのfirmwareの書き込みは1回にまとめる。** しきい値、画質、間隔は引数にして、書いた後はappで調整する。

## 1. 画面タッチの設計

**確認したこと**

- **座標**: LCDは`:landscape`でMADCTLが`0x08`（`ili9342.rb:2`、`boot.rb:53`）。公式も`0x08`で、x・yをそのまま使う（`stackchan.cc:42,322-324`）。M5GFXもx 0〜319、y 0〜239、回転なし。変換は要らない見込みで、4隅を押して確かめる。
- **時間**: 6 bytesの読み取りは約81 bitで、100 kHzなら約0.84 ms。頭のタッチは約0.36 ms。50 msごとに両方読んで約1.2 ms、2.4%。`I2C#read`の間、VMは待つ。
- **音**: 音はcore 1のtaskが出すので、I2Cの読み取りでは止まらない。鳴っている間は50 msごとの処理に口とLEDの更新も入る（`ticker.rb:31-34`）。

**形**

- **gem**: `mrbgems/picoruby-ft6336`。`FT6336.new(i2c)`、`#read`は`[x, y]`か`nil`、`#poll`は押した瞬間だけ`[x, y]`を返す（`Si12T#poll`と同じ考え方）。
- **最初の範囲**: 指1本の「押した」だけ。離す、長押し、なぞるは入れない。頭のタッチと同じ意味になり、反応がいちばん早い。
- **DSL**: 先に書いたものが勝つ。範囲を省くと画面全体。

```ruby
bot.on_tap(x: 94..228, y: 80..106) { |r, x, y| r.blink(300) }
bot.on_tap { |r, x, y| r.face(:smile) }
```

- **`Ticker`**: `poll_touch`の隣に`poll_screen`を置く。`rescue`は分け、片方のI2C失敗でもう片方を止めない。
- **controllerへの渡し方**: `touches`の同じ列に`[x, y]`を入れる。頭は今まで通り整数。往復が増えず、押した順も残る。古いcontrollerに届いてもzone名が`nil`になるだけ（`daemon.rb:279-289`）。
- **届くまでの時間**: robotの中の反応は次の50 ms。Macへは1秒ごとのkeepaliveで届く（`link.rb:5,66-70`）。`say`・`tell`・`play`の途中はcontrollerの`on_tap`が呼ばれず、終わってから届く（`daemon.rb:280`）。すぐ反応させたいことは、robotのappに書く。
- **MacとiPhone**: `c.on_tap { |s, x, y| }`を足し、`Session`の状態に`last_tap`を入れて`Mind.situation`へ渡す。`touch listen`は`tap x=… y=…`も出す。

## 2. カメラの設計

```
core 0                                core 1
┌─────────────────────────┐           ┌──────────────────────────────────────┐
│ picoruby_task (VM)      │ 命令      │ cam_task 優先度23 (esp32-camera)     │
│  Ticker 50 ms           ├─────────▶ │  DMA半分ごとにPSRAMへcopy            │
│  Camera#tick            │ (atomic)  │ voice 優先度1  声とstream            │
│   thumbnail 1,200 B ◀───┼───────────┤ camera 優先度0 (新しいtask)          │
│   motion (AOTで直接)    │           │  init→take→40×30→JPEG→return         │
│  camera_part 2,048 B ◀──┼───────────┤ カメラの割り込み (initを呼んだcore)  │
│ NimBLE / controller     │           └────────┬─────────────────────────────┘
└─────────────────────────┘                    │
内蔵RAM: DMA 15,360 B、cam_task 4,096 B        ▼
PSRAM: 画像 153,600 B×1、JPEG 65,536 B、縮小 1,200 B×2、task stack 16,384 B
```

### I2Cを共有できるか: できる

- `picoruby-i2c`は新しいdriver（`i2c_master.h`）で、port 0にbusを作る（`ports/esp32/i2c.c:167-196`、`boot.rb:21`）。
- `pin_sccb_sda = -1`、`sccb_i2c_port = 0`なら、esp32-cameraは今のbusを借りる（`esp_camera.c:195-201`）。止めてもbusは消さない（`sccb-ng.c:147-184`）。公式はport 1を使うので、写し間違えない。
- lockはIDFが1回の送受信ごとに取る（IDF`i2c_master.c:1002-1034,1355-1408`）。別のtaskから呼んでよい。`picoruby-i2c`の関数は共有の`pending`を持つので、VMだけが呼ぶ（`i2c.c:19-21`）。
- sensorを探す順は`0x21`が最初（`sensor.c:4-15`）。答えれば、ほかの番地には触らない。
- **残る心配**: `i2c_reclaim_pins`はlockの外でpinの配線を書き直す（`i2c.c:41-54,72,124`）。同じ値なので害はないと仮定し、C5で失敗数を数える。

### IDF componentの入れ方

- gemの`ports/esp32/*.c`は`picoruby-esp32`の中でcompileされ、`PRIV_REQUIRES`が固定（同`CMakeLists.txt:102-146`）。ここからは`esp_camera.h`が見えない。
- 専用のcomponentを`mrbgems/picoruby-stackchan-camera/idf/stackchan_camera/`に置く。`idf_component.yml`で`espressif/esp32-camera: "==2.2.0"`と`espressif/esp_jpeg: "==1.3.2"`に固定する。
- R2P2-ESP32の`CMakeLists.txt`に、環境変数`R2P2_EXTRA_COMPONENT_DIRS`を`EXTRA_COMPONENT_DIRS`へ足す3行を入れる。`R2P2_BUILD_CONFIG`と同じ形で、StackChanを知らない一般の修正になる。
- `r2p2_build_env`（`tools/device.rb:149`）で渡すので、実機、QEMU、CIの全部に効く。
- `dependencies.lock`はgitignoreされている。`acceptance/lock.yml`に`components:`を足し、build後のversionと`component_hash`を照合する。2.2.0のhashは`0f387314ef24dcb2b2290333c8efeb3377d5916b862efdab7d4609c7b36bb7d3`。

### Kconfig（`build_config/camera.sdkconfig`）

| 設定 | 値 | 理由 |
|---|---|---|
| `CAMERA_DMA_BUFFER_SIZE_MAX` | 16384 | 実際は15,360 bytes（12行×2）。標準の半分で、割り込みは1枚20回 |
| `CAMERA_CORE1` | y | BLEとVMのcoreから離す |
| `CAMERA_TASK_STACK_SIZE` | 4096 | 標準のまま。内蔵RAM |
| `CAMERA_PSRAM_DMA` | n | quadのPSRAMを声と描画も使う。`esp_camera_set_psram_mode`で後から切り替えて比べられる |
| `SCCB_HARDWARE_I2C_DRIVER_NEW` | y | 古いdriverがlinkされると、起動時に`abort`する（IDF`driver/i2c/i2c.c:1730-1739`）。QEMUで分かる |
| `SCCB_CLK_FREQ` | 100000 | 今のbusと同じ |
| GC0308以外で標準がyの15個 | n | OV7670 OV7725 NT99141 OV2640 OV3660 OV3640 OV5640 GC2145 GC032A BF3005 BF20A6 SC030IOT HM1055 HM0360 MEGA_CCM。appを小さくする |

### 内蔵RAMの見積もり（sourceからの計算）

| いつ | 量 |
|---|---|
| 常に（JPEGの表 約8.0 KB、SCCBの表 約2.0 KB） | 約10 KB |
| 動いている間（DMAとcam_task） | 約19.5 KB |
| JPEGを作る間だけ（16行分15,360 Bと1行960 B） | 約16.3 KB |
| 最大の合計 | 約46 KB（今の最低の残りは約110 KB） |

### 動かし方

- **形式**: YUV422、320×240、`fb_count = 1`、`GRAB_WHEN_EMPTY`。1枚取って返すまで次を撮らないので、PSRAMの負担が減る。Yだけを平均すれば40×30になる。`xclk_freq_hz`は割り算に使われるので、pinがなくても20,000,000を入れる（`ll_cam.c:356`）。
- **優先度**: 自分のtaskは0。声（1）が待っている間だけ動く。I2SのDMAは24 kHzで60 ms分（6×240）しかないため。
- **初期化**: 固定の待ちだけで190 ms、registerの書き込みが約250回で約70 ms。VMから呼ぶとBLEが止まるので、taskで行い、VMは`state`を見る。
- **C module** `StackchanCamera`: `start`、`state`、`stop`、`thumbnail`、`shoot(quality)`、`jpeg_size`、`jpeg_part(at, size)`、`report`。
- **dRuby**: `camera_start`、`camera_stop`、`camera_shoot`、`camera_part(at)`、`camera`。
- **転送**: 1回2,048 bytes。180 bytesずつで12個の通知になる。NimBLEのbufferは36個で、足りないと黙って捨てられる（`ble_peripheral.c:146-148`）。4,096 bytesの上限は要求側だけのもの（`drb-ble.rb:27,60`）。
- **動きの計算**: `StackchanAot.motion(prev, now, threshold) -> Integer`。入口の型はInteger・Float・bool・Stringだけなので、`量*65536 + x*256 + y`で返す。全体の明るさの変化は、平均を引いて消す。首を動かした後800 msは無視する。
- **見えるようにする**: 画面の右上に赤い点を出す。顔の描き直しはこの場所を消さない（`face.rb:116-122`）。LEDは1個を赤に固定し、`show`で最後に重ねる。
- **残さない**: flashに書かない。`stop`でJPEGと縮小画像を0で消し、P1_0を0にしてsensorをresetに保つ。最後の要求から30秒で自動で止める。

## 3. 作業の順番

共通の検査は`bin/picorake test`と`bin/picorake test:host`の全件pass。

### P0 robot→Macの速さ（測定ずみ）

毎秒約30 KB。約2.9 KBの返事と短い返事を交互に8回ずつ送らせ、中央値の差が約0.09秒。timeoutは0回。320×240のまま進める。測り方は、公開していない長い名前を`stackchan remote`で呼び、名前の入ったerrorの返事を受け取るもの（`drb-ble.rb:92`）。

### T1 FT6336のgem（host）

- **file**: `mrbgems/picoruby-ft6336/{mrbgem.rake,README.md,mrblib/ft6336.rb,sig/ft6336.rbs,test/ft6336_test.rb}`、`test/fake_i2c.rb`（複数bytesを返せるようにする）、`test/picotest/harness.rb:24`、`tools/device.rb:72`、`.rigor.dist.yml`。
- **先に書くtest**: `01 01 3F 00 EF 00`→`[319, 239]`。押し続けは1回だけ。離すと次が出る。上位4 bitは捨てる。I2Cの例外はそのまま出る。
- **手順**: testを書く→`read`→`poll`→gemの一覧2か所に足す。
- **確認**: `SUITE=ft6336 bin/picorake test`。**合格**: 全件pass、rigorの新しい指摘0。
- **失敗したら**: fakeとdriverを直す。実機へ進まない。

### T2 engineとDSL（host）

- **file**: `stackchan-robot/{boot,builder,ticker,remote,peripheral}.rb`、`stackchan-robot.rb`、`apps/robot/app.rb`、`test/robot_tables.rb`、`test/device/{ticker,robot_dsl,robot_run,app}_test.rb`。
- **先に書くtest**: 50 msごとに1回だけ読む。画面が失敗しても頭は読む。範囲は先勝ち。`touches`が`[0, [10, 20]]`の順を保つ。声の途中でもhandlerが動く。
- **手順**: `Boot`は`Si12T`の後に`FT6336.new`を置く（失敗したら`nil`）。**新しい`puts`は足さない**（起動時に落ちる既知の問題のため）。`remote screen`を足し、`<screen:reads:N,fails:N,taps:N,x:N,y:N,slowest_us:N>`を返す。
- **確認**: `SUITE=device bin/picorake test`の後に`bin/picorake r2p2:qemu_check`。**合格**: 全件passとQEMUのPASS。
- **失敗したら**: QEMUのlogで直し、実機に送らない。

### T3 controllerと2つのapp（host、Simulator）

- **file**: controller gemの`{builder,daemon,session,mind,cli}.rb`、`stackchan-controller.rb`、`sig/`、`apps/mac/app.rb`、`apps/ios/app.rb`、`test/pc/{controller_dsl,cli_dispatch}_test.rb`、`test/sidecar/`。
- **先に書くtest**: `[10, 20]`が`on_tap`だけを、整数が`on_touch`だけを呼ぶ。`touch listen`が両方を数える。
- **手順**: 振り分け→`on_tap`→`last_tap`→CLIの順に足す。
- **確認**: `SUITE=pc bin/picorake test`、`stackchan-apple-simulator`。**合格**: 全件pass。
- **失敗したら**: SimulatorはHANDOFFにある既知の起動不良と分けて見る。app側ならhostのtestに戻す。

### T4 実機でタッチ（appの書き込み1回、firmwareなし）

- **手順**: `pc:vm_build`→`pc:app_bundle`→`pc:up`の後、`stackchan-device-app`でappを送る。4隅、顔の左右、中央を3回ずつ、計21回押す。次に`tell`の途中で10回押す。
- **確認**: `stackchan touch listen --count 21 --timeout 120`、`remote screen`、`remote voice`、`remote stack_free`。
- **合格**: 21回中20回以上届く。4隅は端から40画素以内。`fails:0`、`slowest_us`が3,000以下、`late:0`、`stack_free`が3,500以上（今は3,668）。
- **失敗したら**: 取りこぼしは周期を20 msにする。座標が逆なら`FT6336`で変換する。起動しなければ前のappに戻す。

### C1 動きのkernel（host）

- **file**: `aot/kernels/motion.rb`、`aot/test/motion_test.rb`、`lib/aot_kernels.rb:7`、`build_config/{esp32-stackchan,picoruby-aot-host}.rb`、`bench/aot_ab.rb`。
- **先に書くtest**: 同じ画像は0。左の四角が動くとxが20未満。全体が20明るくなっても0。長さ違いは0。
- **手順**: Rubyで書く→`ENTRIES`と`spec.kernel`に足す→host用にcompileして比べる。
- **確認**: `SUITE=aot bin/picorake test`、`bin/picorake aot:host`の後に`bench/aot_ab.rb`。**合格**: Rubyとcompile後の値が同じ、2枚の入力が4,096 bytes以内。
- **失敗したら**: spinelが受けない書き方を`while`と整数だけにする。

### C2 カメラのC（host）

- **file**: `mrbgems/picoruby-stackchan-camera/{mrbgem.rake,include/stackchan_camera.h,include/stackchan_camera_port.h,src/stackchan_camera.c,src/mruby/stackchan_camera.c}`、`test-host/camera_test.rb`、`test-host/fixtures/camera_player.c`。
- **先に書くtest**: YUVの市松模様が決まった40×30になる。JPEGを2,048 bytesずつ読んでつなぐと元と同じ。範囲外は空。64 KBを超えたら失敗と報告。撮影中の`stop`で画像が消える。`start`を2回呼んでも1つ。
- **手順**: `stream_test.rb`と同じく、Cをそのまま`cc -Wall -Werror`でcompileする。portの偽物は固定の画像を返すだけにする。
- **確認**: `bin/picorake test:host`。**合格**: 全件pass。**失敗したら**: C3へ進まない。

### C3 buildに入れる（QEMUまで）

- **file**: gemの`idf/stackchan_camera/{CMakeLists.txt,idf_component.yml,stackchan_camera_port.c}`、`build_config/{esp32-stackchan.rb,camera.sdkconfig}`、`tools/device.rb`（`:32`、`:103-114`の絶対path対応、`:149`）、`lib/qemu_gate.rb`、`acceptance/{lock.yml,runner.rb}`（`FIRMWARE_INPUTS`と照合）、`test-host/{acceptance,qemu_gate}_test.rb`、R2P2-ESP32の`CMakeLists.txt`。
- **先に書くtest**: component hashが違うとacceptanceが止まる。QEMUのprobeが`StackchanCamera.report`を呼ぶ。
- **手順**: 先に空のcomponentだけでbuildする（`EXTRA_COMPONENT_DIRS`の中のmanifestが読まれるかは仮定）。次にesp32-camera、最後にportを足す。
- **確認**: `bin/picorake r2p2:qemu_check`、`bin/picorake r2p2:build`、`gh workflow run firmware.yml`。
- **合格**: QEMUのPASS、CIが緑、appが3,850,000 bytes以下（今は3,670,304、区画は4,194,304）。
- **失敗したら**: manifestが読まれなければ、`build/`にshaで取得して渡す。大きすぎればsensorの設定とlink mapを見る。

### C4 RubyのAPIと写真（host）

- **file**: `stackchan-robot/camera.rb`（新規）、`stackchan-robot/{boot,builder,handle,remote,ticker,peripheral}.rb`、`stackchan-robot.rb`、`mrbgems/picoruby-stackchan-led/mrblib/stackchan-led.rb`、`stackchan-controller/session.rb`と`sig/session.rbs`、`apps/{mac,ios,robot}/app.rb`、`test/fake_stackchan_camera.rb`、`test/device/camera_test.rb`、`test/pc/photo_test.rb`、`test/picotest/harness.rb`。
- **先に書くtest**: 開始で赤い点とLED、停止で消える。30秒で自動停止。`Session#photo`が全部をつなぐ。途中で切れても次は最初から撮れる。写真の合間に別の命令が入る。
- **手順**: `start`はP1_0を0→10 ms→1（`0x03`は`0b10000010`→`0b10000011`。LCDのresetのbitは1のまま）。`photo`は最初の1秒を捨てて露出を待つ。Macは指定pathへ、iPhoneは一時fileへ書き、認識したら消す。
- **確認**: 共通の検査と`r2p2:qemu_check`。**合格**: 全件passとPASS。**失敗したら**: 書き込みに進まない。

### C5 実機（firmware書き込み1回、持ち主のOKが要る）

`/stackchan-device-acceptance`で1回書き、次を全部答える。`remote camera`は`<camera:状態,error:…,init_ms,frames,dropped,frame_ms,jpeg_ms,jpeg_bytes,stack_free,internal_free,internal_least>`を返す。

| 問い | 合格 |
|---|---|
| sensorが見つかり、I2Cが混ざっても壊れない | 開始と停止を20回、`error`なし、`screen`の`fails:0` |
| 写真 | Macで開け、上下左右と色が正しい |
| JPEG（画質60） | 20 KB以下、静かな時400 ms以下、声の間1,000 ms以下 |
| 転送 | 10 KBで3秒以下 |
| 声と同時（声5回、stream 3回） | 全部`late:0` |
| 内蔵RAM | 動作中の最低が55 KB以上。停止後は開始前との差1 KB以内 |
| 動きの計算 | 直接呼びとmulticoreの両方を測る。直接が2 ms以下 |
| VMのstack | 3,500以上 |

**失敗した時の戻り先**（まず書き直さずに引数で切り分ける）

- `late`が出る: 間隔を200 msから500 msへ、次に`psram_mode`を切り替える。
- 色がおかしい: YUVの順を疑い、保存したJPEGでhostで再現する。
- sensorなし: `error`でI2CとIDのどちらかを見分ける。
- 直すfirmwareは、原因をhostかQEMUで再現してから、改めてOKをもらう。

### C6 動いた方を見る（appだけ）

- **file**: `apps/robot/app.rb`、`test/device/app_test.rb`。
- **先に書くtest**: xが左ならrobotの正しい向きへ1回だけ首が動く。800 msは次を無視する。
- **手順**: `bot.on_motion { |r, x, amount| }`を使い、向きとしきい値を実機で決める。
- **確認**: `stackchan-device-app`で送り、左右に10回ずつ手を動かす。**合格**: 20回中16回以上が正しい向き。静かな1分で誤反応1回以下。
- **失敗したら**: しきい値と間隔をappで変える。

### 書き込みのまとめ

| 書き込み | 入るもの |
|---|---|
| なし | P0、T1〜T3、C1〜C4 |
| appだけ | T4、C6 |
| firmware 1回 | C1〜C4をまとめてC5 |

マイクの両方向I2Sは、このfirmwareに混ぜない。`late`が出た時に、原因を分けられなくなるため。

## 4. 危ない所と、いちばん安い確かめ方

| 危ない所 | 確かめ方 | 段 |
|---|---|---|
| 通知が黙って消える | 写真を20枚送り、届いた大きさを比べる | C5 |
| 短いtapを50 msで取りこぼす | 21回押して数える | T4 |
| 起動codeの変更で起動しなくなる | `puts`を足さない。QEMUはI2Cを含む起動本体を見ないので、実機は1回で判断し前のappに戻す | T4 |
| 古いI2C driverが混ざって`abort` | QEMUの起動log | C3 |
| componentの版が勝手に変わる | `component_hash`の照合 | C3 |
| appが区画に入らない | buildの大きさだけ見る | C3 |
| 初期化中にVMのI2Cが壊れる | 開始と停止20回と`fails` | C5 |
| PSRAMの取り合いで音が途切れる | 声5回とstream 3回の`late` | C5 |
| 首の動きを人の動きと間違える | 首だけ動かして反応を数える | C6 |

## 5. 持ち主が決めること

1. **動きの計算をcore 0で直接呼んでよいか。** 勧めは「よい」。1,200画素と小さく、multicoreは起動すると内蔵RAMを約41 KB使う（4つ×8,192 bytesとstack 8,192 bytes）。kernelは両方に入れ、C5で測って決め直せる。`picoruby-multicore`はマイクのために残す。
2. **カメラは、頼まれた時だけ動かすか。** 勧めは「頼まれた時だけ、30秒で自動停止」。人が来たら起きる機能は常時動作が要るので、C5の数字を見てから決める。
3. **C5のfirmware書き込み1回と、R2P2-ESP32の`claude/stackchan-4.1.0`への3行のpushをしてよいか。** 勧めは「C3とC4が全部passした後に、まとめて1回」。

## 6. 仮定のまま残していること

- AW9523のP1_0がカメラのresetであること（CoreS3の公式docのpin表。実機では未確認）。
- 1秒あたりの枚数、JPEGの大きさと時間、画質60で足りること。
- PSRAMに置いたstackから`esp_camera_init`を呼べること（声のtaskは同じ置き方で動いている）。
- esp32-cameraの行番号はmaster `823cf9d`のもの。v2.2.0との差はtest file 1つだけと確認した。
