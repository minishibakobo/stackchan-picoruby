---
name: stackchan-release
description: 人間が版の番号を言った時だけ、本体、app、文書、skill、規律、検査票が揃っているかを確かめ、ずれていれば止まる。tagとreleaseは打たない。Manual invocation only.
argument-hint: "<版の番号、例 0.0.0>"
disable-model-invocation: true
effort: medium
---

# 版を打つ準備

版をいつ、何番で打つかは、人間がその都度決める。番号が`$ARGUMENTS`に無ければ、人間に聞いて止まる。Claudeから番号や時期を勧めない。

## 順番

1. **番号を書く**: `VERSION`（版の置き場はここだけ）が番号と違えば、新しいbranchで`VERSION`を番号に変えてdraft PRにする。robot、iPhone、Watch、Mac、MCPは、buildか起動の時に`VERSION`を読む。他の場所に番号を書かない。
2. **文書を合わせる**: 同じbranchで、README、CLAUDE.md、`.claude/rules/`、skill、HANDOFFが今の作りと合っているかを、前の版からの差分（最初の版なら全体）を読んで直す。
3. **検査**: `/stackchan-check`を最後まで進める。`VERSION`を変えると全部の機能が検査の対象になる。版が違うrobotとappはつながらないので、robot、iPhone、Watch、Macの全部を同じbranchから入れ直す。
4. **merge**: 人間がmergeする。
5. **同期の検査**: mergeした`main`で、次を流す。
   ```sh
   VERSION=<番号> bin/picorake release:check
   ```
   「ずれている」が1つでもあれば、そこで止まって人間に知らせる。直すのは別の変更として、1から進める。検査の方を緩めて通さない。
6. **打つ**: 全部「合っている」になったら、結果と次の命令を人間に渡して終わる。Claudeは流さない。
   ```sh
   git tag -a v<番号> -m "<番号>" && git push origin v<番号>
   ```
7. **次へ**: 人間が打った後、頼まれたら`VERSION`を次の番号に`-dev`を付けた物へ変えるPRを作る。

## 見ている事

`release:check`は、番号、版を読む場所、人間が済ませる事（`release/needs.yml`）、`main`と同じcommitか、pinが公開されているか、文書とskillと検査票の対応表、今の中身で受け入れ検査まで合格したか、を見る（`lib/release_sync.rb`）。`release/needs.yml`の`done`を`true`にするのは、人間が済んだと言った時だけ。
