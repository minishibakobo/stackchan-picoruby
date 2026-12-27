# HANDOFF

What the next session needs to pick the work up: the current state only, rewritten in
place. README.md is what the robot is and does, CLAUDE.md is how to work on it, work
that is not started is an issue, and reviews and evidence live in the Obsidian vault
under `02_dev_docs/stackchan-picoruby/review/`. Every sha a build takes is in
`acceptance/lock.yml`; the refs it follows are in `Rakefile` and
`build_config/esp32-stackchan.rb`.

## Now

`feat/senses` (PR #55) is the whole of the open work. All that a machine without the
robot can check passes on it: `bin/picorake test` and `bin/picorake r2p2:qemu_check`.
Both pass on Linux and on the Mac, where the Mac VM and the signed iPhone app build too. The
robot, the Mac's daemon and the iPhone have not run it.

It builds on ESP-IDF v5.5.4 (the version R2P2-ESP32 pins), picoruby master after 4.1.0,
spinel 2026.12.22.1, prism 2.1.0 (the one picoruby vendors) and rigor at a commit after
0.5.1 (`docs/rigor.md`). Everything runs on the CRuby 4.1.0 of `.ruby-version`, and the
PicoRuby builds on its ZJIT (`tools/picoruby_build.sh`). The dependencies' work stays on
branches of their own:

| Tree | Repository | Branch the build takes, and what it adds |
|---|---|---|
| R2P2-ESP32 | bash0C7/R2P2-ESP32 | `claude/sleepy-hamilton-7z5dp1`: upstream master + the external build config and component directories, the stack high-water mark, the I2S link, the CoreS3 board files, the partition table |
| picoruby | bash0C7/picoruby | `claude/sleepy-hamilton-7z5dp1`, for the firmware and the Apple builds: upstream master + a BLE peripheral that drops its link by the CONNECT handle and reports a disconnection once, `extern(name, true)` and `const_defined?` so `mrb_open` raises nothing on ESP32, picoruby-i2s, the DRb accept-loop fix, the `blink_led` guard |
| R2P2-darwin | minishibakobo/R2P2-darwin | `claude/stackchan-4.1.0`: main + `SO_NOSIGPIPE` at listen, `BLE_peripheral_disconnect`, hal-task-darwin, an arm64_32 recompile that leaves hal-ble-darwin's Swift build alone, the `mruby-compiler/vendor/prism` include path |
| picoruby-ili9342 | minishibakobo/picoruby-ili9342 | `claude/latest-deps` |
| spinel-mrbgem | minishibakobo/spinel-mrbgem | `claude/sleepy-hamilton-7z5dp1`: `claude/gracious-ritchie-uu8rgt` (the typed entry contract) on spinel 2026.12.22.1 |
| c-mrbgem | minishibakobo/c-mrbgem | `claude/sleepy-hamilton-7z5dp1`, the same commit as `claude/gracious-ritchie-uu8rgt` |
| picoruby-multicore | minishibakobo/picoruby-multicore | `claude/sleepy-hamilton-7z5dp1`: `claude/gracious-ritchie-uu8rgt` with that spinel-mrbgem |

py32-io-expander, scservo, msgpack, foundation-model and vision are at their `main`.

esp-sr is the 3.0.0 release and dl_fft 0.6.0, the version that release names; a newer
dl_fft would be the first thing to suspect in a canceller that QEMU cannot run.

The robot carries the firmware and the app of 8e06f06, whose deploy part is in
`acceptance/results/20261226-170452.md`. It has no `stream_stop`, opens I2S for the
speaker alone and stays silent on a text with a word its dictionary lacks. The app on
the iPhone 16e still makes its own voice for Speak, so this tree's build has to be
installed. The watchOS app is on no device. The CoreS3 is on `/dev/cu.usbmodem1101`;
on another Mac port it left USB several times in one evening.

What QEMU says about the parts it can run: the ear's 32 ms of sound take 3.6 ms, a
camera picture is made small in 20 ms, the lock is held for 0.11 ms at most, and
`internal_least` is 191 KB with I2S, the ear, the canceller and the camera task open,
without BLE and without camera frames.

## Next

What is left is on the robot; one firmware write takes all of it to the CoreS3 (it
needs the owner's go). Stop at the first that fails and look for the cause on the host
or in QEMU.

1. Remove the launchd job of the process the Mac daemon has taken in:
   `launchctl bootout gui/$(id -u)/com.bash0c7.stackchan-sidecar` and
   `~/Library/LaunchAgents/com.bash0c7.stackchan-sidecar.plist`.
2. `acceptance:deploy` (the whole flash layout is written: the app partition is 9 MB and
   storage is at `0x910000`), then `pc:vm_build`, `pc:app_bundle` and `pc:up`.
3. GPIO0 carries MCLK: ten resets, one flash read-back, one power-cycle. If one does
   not boot, `MCLK_PIN` in `boot.rb` goes to -1 (an app write).
4. `acceptance:check`. Its first run is also the first time the echo canceller computes
   anything. If a step fails, take the parts apart with `remote hear_set aec 0` and
   `hear_set barge 0`.
5. `remote hear_probe` ten times with the microphone open; the delay goes to
   `bot.hear delay:` (an app write).
6. By hand, since no machine step judges them:
   - `tell` with an emoji, and `stop` half-way through `play`.
   - The four corners, both sides and the middle of the screen, three times each, with
     `touch listen`.
   - `talk` with interruptions: a person cuts the robot within 0.6 s, and the robot
     alone for ten minutes never cuts itself. `leak`, `over_echo` and `over_noise` move
     the threshold.
   - The camera: start and stop twenty times, a photo while the robot speaks
     (`late:0`), then `watch`. If the head turns away from what moves, the sign in
     `apps/robot/app.rb` changes (an app write).
   - The iOS app on the iPhone 16e: Speak, `Play a file…`, Stop, Chat, Auto, Listen,
     Look, Watch.
   - The robot left running for an hour: `remote stack_free` stays close to what it was
     right after boot.
7. After an app write, `acceptance:app` and `acceptance:check` again.
8. Write down what the next design is decided from, in the report's vault note:
   - `remote hear` while the robot speaks and listens for ten minutes: `aec_us_max` (of the
     32,000 us of a block), `ear_drop`, `starved`, `ear_stack`, `internal_least`.
   - `remote stream` over a whole song: `late` and `gone`.
   - the ten delays of `hear_probe`, and how far apart they are.

   No command tells how idle core 1 is; `aec_us_max`, `ear_drop` and `late` stand in for it.

`bin/picorake acceptance:darwin` then records the iPhone and the hand-off. It builds the
watchOS app before it runs the iPhone, so it stops while the Watch is out of reach:
restart the Watch together with the Mac when `devicectl` lists it as `connecting`, and
keep it unlocked near the Mac.

### After the robot passes: is the sound a library?

Much of `picoruby-stackchan-sound` knows nothing of StackChan. A first drawing of the
line, not a decision:

| Could be a gem of its own | Stays with StackChan |
|---|---|
| I2S both ways at 48 kHz, its rings, clock and filters (`stackchan_duplex.c`, `stackchan_dma_clock.h`, most of `stackchan_line.c`) | the pins, which `stackchan_line.c` has written in |
| the echo canceller (`aec/`) | the text to speech (`engine/`) |
| ADPCM, the search for the delay | what counts as speech and as an interruption, and what the robot does about it |
| | the mouth and the LEDs that follow the loudness |

Weigh the cohesion before cutting. The canceller needs the very samples that were played,
so the output and the microphone belong together; the judgement of speech reads the
canceller's result and turns the output down, so it leans on both sides of the line.
`picoruby-stackchan_logic` holds the ear, the stream and the camera in one instance under
one lock, and a cut through it costs about 18 KB of PSRAM and a second lock. A second user,
such as a Wi-Fi speaker at a higher rate, would show which settings the interface needs.

## The repositories beside this one

Work for the Mac: `rake examples:macos:mruby` and `:mrubyc` in picoruby-multicore, the
README line of c-mrbgem on what they show, and the merge of spinel-mrbgem, c-mrbgem and
picoruby-multicore into their `main`, in that order and without squashing, since each
pins a commit of the one before. spinel-mrbgem waits for a spinel release that holds
matz/spinel#17692: with 2026.12.22.1 its two rubicure `--dynamic` tests fail, which the
robot does not use.

## Going back

Check out the branch `baseline/stackchan-20261107`; every dependency has a branch of
that name (picoruby has `-firmware` and `-darwin`). `acceptance:deploy` there flashes
that firmware, and `pc:vm_build pc:app_bundle` with its `lock.yml` gives the Mac side.
