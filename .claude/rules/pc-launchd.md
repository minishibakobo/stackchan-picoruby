---
paths:
  - "pc/**"
  - "apps/mac/**"
  - "lib/pc_lifecycle.rb"
  - "lib/launch_agent.rb"
  - "build_config/darwin-stackchan-pc.rb"
  - "Gemfile"
  - "Rakefile"
  - "tools/pc.rb"
---

# Macアプリ・launchd制約

## Mac構成

- `apps/mac/app.rb`は`App = StackChan.controller do |c| … end` 1つだけのDSLファイル（`c.action`がCLI verb、`c.hold`、`c.on_reply`）。
- `pc/stackchan-pico`はlaunchdとprocessの接着のみ: `boot_daemon.rb`がcontroller gemと`apps/mac/app.rb`をsourceで`load`して`App.serve`、`boot_cli.rb`が`cli.rb`と`calibration.rb`のみ`load`してCLI起動、`bin/stackchan`、`StackchanPico-Info.plist`（launchd plistは`lib/launch_agent.rb`生成）、`fake_ble.rb`（`BLE_FAKE=1`）。
- Macの常駐はdaemon 1つ。AIの返事、写真の説明、曲の読み出し、聞いた声の文字化は`pc/stackchan-pico/app/mac_mind.rb`の`MacMind`（iPhoneと同じ`Mind`の子class）が同じprocessの中で行う。BLEのkeepaliveも同じVMなので、**VMを止める呼び出しを足さない**: `IO.popen`の`read`や`system`で外の終了を待つと、その間linkとほかのverbが止まる。外のcommandは背景で走らせ、結果のfileを`sleep_ms`で待つ（`MacMind#answer_of`）。`FoundationModel::Session`は20 msごとに譲って待つ。`Vision`は終わるまでVMを止めるので、Macでは別processの`boot_see.rb`が呼ぶ（iPhoneは別processを作れず、VMが止まる）。返事を作る`picoruby-foundation-model`は`build_config/darwin-stackchan-pc.rb`でbranch fetchし、shaは`acceptance/lock.yml`の`darwin.repos`。Macは声を作らない。
- `hal-task-darwin`（`vendor/R2P2-darwin/mrbgems`、tickをVM threadにだけ配る）はMac config（`build_config/darwin-stackchan-pc.rb`）にだけ入れる。

## Build・依存の罠

- **Swiftly PATH競合**: `pc:vm_build`はPATHの`swift`で`hal-ble-darwin`（`vendor/R2P2-darwin/mrbgems`）のSwift packageをbuildする。`~/.swiftly/bin`がXcodeの`/usr/bin/swift`より先に来ると`unknown argument: '-target-arch-variant'`で落ちる。Xcodeの`swift`が先に来るPATHで流す。
- **worktree symlink制限**: `pc:vm_build`は`vendor/`がsymlinkのcheckoutからは通らない（相対path解決で`clang: error: no such file or directory: '../../…/src/version.c'`）。`vendor/`を実体で持つcheckoutから流す（`ios:*`/`watchos:*`/`r2p2:qemu_check`はsymlink越し可）。
- **Ruby 4.0以降の`drb`依存**: default gemに`drb`が無いためrootの`Gemfile`に`gem 'drb'`が必要。host testはverifier注入で本物DRb経路を通らないため、欠けてもtest緑のまま実機で`LoadError`になる。

## launchd（`bin/picorake pc:up` / `lib/pc_lifecycle.rb`）実測挙動

- **`bootout`+`bootstrap`必須**: `launchctl kickstart -k`は書き直したplistを読み直さない。設定変更時は必ず`bootout`+`bootstrap`する。
- **`bootout`非同期完了**: `bootout`はunload完了前に返り、port解放とservice登録消去は別シグナル。`launchctl print`が失敗する（不在）まで待ってから`bootstrap`する。
- **daemon portへのconnect確認禁止**: `wait_for_port`がconnectして即closeすると見捨てられた接続がdrb portに残り、起動中のdaemonが後から書き込んでSIGPIPE死する。`pc:up`は`lsof`でLISTENを見るだけにする。
- **Signalと`SO_NOSIGPIPE`**: Mac VMで`trap("TERM")`は受け付けられるがblockは走らず、processは143で終わる。終了の後始末が要るscriptはshellの`trap`で包む。`hal-socket-darwin`（`vendor/R2P2-darwin/mrbgems`）がconnectとlistenのsocketに`SO_NOSIGPIPE`を付け（acceptしたsocketは引き継ぐ。切断が先に届いたsocketには後から付けられない）、`picoruby-drb`は切れたclientだけを捨ててacceptを続ける。
- **CoreBluetooth TCCと署名**: TCC許可はappのdesignated requirementに付く。`codesign -s -`のad-hoc署名ではcdhashがrequirementになり、`pc:vm_build`→`pc:app_bundle`のたびに別app扱いされlaunchd daemonが許可ダイアログ待ちでscan 0件になる（Terminal実行はTerminalの許可で動くため切り分けにならない）。`pc:app_bundle`はrequirementを`identifier "com.bash0c7.stackchanpico"`に固定して署名する。`pc:vm_build`後は必ず`pc:app_bundle`を再実行する。このMacのApple Development証明書は失効している。
- **daemon固まり調査資料**: Obsidian vaultの`review/2026-10-01-daemon-freeze/`、`plans/2026-10-03-daemon-tick-thread.md`、`review/2026-10-10-pr11-closing-notes.md`。
