# picoruby-homekit (experiment)

Espressif's [esp-homekit-sdk](https://github.com/espressif/esp-homekit-sdk) as a C mrbgem of PicoRuby. A switch in the
iPhone's Home app calls a Ruby block on an M5Stack Chain DualKey.

```ruby
require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "ON" }
lamp.off { puts "OFF" }

HomeKit::Accessory.new("PicoRuby", lamp, setup_code: "111-22-333").run
```

The SDK calls back on its HTTP server's task. The gem only puts the write in a FreeRTOS queue there;
`Accessory#run` takes it out on the VM's own task and calls the block. A full queue answers the
controller with "busy".

## Build

Needs ESP-IDF v5.5.4 (`IDF_EXPORT=` for another place) and CRuby 4. `../../tools/picoruby_build.sh` picks the CRuby.

```sh
./fetch.sh                                                    # SDK and R2P2-ESP32 at the commits of pins.sh, into build/
../../tools/picoruby_build.sh ./build_firmware.sh dualkey     # for the DualKey, with app/dualkey.rb
```

## On the DualKey, from a Mac

Each command but `ram.rb` ends with PASS or FAIL and that exit code.

```sh
ruby board.rb                                   # is the one board on USB a DualKey? writes nothing
ruby flash.rb build/dualkey-esp32s3 --erase     # the first time: empties the flash
ruby flash.rb build/dualkey-esp32s3             # later: the network and the pairings stay
ruby boot.rb build/dualkey-esp32s3              # no crash, no restart, the app runs, RAM is left
ruby wifi.rb build/dualkey-esp32s3 --look       # how many networks both the board and this Mac know
ruby wifi.rb build/dualkey-esp32s3              # joins the first of them; macOS asks for the Keychain
ruby check.rb build/dualkey-esp32s3             # pairs, writes, restarts, removes the pairing
ruby ram.rb build/dualkey-esp32s3               # free RAM and stacks of that check
ruby watch.rb build/dualkey-esp32s3             # restarts the board and reports what an iPhone does
```

- `wifi.rb` hands the password from the Keychain to the board over USB. It prints neither the name nor the password. The
  board keeps both unencrypted in its flash. 2.4 GHz only.
- `check.rb` and `watch.rb` reach the board over the local network. If macOS asks to allow that, allow it.
- `board.rb` takes esptool from `~/.espressif/python_env/idf5.5_*`.
- `build/` holds the raw logs, with the board's address and the names of networks around it. It is ignored by git.

### Pair with an iPhone

1. Run `watch.rb`, or plug the board in again: the SDK takes a pairing only in the first 10 minutes after a start.
2. Home app, "+", Add Accessory, More options, PicoRuby. Accept the warning about an uncertified accessory.
3. The code is `111-22-333`. If it is refused, try once more (see Known).
4. ON lights the DualKey's two LEDs, OFF puts them out. `watch.rb` passes after ON, OFF, ON, OFF.

## Under QEMU

Needs Espressif's QEMU in `../../build/qemu` (or `QEMU=`).

```sh
../../tools/picoruby_build.sh ./build_firmware.sh dualkey-qemu   # the DualKey's settings, after esp_wifi_init()
../../tools/picoruby_build.sh ./build_firmware.sh homekit        # the settings of R2P2
./build_lightbulb.sh qemu                                        # the SDK's example in C
ruby check.rb build/dualkey-qemu-esp32s3
ruby check.rb build/homekit-esp32s3
ruby check.rb build/lightbulb-qemu-esp32s3 'lightbulb_set_on : true' 'lightbulb_set_on : false'
```

- `HAP_PORT` (18080) is the accessory's port on 127.0.0.1; checks on different ports run side by side.
- `WIFI_RAM=1` and `PSRAM=spiram` change the `homekit` build, and `./build_firmware.sh baseline` is PicoRuby alone.
- QEMU has no radio: `esp_wifi_start()` does not return. The network is its Ethernet.
- `app/dualkey.rb` stops at the LED there, so `dualkey-qemu` holds `app/app.rb`.

## Measured (ESP32-S3, ESP-IDF v5.5.4, `-Os`, bytes)

| Build | App image | Internal RAM free after start | Least while pairing |
|---|---|---|---|
| **DualKey, on the board, over Wi-Fi** | 1,996,320 | 52,424 | 43,112 |
| DualKey's settings, QEMU, after `esp_wifi_init()` | 1,996,048 | 42,812 | 33,268 |
| PicoRuby alone, QEMU | 1,532,496 | 135,848 | - |
| + HomeKit, QEMU | 1,846,032 | 84,488 | 75,284 |
| + HomeKit, QEMU, after `esp_wifi_init()` | 2,053,280 | 17,732 | 7,404 |
| + HomeKit, QEMU, VM heap in PSRAM | 1,853,808 | 256,579 | 247,319 |
| the SDK's lightbulb (C only), QEMU | 931,232 | 296,088 | 291,268 |

- On the board, four sessions at once left 43,428 at least, and an iPhone's pairing and writes 42,376. 200 writes lose none.
- `sdkconfig.dualkey` makes the room: Wi-Fi runs from flash and keeps fewer buffers.
- The VM's heap is 172 KB. 120 KB is too small for R2P2's start.
- On the board the HTTP task has 5.8 KB of its 12 KB stack left, the VM's task 3.5 KB of 8 KB.

## Checked on the board

| What | How |
|---|---|
| Start, Wi-Fi, mDNS, pairing, a wrong code, ON and OFF, 200 writes in order, the pairing after a restart, its removal | `check.rb` from a Mac |
| Pairing in Apple's Home app, ON and OFF twice, without a home hub | an iPhone, `watch.rb`, and a person looking at the board |

Not checked: use from outside the home, a home hub, days of running, a lost and returned Wi-Fi, and other networks.
FemtoRuby (mruby/c) has no binding.

## Known

- With a setup code given as text, the SDK refuses the right code about once in 256 times: when its
  random salt starts with a zero byte, it hashes 15 bytes and sends 16. The next try works. (9 refusals in about 1,190
  tries under QEMU.) A stored salt and verifier (`hap_set_setup_info`) does not go through that code (read, not run).
- The SDK also hashes the shared secret and its own key without leading zeros. A controller that pads them fails to pair
  when one occurs; which of the two Apple's does is not known.
- picoruby-littlefs reads its storage at 0x210000 whatever the partition table says. The DualKey's app is behind it.
- The DualKey can stop answering on USB after esptool resets it. libusb's `libusb_reset_device` brought it back.
  `flash.rb` does not reset between identifying and writing, and has not met it.

## License

The SDK is not in this repo. Its MIT license allows use on Espressif's products only, and
certified commercial products need the MFi variant of the SDK.
