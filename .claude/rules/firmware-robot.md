---
paths:
  - "build_config/esp32-*"
  - "mrbgems/picoruby-stackchan-robot/**"
  - "mrbgems/picoruby-stackchan-led/**"
  - "mrbgems/picoruby-si12t/**"
  - "mrbgems/picoruby-ft6336/**"
  - "mrbgems/picoruby-es7210/**"
  - "mrbgems/picoruby-stackchan-sound/**"
  - "mrbgems/picoruby-stackchan-camera/**"
  - "mrbgems/picoruby-stackchan-board/**"
  - "mrbgems/picoruby-aw88298/**"
  - "apps/robot/**"
  - "aot/**"
---

# Firmware・Robot Engine・CoreS3ハードウェア制約

## Firmware・Gem・AOT・Robot構成

- **Firmware構成**: R2P2-ESP32とpicorubyは本家のcommitを無改造で使い、fork・patch・build中の書き換えをしない。gem一覧は`build_config/esp32-stackchan.rb`にあり、`lib/idf_components.rb`が、本家の`picoruby-esp32` componentへのsymlinkの中に本家のbuild configの名前で置き、`COMPONENT_DIRS`でESP-IDFに渡す。LCD/PY32/servoのgemは`conf.gem github:`でfetchし、AOT kernel・`picoruby-multicore`はgem dirで入れる。R2P2-ESP32は並ぶgemの`ports/esp32/*.c`と`ports/common/*.c`をIDF componentでcompileする。
- **数値表現の一致**: firmwareは`MRB_INT32`+`MRB_WORD_BOXING`+`mruby-bigint`。R2P2-ESP32の`CMakeLists.txt`が同じdefineでCをcompileするため、この3つはconfigと揃える。31bit超のIntegerはheap objectになる。本家に足りない物は、先に要るかをQEMUかhostで測り、要る物だけをこのrepoのmrbgemで受ける。
- **切断の知らせ**: 本家の`picoruby-ble`のesp32 portは、peripheralの切断を同じ中身で続けて2回届ける。`LinkLoop`が2回目を捨てる。
- **Marshalと小数**: picoruby 09dbb9dの`Marshal.load`は、1つの値の中で日本語や2進dataの後ろにある小数を読み違える（後の本家で直っている）。DRbで返すHashやArrayにその形を作らない。
- **task watchdogとidle task**: R2P2-ESP32の`main_task.rb`は最初に`Watchdog.disable`（`esp_task_wdt_deinit`）を呼ぶ。ESP-IDF v5.5.4の`esp_task_wdt_reset`は、`p_twdt_obj`がNULLかをlockの外で見てから使うため、もう1つのcoreのidle taskが同時にこれを呼ぶと、起動中に`LoadProhibited`（`EXCVADDR 0x00000004`）で再起動する（QEMUで600回に1回ほど）。`build_config/cores3.sdkconfig`でidle taskを登録しない。
- **32 bitを超えるInteger**: `mruby-bigint`は既定で、演算1回ごとに2 KBの作業場を`picoruby_task`の8 KBのstackに取る。GCと重なるとstackが溢れて再起動するため、`MRB_BIGINT_POOL_SIZE=0`でheapに置く。`Machine.uptime_us`は起動から36分で32 bitを超えるので、loopの時計には`Machine.board_millis`（25日）を使う。`r2p2:qemu_check`が、32 bitを超えた計算のstackを測って見張る。stackが溢れると`CONFIG_FREERTOS_WATCHPOINT_END_OF_STACK`がその場で止め、呼び出し列をserialに出す。
- **Pure Ruby driver gems**: `stackchan-led`・`si12t`・`ft6336`・`es7210`・`aw88298`・`drb-ble`・`stackchan-robot`は`tools/device.rb`が`app.mrb` compile時にappの前へ連結する（先頭にappのtop-level `require`を置く）。
- **AOT kernels（`aot/kernels/*.rb`）**: spinelでcompileしてfirmwareに入れる。kernelは`module StackchanAot`の`def self.` method。`glyph16`と`motion`をcore 0のVMがrobot gem経由で呼ぶ。gemはspinel-mrbgemが書く。手順と制約は`aot/README.md`。
- **声（`mrbgems/picoruby-stackchan-sound`）**: 文→1文ずつのアクセント付きの片仮名の読み（picoruby-yomiの`yomi_next`）→16 kHzのPCM（rubymiottsのmio-hyo）→I2Sを、core 1の専用FreeRTOS taskが最後まで行う。VMは`StackchanVoice.start`・`state`・`report`だけを呼ぶ。`engine/mrbgem.rake`が`aot/c-mrbgem.pin`のc-mrbgemで2つのlibraryをbuild時に取得して包む（buildする機械に`clang`が要る）。2つともPicoRubyのmrbgemを持つが、計算がVMの中になるので使わず、CのAPI（`src/yomi.h`と`src/speak.h`）を声のtaskから呼ぶ。文と、読みと声の作業場（約26 KB）、16 KBのtask stackはPSRAMに置く。`'`（下がり目）と`/`（切れ目）は`yomi_next`の返したまま`hyo_speak_say`へ渡し、間で書き換えない。辞書は`yomi-l`（20万語、661 KB）。どの文も話す: 辞書に無い漢字は1字ずつ読み、絵文字などの音の無い字は休みになる。声が断った文だけを飛ばし、`remote voice`の`error`に`reading <番号>`を出す。libraryの重み・辞書・生成物はcommitしない。gemのCの初期化関数名は`-`を`_`に替えて作られるので、包んだengine（`picoruby-stackchan_voice`）と外側のgemは、`-`と`_`の違いだけの名前にしない（片方の初期化が黙って捨てられる）。
- **taskの判断はRuby（`mrbgems/picoruby-stackchan_logic/kernel/*.rb`）**: 耳・stream・カメラのtaskが何をするかを決める部分は、spinelでcompileしたRubyにする。Cに置くのは、48 kHzのringとFIR（`stackchan_duplex.c`）、割り込み、ESP-IDFとlibraryの呼び出しだけ。taskの作成・待ち・割り込みからの起床・lockは`picoruby-multicore`の`multicore_task.h`に任せ、このrepoでFreeRTOSのtaskやmutexを直接作らない（`multicore`の計算用の表は使わないので`spec.no_kernels`）。libmrubyに入る`src/*.c`からはこのheaderが見え、`ports/esp32/*.c`からは見えないので、耳と声のtaskは`src/stackchan_tasks.c`で作る。taskはspinel-mrbgemのtyped entry（`stackchan_logic_StackchanLogic_*`）を直接呼ぶ。実体は1つで、同時に1か所からしか呼べないので、`STACKCHAN_ASK(bufferかNULL, entry(引数))`で呼ぶ（lockを取り、例外を数え、lockを返す）。Stringを返すentryだけは、写し終わるまで`stackchan_desk_open`と`stackchan_desk_close(戻り値)`で挟む。反響の除去、FIR、JPEG、待ちはlockの外で行う（VMもこのlockを待つため）。bufferは起動時に作る`IO::Buffer`に置き、Cのmemoryとは`stackchan_desk_take`/`give`で写す。Stringを毎回作るとGCまで内蔵RAMに溜まる。内蔵RAMを使わないよう、16,384 Bを超える`IO::Buffer`（mallocがPSRAMに置く。ちょうど16,384 Bは内蔵RAM）にまとめ、spinelの実行環境の固定領域（1つ約18 KB）は`lib/external_bss.rb`がPSRAMへ移す。Rubyの例外は`remote hear`の`raised`で数える。Integerは32 bitで、溢れるとraiseするので、二乗の和は上下に分けて足す。`test-host/logic_library.rb`が同じRubyをhost用にcompileし、`ear`・`stream`・`camera`のtestにlinkする。
- **stream（`mrbgems/picoruby-stackchan-sound/src/stackchan_stream.c`）**: PSRAMの32 KBのringにVMが書き、声と同じcore 1のtaskがADPCMを戻して再生のringへ書く。VMが描画で詰まっても音は途切れない。部品に触らないCは`test-host/`の`stream`・`duplex`・`ear`・`dma_clock`・`camera`のtestがそのままcompileして動かす。
- **音に合わせた動き（`SoundMotion`）**: 割り込みがDMAに入れたPCMの大きさを、DMAに溜まる分だけ遅らせて`StackchanStream.level`（0〜100、最近の最大に対する比）に出し、`Ticker`が口とLEDを動かす。鳴り終わると元の顔と光に戻す。
- **声の音量**: mio-hyoは大きな振幅で合成するので、`Voice::LOUDNESS`（千分率）で絞る。
- **I2S（`idf/stackchan_sound/stackchan_line.c`）**: `esp_driver_i2s`が要るので、IDF componentとしてcompileする。 録音と再生を1回の`i2s_new_channel`で48 kHzで開き、閉じない。声（16 kHz）とstream（8 kHz）は`stackchan_voice_port_write`が48 kHzに直す。DMAのbufferは割り込みの中で埋め、再生のringが空なら無音を入れる。鳴らした音と録った音はbufferの番号で置き、番号が同じなら同じ時刻になる（`src/stackchan_duplex.c`）。`minishibakobo/picoruby-i2s`は同じI2S_NUM_1を使うので、robotには入れない。
- **耳（`src/stackchan_ear.c`）**: core 0の専用taskが、録音から自分の声を消し（`aec/`のesp-sr）、話し声を判定し（`picoruby-stackchan_logic`の`barge.rb`）、ADPCMでPSRAMに溜める。反響の除去は1つのcoreの3〜9割を使い、声の合成も重い（mio-hyoの割合は実機で未測定）ので、同じcoreに置かない。優先度は、core 0がBLE（20以上）、VM 2、耳1、core 1が声2、カメラ1。VMはR2P2-ESP32が1で作り、`stackchan_line_open`が2に上げる。耳をVMより上に置くと、VMは反響の除去の残りの時間でしか進まず、同じにすると、VMはI2Cの1回ごとに次のtick（10 ms）まで起きない。耳は録音が110 ms溜まった時だけVMと同じ2になり（`rank`）、ringの170 msを超えた分は捨てて`ear_drop`に数える。I2Sは声のtaskが開くので、割り込みはcore 1に来る。自分の音の消し残りは、鳴らした音との相関（`compare`）と、学んだ消し残りの割合（`learn_leak`）で声と区別する。相関は、大きな音が残った時だけ、標本を1つおきに読んで計算する。I2Cに触るのはVMだけなので、ES7210の開始と停止はRuby（`Ear`）が行う。
- **esp-srとFFT**: `aec/mrbgem.rake`が必要なobjectだけをsha256で固定して取得し、`libmruby.a`に入れる。この中の`recip0.s`とFFTのSIMD命令（`EE.FFT.*`）をQEMUは持たないため、QEMUで確かめるのは準備と片付け（`StackchanAec.rehearse`）までで、反響を消す計算は実機でしか動かない。
- **カメラ（`mrbgems/picoruby-stackchan-camera`）**: 撮影の順番と縮小は`picoruby-stackchan_logic`のRuby、esp32-cameraの呼び出しは`idf/stackchan_camera`のIDF component。ESP-IDFは`COMPONENT_DIRS`でこれを受け取る。設定は`build_config/camera.sdkconfig`、版は`check/lock.yml`の`components`で照合する。sensorのresetはAW9523のP1_0。taskの優先度は1にする。idleと同じ0では、I2Cの1回ごとに次のtick（10 ms）まで起きず、その間I2Cのlockを放さない。約250回の書き込みをESP32のQEMUで測ると、0で約3秒、VMのI2Cは最長2.3秒止まり、1で0.11秒と0.07秒。動きは縮小画像2枚を`StackchanAot.motion`で比べる。
- **Robot app（`apps/robot/app.rb`）**: `require`列と`StackChan.robot do |bot| … end.run` 1つだけのDSLファイル。`$`・トップレベル`@`・定数は置かない。
- **Robot engine（`mrbgems/picoruby-stackchan-robot`）**: `Robot#run`は`serve(Boot, Peripheral)`で、`sleep_ms 5000`→boot→`sleep_ms 3000`→peripheral→`on_boot`→advertiseの順に進み戻らない（順序は`test/device/robot_run_test.rb`が固定）。class bodyでdevice定数（`ILI9342`/`I2C`/`BLE`等）を読まない。例外は`peripheral.rb`の`< BLE`のみで、host device suiteはこの1ファイルを読まない。

## CoreS3ハードウェア（ESP32-S3 / 16MB Flash / 8MB Quad PSRAM）

- デバイス: ILI9342 320x240、WS2812x12、AXP2101 PMIC、AW9523+PY32 IO expander、BMI270+BMM150、LTR-553、GC0308、フィードバックサーボx2、Si12T頭タッチ3 zone、AW88298+1W speaker、PCF8563 RTC、microSD、NFC。
- ピン配置と初期化順の一次情報源は公式ファームウェア`~/dev/src/github.com/m5stack/StackChan`（`firmware/main/hal/board/`、`hal/drivers/`）。読み取り専用で書き込まない。

### cold-boot初期化順（LCDとWS2812を確実に出す順）

system I2C（SDA=12 / SCL=11）で:
1. **AXP2101 @0x34**: `0x97 0x69 0x30 0x90 0x94 0x95 0x27 0x99`を全部書く（`0x90=0xBF`だけではbacklightが立たない）。
2. **AW9523 @0x58**: P0 output `0b00000111`（WS2812 5V rail）、P1 `0x81 → 20ms → 0x83`（LCD reset）。レジスタ順序はP0→P1→CONFIG_P0→CONFIG_P1→GCR→LEDMODE_P0→LEDMODE_P1。
3. **PY32**: GPIO0（VM_EN）HIGH+200ms、GPIO13（WS2812 data）push-pull。`refresh_leds`はread-modify-write。
4. **ILI9342**: `rst_pin`/`bl_pin`はexpander経由のため未配線GPIOを渡す。
5. **BLE起動前yield**: cold-boot後に`sleep_ms 3000`で必ずyieldしてから`BLE.new`→`start`する（yieldしないとlogは正常でもRFにadvertisingが出ない）。

### デバイス固有の破壊的トラップ

- `mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot/boot.rb`のPY32 init区間の`puts`（`# REQUIRED FOR PY32 COLD-BOOT`マーカー）は**削除禁止**（bytecode layout依存のcrashを抑えている）。
- **デバイス側に一時的な`puts`を足さない**: cold bootで`Loading app.mrb`直後にGuru Meditationのboot loopへ入ることがあり、USB CDC再列挙でesptoolも繋がらなくなる。復旧は人間によるUSB抜き差しのみで、抜き差し直後の1回しかesptoolが通らない。
- **SPI転送上限4092B**: `picoruby-spi`のESP32 portは`max_transfer_sz`未指定+DMA有効でbusを作るためDMA descriptor 1個分で頭打ちになり、超えると`IOError: SPI write failed`（host fakeでは再現しない）。
- **`picoruby-uart`**: unitは`:ESP32_UART0..2`、`write`はStringのみ、`read`はtimeoutを無視するため`readpartial`でpollする。
