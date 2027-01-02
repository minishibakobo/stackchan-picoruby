---
paths:
  - ".claude/**"
  - "tools/hooks/**"
  - "tools/check_deps_pushed.sh"
  - "check/lock.yml"
---

# Claude Code Hooksと依存ガード制約

## Claude Code Hook実測挙動

- `matcher`はtool名だけに当たる。`"Bash(git push*)"`のような形は文字列`Bash`への非anchor正規表現になり一致しない。handler側の`"if"`（permission-rule構文）は前方一致なので`git -C <dir> push`や`/opt/homebrew/bin/git push`を取りこぼす。取りこぼし不可のguardは`matcher: "Bash"`だけにしてscript側で判定する。
- `.claude/settings.json`のhook変更はsession再起動なしで次のtool callから有効。
- exit 2でtool callをblockする。**block時に表示されるのはstderrのみ**でstdoutは捨てられるため、拒否理由は必ずstderrに出す。

## `tools/hooks/pre_push_guard.sh`

- pinを公開するpushはguard自身に止められるため`STACKCHAN_DEPS_GUARD=off`を前置する。
- guardが届かない範囲: `--pins-only`はpinのみ検査するため腐ったgem refや編集済みvendored treeはfull runでしか捕まらない。`reachable_from_github`はfetch前にremote-tracking refで答えるためforce-pushで消えたbranchはCI fresh cloneまで公開済みに見える。fork長寿命integration branchはbranch protection対象外で検出のみ。

## `tools/hooks/device_guard.sh`

- **常時ブロック（main/subagent問わず）**:
  - `/dev/cu.usbmodem*`・`/dev/tty.usbmodem*`への生`cat`
  - `idf.py flash` / `idf.py erase_flash` / `esptool`直接書き込み・消去
  - `build/repos`への`rm -rf`
- **main contextのみブロック（hook stdin JSONに`"agent_id"`が無い場合）**:
  - `r2p2:boards`・`r2p2:flash_identity`・`r2p2:qemu_check`・`bin/capture-with-pty`経由の`r2p2:monitor`を除く`bin/picorake r2p2:*`
  - `bin/picorake check:deploy`・`bin/picorake check:app`
  - `tools/device.rb`・`tools/check.rb`の直接実行も、同じtask名で同じ判定
- `context: fork`のSkillおよびsubagent経由の実行には`"agent_id"`が付与されるため自動通過する。緊急overrideは`STACKCHAN_DEVICE_GUARD=off`を前置する。

## `tools/hooks/cloud_prepare.sh`

- cloud環境「stackchan-picoruby」のsetup scriptは、道具（Ruby、ESP-IDF、QEMU、ccache、Lean）、`vendor/R2P2-ESP32`、host用mruby、picorakeまでを約5分で用意し、そのsnapshotを次のsessionが使う（記録は`/var/log/stackchan-setup.log`）。Leanは`~/.elan/bin`に`lean`と`lake`だけを置く。同梱の`clang`をPATHに入れると、firmwareのbuildが`stdbool.h`を見つけられず落ちる。`theorems/lean-toolchain`の版を上げたら、setup scriptの`LEAN_SHA`も替える。入りきらないfirmwareのbuildと起動検査を、このhookがsession開始時に裏で行う（記録は`/tmp/stackchan-picoruby-debug/prepare.log`）。
- 裏のbuildは`build/prepare.lock`を握る。`bin/picorake`は、その間、同じtreeに触る命令だけを待たせる。待たないのは`-T`、`-n`と、`rigor:`、`theorems:`、`face:`、`vendor:`の各task、`r2p2:boards`（`bin/picorake`の`builds_nothing`）で、名前の無い命令は待つ。hookの作る物を読み書きしない命令を足した時だけ、ここへ足す。
- buildする命令は`build/prepare.lock`を共有で握ったまま走るので、その間に始まったhookは何もせず終わる。`bin/picorake`を通さずにbuildを始めない。
- treeの取得と更新、picorake自身のbuildは`build/picorake.lock`で1つずつ行う。`bin/picorake`は、picorakeが出来ていてstampがtreeと合えば、このlockを取らずに起動する。合わない時だけRubyの`File#flock`で取り、取った後にもう一度確かめる。MacにもLinuxにも効く。
- hookがtreeを進めている間は、待たない命令も順番を待つ。`rigor:`の各taskが、picorubyのtreeの`sig`を読むため。hookは`flock`コマンドのある機械でだけ動くので、`bin/picorake`もそこでだけ、起動の前に`build/picorake.lock`が空いているかを見る。
- 版は`Rakefile`の`R2P2_ESP32_REF`（本家のcommit）で決まる。`check/lock.yml`と同じ値であることを`test-host/r2p2_ref_test.rb`が見る。
- `build/prepare.lock`の共有の持ち方は、`bin/picorake`どうしを止めない。足りない物を作るtask（`rigor:setup`、`picotest:`、`aot:`、`qemu:`、`r2p2:`のうちbuildする物。`tools/device.rb`の`MAKES`）は、`tools/one_at_a_time.rb`で`build/making.lock`を取り、取った後に足りないかを確かめて、1つずつ作る。testを流す所では取らないので、2つの`bin/picorake test`は並んで走る。作るtaskを足したら、ここを通す。`mutation:build`と、Macだけで動く`pc:vm_build`、`ios:`、`watchos:`は通していない。
- treeは`vendor/R2P2-ESP32.part`に取り、submoduleまで揃ってから`vendor/R2P2-ESP32`に移す。途中で落ちたら、次の起動が取り直す。
- snapshotのtreeは古くなり得るので、手つかずの`vendor/R2P2-ESP32`だけを`Rakefile`の指すcommitへ進め（取得先も`Rakefile`に合わせる）、古いpicorubyから作ったhost用mrubyを捨てる。
