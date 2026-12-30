# picoruby-muse-sdk (experiment)

PicoRuby inside the ESP32 firmware of Meta's [Muse Gadget SDK](https://github.com/meta/muse-gadget-sdk): a command
Muse invokes runs a Ruby block, and the block's Hash goes back as the result.

```ruby
require "muse"

count = 0
Muse.command("dualkey.count", "Add to a counter. Returns count.", optional: { "by" => "integer" }) do |params|
  count += params["by"] || 1
  { "count" => count }
end

Muse.run
```

`required:` and `optional:` are the names and types of the params Muse is told, `timeout_ms:` (10 000) how long it waits.
An exception, a result that is not a Hash and a call past its time are errors to Muse. At most 8 calls wait; more are "busy".

The SDK owns `app_main()`, Wi-Fi, Bluetooth and the session. It is not modified: `components/muse_ruby` is its
`PRODUCT_CONTROL_COMPONENT` (the SDK's `esp32/docs/product-integration.md`). The SDK's task only puts a call in a queue.
`Muse.run` takes it out on the VM's own task and answers with the SDK's `noise_ctrl_send_command_result()`.

## Run

Needs git, CRuby 4 with Bundler, and what ESP-IDF needs. ESP-IDF 6.0.3 goes to `~/esp/esp-idf-v6.0.3` and its tools to
`~/.espressif-6.0.3`, beside any other version (`MUSE_IDF=`, `MUSE_IDF_TOOLS=` for other places).

```sh
./fetch.sh                             # ESP-IDF, the SDK and R2P2-ESP32 at the commits of pins.sh
./build.sh ruby dualkey                # the firmware for the Chain DualKey, with app/app.rb (MUSE_APP= for another)
BENCH=1 ./build.sh ruby dualkey        # the same with the QEMU test entry and app/bench_app.rb
ruby check.rb build/ruby-bench-dualkey # plays Muse's side under QEMU
ruby ram.rb build/ruby-bench-dualkey   # RAM and stacks of that check
```

Boards: `psram` (ESP32-S3-DevKitC-1 N8R8), `nopsram` (the same without its PSRAM) and `dualkey`. `./build.sh bench <board>`
is the SDK and the test entry without Ruby, `./build.sh sdk <board>` the SDK's own project.
`SHORT_OF_RAM=1 ruby check.rb build/ruby-bench-nopsram`: that build has no room for a session, and the check wants it so.

The test entry, `components/muse_bench`, is UART1. It calls the SDK's own `device.invoke` dispatch and catches the answers
that would be encrypted for Muse. A build without `BENCH=1` does not compile it.

## Measured under QEMU

Internal RAM in bytes. "In a session" is after a real TLS handshake with the local server of `check.rb` and with the six
buffers (82 KB) a control session of the SDK keeps; Bluetooth is off by then, as in the SDK.

| build | free after boot | least | largest block | free in a session | largest block | session fits |
|---|---|---|---|---|---|---|
| SDK, PSRAM | 158 583 | 154 191 | 63 488 | 140 555 | 63 488 | yes |
| SDK + Ruby, PSRAM | 139 963 | 135 571 | 63 488 | 121 903 | 63 488 | yes |
| SDK, no PSRAM | 157 380 | 153 012 | 114 688 | 53 688 | 31 744 | yes |
| SDK + Ruby, no PSRAM | 72 104 | 67 736 | 31 744 | 33 904 | 14 336 | **no**, 1 of 6 |
| SDK, DualKey overlay | 238 692 | 234 300 | 196 608 | 135 524 | 88 064 | yes |
| SDK + Ruby, DualKey overlay | 153 404 | 149 036 | 112 640 | 50 200 | 31 744 | yes |

The VM's heap is 64 KB of internal RAM without PSRAM (51 KB used by the bench's nine commands) and 512 KB of PSRAM with it.
Without PSRAM and with the SDK's usual options Ruby does not fit: one of the six buffers is had.
`overlays/sdkconfig.chain-dualkey` makes the room by running Wi-Fi, lwIP and the Bluetooth controller from flash and by
keeping fewer Wi-Fi buffers, all with options of ESP-IDF.

| app image | bytes | of a 3.875 MB slot |
|---|---|---|
| SDK, DualKey overlay, with the test entry | 1 642 496 | 40% |
| SDK + Ruby, DualKey overlay, with the test entry | 2 166 784 | 53% |
| SDK + Ruby, DualKey, product | 2 101 248 | 52% |

Stack left, SDK + Ruby, DualKey overlay: `muse_ruby` 4864, `bench` 9052, `main` 6016, `esp_timer` 2232, `stdin_reader` 908.

### Estimated, not measured

QEMU has no radio. `esp_wifi_init()` runs for real and its RAM is in the figures; the rest is not.

- Wi-Fi on the air: 8 receive and 8 send buffers of about 1.6 KB come and go, up to 26 KB, and a few KB for WPA.
- Bluetooth while pairing: the SDK's board files say about 70 KB for the controller on an S3. Under QEMU it took at least
  33 KB of heap before QEMU could go no further, and 22 KB more are static and already in the figures. The NimBLE host's
  share is unknown. Both end before a session starts, so they stand against "free after boot".
- The other way: the test entry's Ethernet and UART hold about 25 KB that a real board has free.

So the DualKey should keep about 40 KB free in a session with all Wi-Fi buffers in use. Only the board can tell.

## What QEMU could not do

ESP-IDF 6.0.3's QEMU 9.2.2 (20260417) hangs in the RMT driver (LED), in the PHY's calibration (`esp_wifi_start()`) and in the
Bluetooth controller, crashes when octal PSRAM starts, and its SHA engine cannot read PSRAM. `components/muse_bench` wraps the
first three, `overlays/sdkconfig.qemu*` avoid the rest. The SDK's own project, unmodified, builds and boots up to the LED.

Not checked anywhere: Wi-Fi, Bluetooth pairing, Meta's server and its Noise handshake, the LEDs and keys, OTA, real speed.

## PicoRuby on ESP-IDF 6.0.3

This experiment's VM and gems needed one thing: `-Wno-error=type-limits` for `picoruby-gpio` (ESP-IDF 6 makes warnings
errors, and `GPIO_IS_VALID_GPIO` compares a `uint8_t` with 0). It is set in `components/muse_ruby/CMakeLists.txt`.

R2P2-ESP32 at the pinned commit, its whole firmware for the ESP32-S3, does not build. These three files stop it, so it was not linked:

| file | error |
|---|---|
| `picoruby-gpio/ports/esp32/gpio.c` | the one above |
| `picoruby-i2c/ports/esp32/i2c.c` | `soc/i2c_periph.h` is gone |
| `picoruby-pwm/ports/esp32/pwm.c` | `GPIO_NUM_MAX` undeclared, and an unused parameter |

At run time, `Machine_delay_ms()` of `picoruby-machine` counts on FreeRTOS ticks of 100 Hz and the SDK's are of 1000 Hz: it
waits a tenth of the time. `sleep` and `sleep_ms` are right.

## Chain DualKey

ESP32-S3FN8, 8 MB of flash. KEY1 GPIO0, KEY2 GPIO17 (both active low), two WS2812B on GPIO21, their power on GPIO40.
From [M5Stack's page](https://docs.m5stack.com/en/chain/Chain_DualKey), [M5Unified](https://github.com/m5stack/M5Unified) and,
for GPIO40, [a community configuration](https://github.com/MunhozThiago/duetkey). That it has no PSRAM follows from "FN8" and
from the SDK's text on the Cardputer with the same chip.

### Next, on the board, by hand from a Mac

1. Read the chip and flash identity with esptool (8 MB, no PSRAM), and save the whole factory flash to a file.
2. `./build.sh ruby dualkey`, then flash and monitor `build/ruby-dualkey` as the SDK's `esp32/README.md` says.
3. Before any pairing: the log has no "no VM", and KEY1 and the LED do what the SDK says.
4. Pair with the Muse app. It needs an SDK token, which only the owner of the account can get, and which stays out of this repo.
5. Ask Muse for `dualkey.key2` and `dualkey.count`. The `link.heartbeat` lines of the log show the free RAM: `int=free/largest min=least`.

## License

The SDK (Apache 2.0) is not in this repo.
