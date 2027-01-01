# stackchan-picoruby

M5Stack CoreS3のStackChan AIデスクトップロボットをPicoRuby/R2P2-ESP32で動かす個人プロジェクト。機能・セットアップ・既知問題は`README.md`、現在地は`HANDOFF.md`を参照する。

## アーキテクチャ境界

- **StackChan固有の隔離**: StackChanを知るのはこのrepoだけ（`build_config/`・`mrbgems/`・`apps/`）。`picoruby`・`R2P2-ESP32`・`R2P2-darwin`・driver gem・`spinel-mrbgem`は横断層であり、platform契約（build_config受け口、`APP_DIR`等のenv、HAL/portのheader）にconformする形でだけ関わる。横断層の修正はStackChan非依存の一般修正として対象repoに出す。
- **版**: 番号は`VERSION`だけに書く。いつ、何番で打つかは人間がその都度指示し、tagとreleaseも人間が打つ（`/stackchan-release`）。robotとappは同じ版どうしだけがつながる。古い版のための経路は残さない。
- **appの位置付け**: iPhoneが本命で、人が使う機能はここに集める。Macはデバッグと検査用（CLIとMCP server）。Apple Watchは無人デモの簡易リモコン。同じ機能を2つのappに足さない。
- **核心**: BLE経由でサーボに絶対位置（normalized 0..100+方向key）を指定して期待通り動かすこと。Face/LED/blinkは装飾。
- **ランタイム境界**: `Rakefile`はpicorake（`bin/picorake`、PicoRuby）で動く。CRubyで動くのは`tools/*.rb`（MCP serverの`pc:mcp`を含む）・`lib/`・`check/`・`test/picotest/harness.rb`・`theorems/cases.rb`・`spinel-mrbgem`・`test-host/`と、他人のtree（`vendor/`・picoruby）をbuildする`rake`のみ。picorubyのbuildだけは`tools/picoruby_build.sh`を通し、ZJITを付けて動かす。CRubyの版は`.ruby-version`の1つだけ。`lib/build_paths.rb`は両方が読む。Mac常駐はMac VM（`vendor/R2P2-darwin/build/host/bin/picoruby`）で動かす。
- **ホスト検証の原則**: BLE等のハードウェア実体は薄いadapterに隔離し、ロジックは素のclassに出してhostで回帰検出する。無いharnessやadapterのfakeは新設し、実機のみで確認する範囲をadapter数行に限定する。robotやMacの振る舞いを真似る偽物は作らない（実機の検査の判定は実機でしか確かめられず、真似た偽物は判定を書き写すだけになるため）。

## 主要コマンド

```sh
bin/picorake check:sheet                     # この変更の検査票（机上・自動・人の項目、見ない物と理由）
bin/picorake test                            # rigor・picotest全suite・test-host/・theorems/を並列で全部
bin/picorake test:changed                    # 開発の途中。前回の合格から変わったfileを読む検査だけ（読み手の分からないfileなら全部）
SUITE=pc FILTER=central bin/picorake test    # PicoRubyのsuiteとfileを絞る
bin/picorake picotest:build                  # picoruby更新後のhost VM再build
bin/picorake r2p2:boards                     # CoreS3のUSB serial・port・lock確認 (port非open)
bin/picorake r2p2:qemu_check                 # 実機に触れずQEMUでboot・gem load・app評価を検証（材料が変わった時だけbuild、3台同時に起動）
```

## 実機・ビルド・シミュレータ運用

- 実機に載せるfirmwareは信頼のおける1種類のみ。比較・確認のために別firmwareを焼かない。実機で落ちたら実機で試し直さず、boot logを証拠にQEMU（`r2p2:qemu_check`）かhostで再現して直す。
- 検査の段階（机上検査、実機の自動検査、受け入れ検査）の意味、合否の決め方、項目は`check/definition.yml`だけに書く。変更ごとの検査は`bin/picorake check:sheet`が出す検査票の通りに行い、手で組まない。「受け入れ検査」と呼ぶのは、人間が使って良いかを決める段階だけ。
- robotかappに載るfileを変えるbranchは、`check/lock.yml`にshaを書いて`/stackchan-check`を通し、`check/results/`が`verdict: pass`になるまでmergeしない。
- 実機・firmware・Simulator操作はSkill経由で行う（main contextからの直接`bin/picorake r2p2:*`実機操作、生`cat /dev/cu.usbmodem*`、`idf.py flash`直叩き、`build/repos`の`rm -rf`、未push pinの`git push`は`.claude/settings.json`のPreToolUse hookがブロックする）。

| 用途 | Skill | 起動 |
|---|---|---|
| app反映・反復検証・cold-recovery・wipe・reset・BLE/face smoke | `stackchan-device-app` | 自動/手動 |
| boot検証・serial capture・Guru Meditation解析・flash identity | `stackchan-device-diagnose` | 自動/手動 |
| iOS/watchOS VM build+Xcode MCP Simulator batch検証 | `stackchan-apple-simulator` | 自動/手動 |
| firmware setup / build-flash / full-rebuild / qemu-check | `/stackchan-device-firmware` | 手動のみ |
| 検査票に沿った、机上から受け入れ検査までの全部 | `/stackchan-check` | 手動のみ |
| 版を打つ前の同期の検査（番号は人間が渡す） | `/stackchan-release` | 手動のみ |
| `picoruby-ble` lineage切替・firmware `picoruby`のupstream rebase | `/stackchan-picoruby-ble-upgrade` | 手動のみ |

## ドキュメント・知識の配置

- **この`CLAUDE.md`**: 全セッション共通かつコードから読めない規約・境界のみ。
- **`.claude/rules/`**: 対象ディレクトリ編集時に自動ロードされる領域別の実測制約（PicoRuby VM差、CoreS3ハードウェア、BLEプロトコル、Apple apps、Mac/launchd、test harness、deploy/QEMU、hooks）。
- **`HANDOFF.md`**: 次セッションへの現在地引き継ぎのみ（上書き運用、恒久知識は書かない）。mergeの前に、merge後の状態で書き直して同じPRに入れる。
- **Claudeのmemory**: sessionをまたぐfeedbackと嗜好だけ。技術仕様は書かない。
- **spec/plan**: 書いている間と実行中は`docs/superpowers/{specs,plans}/`に置いてcommitし、実装が済んだらObsidian vaultの`~/Library/Mobile Documents/iCloud~md~obsidian/Documents/ObsidianVault/02_dev_docs/stackchan-picoruby/{plans,specs}/`へ移してrepoから外す。
- **review・調査・計測証拠**: 上記vaultの`review/`に置く（PR #427関連は隣の`picoruby-ble-esp32-port/`）。記事・WIPメモはesa（team `ksbrb`、カテゴリ`ｽﾀｯｸﾁｬﾝ`）。未着手タスクはGitHub issue。

## repo固有のコード規約例外

- コメント禁止規律の例外はtoolchain指示（magic comment、spinelの`#:`型注釈、rigor/steep指示）と`mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot/boot.rb`の`# REQUIRED FOR PY32 COLD-BOOT`マーカーのみ。
