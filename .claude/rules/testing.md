---
paths:
  - "test/**"
  - "test-host/**"
  - "theorems/**"
  - "lib/job_pool.rb"
  - "spec/**"
  - "Rakefile"
  - "bin/picorake"
  - "tools/*.rb"
  - ".rigor*"
  - ".github/**"
---

# テストHarness・型検査・CI規約

## picotest Suite注入の仕組み

- **device suite（`test/device/`）**: `test/picotest/harness.rb`（suiteの一覧は`suites.rb`。mutationもこれを読む）がfakes（`test/fake_*.rb`）+stub（`test/picotest/stubs.rb`）+robot gemのmrblib（`peripheral.rb`除く）+scservo source+`apps/robot/app.rb`をhost VMに注入する。appはCRuby側でprismがtop-level `require`を落とし、`RobotApp.robot`に包み、`StackChan::Robot#run`をself返却stubに差し替えて読ませる（`test/device/app_test.rb`がfakeにwireして検証）。`picoruby-drb`はmrblibをsource注入、AOT kernelは`aot/kernels`のRubyを注入。
- **pc suite（`test/pc/`）**: `mrbgems/picoruby-stackchan-controller`のmrblibと`apps/mac/app.rb`をそのままsource注入。`apps/ios/app.rb`/`apps/watchos/app.rb`は各testが`App`定数名だけ変えて`load`。`test/pc/stubs.rb`（偽の`FoundationModel`を含む。`Mind`とiOS appのAI返答が使う。会話や感想の`Session`の動きは、test fileの中の小さい`StackChan.controller`で見る）+`FakeRadio`（切断・拒否模擬）/`FakeRobotRadio`+時計注入で回す。`PICOTEST_VM=`で別VM指定可。
- **CRuby runnerとhost VMの二重読み込み**: picotest runnerはCRubyでtest fileを`load`して`Picotest::Test`サブクラスを列挙し、classごとにhost VM scriptを生成するため、test fileとstubはCRubyでも読める形を保つ。host VMは実物の`Task`を持ち`DRb`を持たないため、harnessが`picoruby-drb` mrblibをsource注入し、`Task` stubは`unless Object.const_defined?(:Task)`で囲んでhost VM実物を残す。
- **mac suite（`test/mac/`）**: `Dictation`と`pc/stackchan-pico/app/mac_sound.rb`だけをsource注入し、本物の`sleep_ms`と本物のshell commandで動かす（pc suiteの`sleep_ms`は時計を進めるだけの偽物なので、外のcommandの終了を待つcodeはそこで回せない）。picotestは注入sourceを1本のscriptに埋め込むため`__FILE__ == $0`が真になる。

## どこに書くか

- **1つの振る舞いは1か所で確かめる**: 呼び出しの仕方、待ち、errorの返し方のような共通の動きは、それを持つclassのtestに書く。app（`apps/*/app.rb`）のtestは、そのappだけが決めること（ボタン、文言、色、角度）に限る。
- **静的な規律は`test-host/source_rules_test.rb`**: コメント禁止、Rubyのwarning、testの外から使われない定義、文書が名指しするfileとtaskの実在、shell scriptの構文。人が読んで守っていた規律が破れたら、ここへ1件足す。
- **testの効き目**: 行が実行されただけでは足りない。codeを1か所変えて、どのtestも落ちなければ、値まで見るtestを足す。`GEM=<名前> tools/mutation_box.sh`が、`README.md`「Tests」の表のgemについてこれを全部の行で試し、どのtestも落ちなかった変更を並べる（先に`bin/picorake mutation:build`）。間違ったcodeを動かすので、`mutation:run`を直接は流さず、必ずこのcontainerの中で流す。見終わった、残る変更とその理由は`docs/mutation.md`に置く。意味の無い変更（`@x = nil`を`nil`にする、上書きされる初期値を変える等）も残るので、0件は目標にせず、`bin/picorake test`にも入れない。

## Golden・依存VM・Rigor・CI

- **face geometry golden**: `spec/golden/face_<name>.dump`。意図した変更時のみ`bin/picorake face:register_golden FACE=<name>`で更新。
- **`picoruby-scservo`**: firmware buildがfetchする。build前は`SCSERVO_RB=`でcloneを指す。
- **host VM build分離**: host VMは`vendor/R2P2-ESP32/components/picoruby-esp32/picoruby/build/host-picotest`に建ち、R2P2-ESP32自身の`build/host`と分離している。全suiteが`uninitialized constant Picotest`になったらbuild名衝突を疑う。
- **mutation用のVM**: `build_config/picoruby-mutation.rb`から`build/mutation`に建てる。これは変更を作って判定する側だけ。testを走らせるのは、同じ`build/mutation`に建てる、`host-picotest`とgemが同じで、memoryの検査（`PICORB_DEBUG`とestalloc）だけが無い速いVM（`build_config/picoruby-test.rb`を`PICOTEST_VM_FAST=1`で建てる）。mutationのためのgemを`build_config/picoruby-test.rb`へ足さない（実機に無い機能でtestが通ってしまうため）。
- **`bin/picorake test`**: rigor、picotestの各file、`test-host/`の各file、`theorems/`を、CPUの数だけのprocessで同時に流し、失敗したものの出力だけを出す（`lib/job_pool.rb`）。testは別processとも、別の`bin/picorake test`とも同時に走るので、固定名の一時fileや共有の生成物を使わない。picotestのtestは`ENV['TMPDIR']`（harnessがtest fileごとに作って消すdirectory）に置く（`test-host/logic_library.rb`はlock fileで1つだけがbuildする）。
- **`bin/picorake test:changed`**: 検査ごとに、読むfileの中身、`vendor/`のtreeとhost VM、Rubyとccの版が、この機械で最後に合格した時と同じなら飛ばす（`lib/test_inputs.rb`、記録は`build/test/passed.json`）。gitの差分は見ないので、commitやbranchの切り替えに左右されない。どの検査が読むか書かれていないfileは、全部の検査が読むものとして扱う。rigorだけは`--incremental`で、変わったfileとそれに依存するfileだけを解析し直す（`docs/rigor.md`）。
- **検査を足した時、検査が読むfileを増やした時**: `lib/test_inputs.rb`の`READS`へ書き、`bin/picorake test:inputs`（Linux、`strace`が要る）で、実際に読むfileと食い違わないことを確かめる。picotestの注入sourceは`suites.rb`の`load_files`から自動で入る。`READS`に無い`test-host/`のtestは`test_inputs_test.rb`が落とす。
- **rigor型解析**: `rigor.baseline.json`に無いdiagnosticが1つでもあれば失敗する。`bin/picorake vendor:setup`済みが前提（初回に`vendor/rigor-tool`へgemset展開）。詳細は`docs/rigor.md`。
- **`theorems/`（Lean）**: testや実機の検査の1回の実演では確かめられない、どの入力の列・時刻でも成り立つ性質だけを置く。1つの入力で足りることはpicotestに書く。modelを変えずにcodeを変えると`theorems/Conform.lean`が`theorems/cases.rb`（本物のclassの入出力）との違いで落ちるので、modelと証明を合わせて直す。`sorry`と標準以外の公理は`Theorems.lean`がerrorにする。何を証明しているかの一覧は`README.md`「What the theorems say」。
- **Linux（cloud session・CI）**: suite、rigor、firmware build、QEMU gateはLinuxでも動く。必要なpackageは`.github/workflows/firmware.yml`。Swift・launchd・BLE・実機はMacだけ。
- **メモリと並行の検査**: 部品に触らないCを変えたら、`cc`という名前で`gcc "$@" -fsanitize=address,undefined -fno-sanitize-recover=all`を呼ぶscriptをPATHの先頭に置き、`test-host/`のそのtestを流す。`-fsanitize=thread`は`duplex`で1件必ず出る（上書きされ得る読みを`claim`で確かめて捨てる作りのため）。
- **locale**: localeの無いshell（Claudeのshell、GUIのappから起動したMCP server）では、CRubyが日本語を含むfileを読めずに落ちる。`bin/picorake`は、その時だけ`LC_ALL=C.UTF-8`を付ける。`test-host/`のfileを`ruby`で直接流す時は、自分で付ける。
- **CI**: `deps.yml`はpushごと、`firmware.yml`は週次+手動で、firmwareのbuild、QEMU gate、`bin/picorake test`の全部を流す。`firmware.yml`対象を変えたら`gh workflow run firmware.yml`で起動する。
