# picoruby-homekit (experiment)

Espressif's [esp-homekit-sdk](https://github.com/espressif/esp-homekit-sdk) as a C mrbgem of PicoRuby.
Nothing here depends on the rest of this repo, except that `qemu.rb` looks for QEMU in `build/qemu` (or `QEMU=`).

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

## Run

Needs ESP-IDF v5.5.4 (`IDF_EXPORT=` for another place), Espressif's QEMU and CRuby 4.

```sh
./fetch.sh                          # SDK and R2P2-ESP32 at the commits of pins.sh, into build/
./build_lightbulb.sh qemu           # the SDK's example, its Wi-Fi helper replaced by QEMU's Ethernet
./build_firmware.sh homekit         # PicoRuby + SDK + app/app.rb
ruby check.rb build/lightbulb-qemu-esp32s3 'lightbulb_set_on : true' 'lightbulb_set_on : false'
ruby check.rb build/homekit-esp32s3
ruby ram.rb build/homekit-esp32s3   # free RAM and stacks of the last check
```

`WIFI_RAM=1` also takes the RAM of `esp_wifi_init()`, `PSRAM=spiram` puts the VM's heap in PSRAM, and
`./build_firmware.sh baseline` is PicoRuby alone.

`check.rb` is the other side, in CRuby (`controller/hap_controller.rb`): pair-setup with the code,
pair-verify, the encrypted session, and writes of the switch.

## Measured (ESP32-S3 under QEMU 9.2.2, ESP-IDF v5.5.4, `-Os`, bytes)

| Build | App image | Internal RAM free after start | Least while pairing |
|---|---|---|---|
| PicoRuby alone | 1,532,496 | 135,848 | - |
| + HomeKit | 1,846,032 | 84,488 | 75,284 |
| + HomeKit, after `esp_wifi_init()` | 2,053,280 | 17,732 | 7,404 |
| + HomeKit, VM heap in PSRAM | 1,853,808 | 256,579 | 247,319 |
| the SDK's lightbulb (C only) | 931,232 | 296,088 | 291,268 |

- The VM's heap of 172 KB is static in the first three rows. All rows but the lightbulb's hold
  QEMU's Ethernet driver; the third holds it next to Wi-Fi.
- The third row has not connected: `esp_wifi_start()` does not return in QEMU, and a connection takes more RAM.
  Without PSRAM that leaves no margin.
- R2P2's app partition is 2 MB, so the Wi-Fi build has 2 % left, and does not fit with IDF's default `-Og`.
- 220 writes lose no RAM. The HTTP task has 5.9 KB of its 12 KB stack left, the VM's task 3.4 KB of 8 KB.

## Known

- With a setup code given as text, the SDK refuses the right code about once in 256 times: when its
  random salt starts with a zero byte, it hashes 15 bytes and sends 16. The next try works. (9 refusals in about 1,190
  tries; a controller that hashes 15 bytes is let in 2 times of 800.) A stored
  salt and verifier (`hap_set_setup_info`) does not go through that code (read, not run).
- The SDK also hashes the shared secret and its own key without leading zeros. A controller that pads them fails to pair
  when one occurs; which of the two Apple's does is not known.
- picoruby-littlefs reads its storage at 0x210000 whatever the partition table says.
- Not checked: a real board, Wi-Fi, Apple's Home app, and use without a home hub. FemtoRuby (mruby/c) has no binding.

## Under QEMU

- `qemu.rb` boots a build; the accessory's port 80 is on 127.0.0.1:18080 (`HAP_PORT`) and its network in `qemu.pcap`.
- GPIO0 always reads 0, which the lightbulb takes for its reset button held for 10 s: `components/app_wifi` drops the button.
- The RAM report goes to a second UART (`heap.log`), since two tasks on the console mix within a line.
- mDNS stays inside QEMU's network: the check reads the announcement from the capture and connects by port.

## License

The SDK is not in this repo. Its MIT license allows use on Espressif's products only, and
certified commercial products need the MFi variant of the SDK.
