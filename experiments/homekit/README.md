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

## License

The SDK is not in this repo. Its MIT license allows use on Espressif's products only, and
certified commercial products need the MFi variant of the SDK.
