# ESP-IDF 6.0.3の試し(2026-12-31)

今の機能のまま、firmwareをESP-IDF 6.0.3でbuildし、QEMUで起動した記録。実機では動かしていない。HomeKitとMuseはfirmwareに入れていない。

## 使ったもの

| repo | branch | commit |
|---|---|---|
| bash0C7/picoruby | claude/idf-6.0.3-trial | 06821374126ec70848a16c9fbdc5fbb22c3187c6 |
| bash0C7/R2P2-ESP32 | claude/idf-6.0.3-trial | fd1afa2eece84eca3e107a47696021f557da7099 |
| espressif/esp-idf | v6.0.3 | 76f5dedd9950a3012fee8fb7d5586df21fc67802 |

ESP-IDF 6.0.3は`~/esp/esp-idf-v6.0.3`、toolchainとPython環境は`~/.espressif-6.0.3`に置き、5.5.4と分ける。`vendor/R2P2-ESP32`は上のcommitにする。

```sh
export IDF_TOOLS_PATH=~/.espressif-6.0.3 ESP_IDF_EXPORT=~/esp/esp-idf-v6.0.3/export.sh
export ESP_PYTHON=$(ls ~/.espressif-6.0.3/python_env/*/bin/python)
bin/picorake r2p2:qemu_check
```

## 落ちた所と直し方

| 所 | 原因 | 直し方 |
|---|---|---|
| GPIO | headerのmacroが`uint8_t`を0と比べ、警告がerrorになる | `int`に受けてから渡す |
| I2C | 信号の表が`soc/`から`hal/`へ移った | ある方をincludeする |
| Mbed TLS | 6.0.3は4.1.1。gemの3系のheaderが先に読まれ、違う版の実体とlinkされる | ESP-IDFのheaderを使い、CMAC・HMAC・digest・TLS socketを4へ移す |
| Cライブラリ | 6.0.3の標準はpicolibc。`libmruby.a`はnewlibのheaderでcompileしていた(`_ctype_`が無い) | `-specs=picolibc.specs`を付ける |

PWMはこのfirmwareのgemに入っていないので、compileしていない。CipherとPKeyは4へ移していない(呼ぶと失敗する。ロボットのappは使わない)。TLS socketはcompileだけで、接続は試していない。

## 測った値

| | 5.5.4 | 6.0.3 |
|---|---|---|
| `r2p2:qemu_check`(3回の起動) | 合格 | 合格 |
| CMAC・HMAC・SHA-256の既知の答え | 一致 | 一致 |
| .bin (byte、app領域は9,437,184) | 8,054,432 | 8,073,232 |
| 起動時の内蔵RAMの空き(boot logの3区画、KB) | 200 + 21 + 32 | 204 + 21 + 32 |
| 内蔵RAMの空き、画面と声の用意の後 (byte) | 226,055 | 232,311 |
| そこまでの最小 (byte) | 224,987 | 198,728 |
| マイクを開いた後の最小 (byte) | 202,587 | 177,180 |

QEMUではBLE、カメラ、反響の除去が動かないので、どれも入っていない値。6.0.3の最小が約26 KB低い理由は調べていない。実機向けの設定(USB console)でのbuildはしていない。

## 家モード(Wi-FiでHomeKitとMuse)の内蔵RAMの見積もり

HomeKitとMuseの見本(minishibakobo/picoruby-homekit-muse-example、6bc45df)を6.0.3でbuildして測った値からの足し引き。

| | KB | 根拠 |
|---|---|---|
| 今のfirmwareの最小の空き | 177 | 測定(QEMU、BLEなし) |
| 静的に増える分 | -32 | 測定した2つのmapの差 |
| 反響の除去 | -13 | 測定(QEMU) |
| カメラ | -22 | 見積もり(DMA 16 KB、task 4 KB、ほか) |
| **HomeKitとMuseが使える分** | **約110** | |
| HomeKitとMuseが動く時に使う分 | 最大で約150 | 見積もり。DualKeyの起動時の空き334 KB(mapから計算)から、最小の空き42 KB(実機の値として聞いたもの)と、PSRAMへ移せるVM 56 KB、通信buffer 82 KB(見本の設定fileの記述)を引いた |

そのままでは約40 KB足りない。acceptanceの下限40 KBも守るには、合わせて約80 KBをPSRAMへ移すか減らす必要がある。150 KBのうちPSRAMへ移せる分は測っていない。

flashは最大で約1.09 MB増える見積もりで、空きは約1.36 MB。
