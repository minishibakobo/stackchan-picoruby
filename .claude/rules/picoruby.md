---
paths:
  - "mrbgems/**"
  - "apps/**/*.rb"
  - "pc/**/*.rb"
  - "aot/**/*.rb"
  - "test/**/*.rb"
---

# PicoRuby規約と実測済みVM制約

## mrbgem構成と参照先

- コードとファイル配置は[picoruby/picoruby](https://github.com/picoruby/picoruby)のmrbgemsを手本にする。
- gemは`mrbgem.rake`+`mrblib/<gem>.rb`（+`mrblib/<gem>/*.rb`）+`test/*_test.rb`。例外は`stackchan-robot`（`test/device/`）と`stackchan-controller`（`test/pc/`）。
- `mrblib`内でsiblingを`require`しない（buildが全部bundleする）。cross-gemの`require 'ble'`等だけ書く。
- on-deviceの`require`名はgem名から`picoruby-`を落としたhyphen形（例: `require 'py32-io-expander'`）。
- テストはpicotest（`Picotest::Test`サブクラス、`test/*_test.rb`）。CRubyのtest-unitは`test-host/`のみ。
- 仕様不明時は`chiebukuro_query_ruby_knowledge`→無ければ`vendor/R2P2-ESP32/components/picoruby-esp32/picoruby`を読む。「禁止メソッド」を推測で決めない。
- 複数portを持つgem（`picoruby-ble`のrp2040とesp32等）の従portは`include/*.h`の契約にconformすることだけを行う。主portに無いログ・説明コメント・観測性の上乗せを置かない（既存分も消す）。契約自体の是非や主port・共有層への論評は範囲外。従portが既存契約を自分の中で守れていない箇所の是正は行う。

## 実測で確認済みのCRubyとの差

- **FreeRTOS 8KB task stackとC-yieldネスト**: mruby VMを回すFreeRTOS taskのstackは8KB。Cからblockをyieldする構文（`Array.new(n) { }`、`String#dup`等）はVMを1段ネストして約3.1KB積む。描画・BLEの深い経路は`while`とC実装メソッドで書く。症状は`stack overflow in task picoruby_task`のboot loopで、hostでは再現しない。
- **例外によるstack消費**: 1回の`raise`+`rescue`はVMを1段重ねる（picoruby 09dbb9dの`mrb_vm_exec`のframeは976 B。空きは`StackchanBoard.stack_free`で測る）。tickとBLEの経路で`raise`を流れの制御に使わない（`DRbBle::Responder#feed`は長さ付きメッセージを切り出し揃ってから読む）。
- **`String#[]=`の計算量**: 差し込み先の全長に比例する。大きなbufferに行ごとに差し込まない（hostでは見えにくい）。
- **C関数境界の内側ではtaskが切り替わらない**: Cが`mrb_funcall`で呼んだmethodの中の`Task.pass`は`can't pass across C function boundary`をraiseし、`sleep_ms`は他のtaskを進めない。MacのBLE通知はscheduler入口でしかevent queueに移らないため、その中で返事を待つと3sでtimeoutする。Rubyの`__send__`から`method_missing`に入る経路は切り替わる。
  - DRbのfrontを名前で呼ぶ時は`DRb.send_message`を使う（`Central#call_front`）。
  - 名前で呼ばれる側（iOS/watchOS bridgeが呼ぶcontroller、`DRbBle::Responder`が呼ぶrobotの`Remote`）は、その名前を実methodとして定義する（`Controller#define_action`、`Remote#define_handler`）。robotではC関数呼び出しがVMをもう1段積む。
  - hostでは`Task.pass`するradio（`test/pc/passing_radio.rb`）と`Task.pass`するhandler（`test/device/drb_channel_test.rb`）で回帰検出する。
- **controllerコードが載るVMの差**: Mac VMには`Mutex`・`Thread`・`system`があるが、host test VMには無い（iOS・watchOSのVMはgemを個別に並べる）。controllerは`Task`と`Task::Queue`で書く。drbはkwargs（Hash引数）もremote blockも運ばない（pollする）。
- **`Task`は`close`するまで消えない**: mruby-taskのGCは終わった（`:DORMANT`の）taskも全部markし、task自身も`mrb_gc_register`で守られているため、参照を捨てても`Task#close`まで回収されない。blockが閉じこめた変数（音声clip等）も残る。終わったtaskは、値を読んだら（読まないなら`:DORMANT`を見てから）`close`する。robotでは1 clipごとに約46KBずつ減り、1MBのheapは15 clipほどで尽きて`NoMemoryError`でVMが終わる。hostの`ObjectSpace.count_objects[:T_DATA]`で回帰検出できる。
- **`Task.new`の`self`**: `Task.new`のblockは`self`がトップレベルの`main`で走る。block内で使うreceiverやinstance変数は先にlocal変数へ取ってから渡す（`Daemon#start_tick`）。
