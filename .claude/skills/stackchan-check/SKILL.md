---
name: stackchan-check
description: 変更から検査票を作り、机上検査、実機の自動検査（check:deploy、check:app、check:auto、check:iphone）、人間の受け入れ検査（check:human）を順に進めて、check/results/<stamp>.{md,json}に記録する。Manual invocation only.
argument-hint: "[sheet|deploy|app|auto|iphone|human] [STAMP=...] [BASE=...]"
disable-model-invocation: true
effort: medium
---

# 検査を進める手順

段階の意味、合否の決め方、項目、人に渡す文は`check/definition.yml`だけにある。始める前に、そのfileの`stages`を読む。ここには進め方だけを書く。

## 順番

1. **検査票**: `bin/picorake check:sheet`を流し、出た物をそのまま使う。項目を足したり減らしたりしない。検査票が変更に合わない時は、`check/definition.yml`の対応表を直して、もう一度出す。比べる元は、最後に実機で合格したcommit。別の元と比べる時だけ`BASE=<commit>`を付ける。
2. **机上検査**: 検査票の「机上検査」の命令を全部流す。全部合格してから次へ進む。
3. **準備**: CoreS3がUSBにあり（`bin/picorake r2p2:boards`）、serialのmonitorが開いていない事、`~/Applications/StackchanPico.app`がBluetoothを使える事、ESP-IDF（`~/esp/esp-idf-v5.5.4`か`ESP_IDF_EXPORT`）を確かめる。Macの側を変えた時は`bin/picorake pc:vm_build`と`bin/picorake pc:app_bundle`を先に流す。
4. **deploy**: firmwareを載せ替える時は`check:deploy`、robotのappだけの時は`check:app`。haiku subagentに渡し、1つの命令を1回のcallで、pipeも`tee`も付けずに流させる。
   1. `bin/picorake r2p2:boards`、`git status -sb`を流し、このfileと`check/lock.yml`を読ませる（auto modeの確認が求める事実を先に画面に出すため）。
   2. 裏で1回だけ流す。auto modeの一時停止は拒否ではないので、案内に従って同じ命令を1回だけ送り直す。
      ```sh
      bin/picorake check:deploy > /tmp/stackchan-picoruby-debug/check-deploy.log 2>&1
      ```
   3. 終了codeと、logの`[check] verdict:`の行をそのまま報告させる。logの末尾は失敗した時だけ読む。
5. **自動検査**: 静かな部屋で`bin/picorake check:auto`を1回流す。人は要らない。人が話しかけたり触ったりすると失敗する。
   途中でMacが2回、`say`の声（Kyoko）でrobotに話しかける。先にMacの音量を会話くらいに上げ、robotをMacの近くに置き、音の出る先をMacのspeakerにする。
   検査票にiPhoneの項目があれば、続けて`check:iphone`を流す。先に`references/apple-device.md`を読む。
6. **受け入れ検査**: 検査票の「受け入れ検査の手順」（1枚、6項目まで）を人間に渡す。「今回は人が見ない事」は、頼まれない限り人間に見させず、合格とも言わない。人間の準備ができたら、tmuxのsession `stackchan-check`で`bin/picorake check:human`を流す（pipeを通すと質問が見えない。記録は`tmux pipe-pane`）。
   - 人間が端末の前にいない時は、Claudeが質問を伝え、人間の返事をそのまま打ち込む。カメラ、録音、機械が読んだ値から、Claudeが代わりに答えない。
   - 急がせない。やり直したい時は`r`。途中で止めても、答えた所まで残り、次は続きから始まる。
   - 手順に「始める前に流す命令」があれば、先に流す。
7. **記録**: `check/results/<stamp>.md`と`.json`をcommitする。`verdict: pass`でmergeできる。mergeするのは人間。

## 失敗した時

- 1つの項目が失敗しても、関係の無い項目は最後まで流れる。結果の「失敗」と「未実施」を読み、全部をまとめて調べる。
- 実機で試し直して直さない。失敗をboot logや値から読み、`r2p2:qemu_check`かhostのtestで再現して直す。直した物を載せるかどうかは人間が決める。
- 直さずにもう一度流すのは、部屋がうるさかった等、robotの外に原因がある時だけ。`ONLY="<項目>,<項目>" bin/picorake check:auto`で流す。記録には「2回目」と残る。
- 人間が失敗を認めて先へ進めると言った時だけ、`ITEM="<項目>" REASON="<人間が言った理由>" bin/picorake check:waive`を流す。Claudeからは勧めない。
- `pins hold`の失敗は、checkoutが動いている。checkoutを直し、`check/lock.yml`を合わせに行かない。
- `flash identity`か`boot`の失敗は、別のfirmwareか起動の異常。`stackchan-device-diagnose`でboot logを読む。
- `voice over the microphone`が`ear_drop`で失敗した時、または参考値の「VMの1周で一番遅かった時間」が目安の外の時は、`bin/picorake check:filters`（静かな部屋、約3分）で反響を消すfilterを比べる。合否は変わらない。
- 写真と録音には人が写り得る。`/tmp`の下にだけ置き、終わったら消す（写真は`/tmp/stackchan-picoruby-debug/check/photo.jpg`）。
