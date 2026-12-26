# HANDOFF

What the next session needs to pick the work up. **Current state only.**

Rewritten in place, never appended to. It carries no history: a reader arriving
cold has no reference point for a past state, so "previously" and "as of
<date>" do not belong here. Nothing durable belongs here either — README.md is
what the robot is and does, CLAUDE.md is how to work on it and what has been
measured, work that is not started is an issue, specs and plans live in
`docs/superpowers/`, and reviews and evidence live in the Obsidian vault under
`02_dev_docs/stackchan-picoruby/review/`.

What a build runs is read from where a machine reads it: `acceptance/lock.yml`
for every sha, `Rakefile` and `build_config/esp32-stackchan.rb` for the refs
the build follows.

## Now

`main` builds on the picoruby 4.1.0 and spinel 2026.12.22.1 releases, ESP-IDF
v5.5.4, prism 2.1.0 and rigor 0.5.1. The dependencies' work stays on their own
branches, not merged into those repositories' `main`:

| Tree | Repository | Branch the build takes |
|---|---|---|
| R2P2-ESP32 | bash0C7/R2P2-ESP32 | `claude/stackchan-4.1.0` (the 0.5.0 release, picoruby at the branch below + the external build config, the stack high-water mark, the I2S link, the CoreS3 board files, the storage offset) |
| picoruby | bash0C7/picoruby | `claude/stackchan-4.1.0`, for the firmware and the Apple builds alike: the picoruby 4.1.0 release + a BLE peripheral that drops its link by the CONNECT handle and reports a disconnection once, `extern(name, true)` and `const_defined?` so `mrb_open` raises nothing on ESP32, picoruby-i2s, the DRb accept-loop fix, the `blink_led` guard |
| R2P2-darwin | minishibakobo/R2P2-darwin | `claude/stackchan-4.1.0` (main + `SO_NOSIGPIPE` set at listen in hal-socket-darwin + `BLE_peripheral_disconnect` in hal-ble-darwin + hal-task-darwin + an arm64_32 recompile that leaves hal-ble-darwin's Swift build alone + only the `mruby-compiler/vendor/prism` include path); `vendor:r2p2_darwin:setup` hands it the picoruby branch above |
| picoruby-ili9342 | minishibakobo/picoruby-ili9342 | `claude/latest-deps` |
| picoruby-py32-io-expander | minishibakobo/picoruby-py32-io-expander | `main` |
| picoruby-scservo | minishibakobo/picoruby-scservo | `main` |
| picoruby-multicore | minishibakobo/picoruby-multicore | `claude/spinel-2026.12.22.1` (main + the boxing-safe integer helpers + the spinel-mrbgem below) |
| picoruby-msgpack | minishibakobo/picoruby-msgpack | `main` (picoruby-multicore's dependency) |
| picoruby-foundation-model | minishibakobo/picoruby-foundation-model | `main` (the Mac VM and the iOS VM) |
| picoruby-vision | minishibakobo/picoruby-vision | `main` (the iOS VM only) |
| spinel-mrbgem | minishibakobo/spinel-mrbgem | `claude/spinel-2026.12.22.1` (fe1ac1c, the commit picoruby-multicore pins) |
| c-mrbgem | minishibakobo/c-mrbgem | `claude/xcode-clang` (e2127ba, `aot/c-mrbgem.pin`: main + dependency lists that Xcode's clang writes); it wraps kana-c-mini and Koyori-TTS Nano for the robot's voice |
| spinel | matz/spinel | the 2026.12.22.1 release (955e161, spinel-mrbgem's `spinel.pin`) |

The robot speaks Japanese by itself, plays sound streamed from the Mac, and
moves its mouth and LEDs to both (README "Audio path").

The robot carries the firmware and the app of 8e06f06, whose deploy part is in
`acceptance/results/20261226-170452.md`; `acceptance:check` has not run on it.
That firmware has no `stream_stop`, so `stackchan stop` and the iPhone's Stop
do not end a sound on it. `r2p2:qemu_check` passes with `stream_stop`.

Seen on the robot with 8e06f06: touch replies, `tell`, `say`, `play` of a 20 s
melody, `chat` in the robot's voice, and faces sent while a sound plays. A
heavily loaded Mac makes gaps in a stream (`remote stream` counts them).
`stack_free` has gone from 3748 to 3636 bytes over a day of use; see #31.

The Mac daemon and sidecar run from this checkout through
`~/Applications/StackchanPico.app` and launchd. Run `pc:up` after a change of
the controller.

The iPhone 16e carries an app from before the streaming calls: its sound does
not play on this firmware. The app of this tree builds and passes its Simulator
batch, and so does the watchOS app; neither is on a device. The CoreS3 is on
`/dev/cu.usbmodem1101`; on another Mac port it left USB several times in one
evening.

The iOS app is built with
`bin/picorake ios:device:lib ios:gen ios:device:build` against
`vendor/picoruby-vision` and `vendor/picoruby-foundation-model` at their
`main`, then
`xcrun devicectl device install app`. `-StackchanPress` (README) runs a button
sequence on the iPhone and logs it to `Documents/press.log`; `devicectl`
launches it only while the iPhone is unlocked.

## Next

1. Write the firmware and the app of this tree to the CoreS3 (it needs the
   owner's go), then `play` a song and `stop` it half-way.
2. Install the iOS app on the iPhone 16e. Check Speak, `Play a file…`, Stop,
   Chat and Auto against the robot.
3. Run `/stackchan-device-acceptance`.

picoruby-multicore has no caller on the robot (only `bench/aot_ab.rb` uses
`AW88298#play_ulaw`). It stays for calculations of the camera.

`claude/spinel-2026.12.22.1` of spinel-mrbgem stays off its `main` until a
spinel release holds matz/spinel#17692. With 2026.12.22.1 its two rubicure
`--dynamic` tests fail with a NameError on a module an `autoload` registered;
the robot does not use `--dynamic`.

Install the Apple Watch app and tap 「顔をかえる」 on it. `devicectl` lists the
Watch as `connecting` and gets no further, so restart the Watch together with
the Mac first; the Watch has to be unlocked and awake near the Mac. Then
`bin/picorake acceptance:darwin` records the iPhone and the hand-off in the
report: it builds the watchOS app before it runs the iPhone, so it stops while
the Watch is out of reach.

The robot reboots now and then (#31) with `A stack overflow in task
picoruby_task`, and the backtrace ends in the FreeRTOS overflow hook. Two
captures hold it, both on the picoruby 0.5.0 firmware. One is right after `[application] disconnected`. The other
came after 15 minutes with no central connected and no
line logged since the last release; twelve minutes of iPhone use and over
twenty releases before it had left `stack_free` at 3640 bytes. With nothing
connected the robot still blinks every 5 s, polls touch and LEDs every 50 ms,
ticks its link loop every 20 ms, and the scheduler steps GC between tasks.

Catch the overflowing call chain with the CPU halted: OpenOCD
(`board/esp32s3-builtin.cfg`) and `xtensa-esp32s3-elf-gdb` against
`vendor/R2P2-ESP32/build/R2P2-ESP32.elf` with hardware breakpoints on
`vApplicationStackOverflowHook` and `panic_abort`, then `info threads` and
`thread apply all bt` on the hit. `/tmp/stackchan-picoruby-debug/arm-overflow-watch.sh`
on this Mac starts both. Attaching resets the board. The CoreS3's USB
interface sometimes stops answering (the serial monitor waits to reconnect and
OpenOCD fails with `libusb_get_string_descriptor_ascii() failed`); only a
power-cycle with the robot's power button brings it back.

## Going back

1. Check out the branch `baseline/stackchan-20261107`. Every dependency also
   has a `baseline/stackchan-20261107` branch at the commit that baseline pins
   (picoruby has `-firmware` and `-darwin`).
2. On the Mac, `rake acceptance:deploy`: it checks every tree out at the
   `acceptance/lock.yml` shas and flashes that firmware.
3. Apple side: `rake pc:vm_build pc:app_bundle` and `rake acceptance:darwin`
   with the same `lock.yml`'s `darwin` values.

## Other work

The features to build next are the touch panel, a microphone that hears while
the robot speaks, and the camera: #53, with the work packages in
`docs/superpowers/plans/`. The touch panel needs no firmware write. The rest is
in the issue tracker (`gh issue list`).
