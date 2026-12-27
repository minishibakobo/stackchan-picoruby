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
| R2P2-ESP32 | bash0C7/R2P2-ESP32 | `claude/stackchan-4.1.0` (the 0.5.0 release, picoruby at the branch below + the external build config and component directories, the stack high-water mark, the I2S link, the CoreS3 board files, the storage offset) |
| picoruby | bash0C7/picoruby | `claude/stackchan-4.1.0`, for the firmware and the Apple builds alike: the picoruby 4.1.0 release + a BLE peripheral that drops its link by the CONNECT handle and reports a disconnection once, `extern(name, true)` and `const_defined?` so `mrb_open` raises nothing on ESP32, picoruby-i2s, the DRb accept-loop fix, the `blink_led` guard |
| R2P2-darwin | minishibakobo/R2P2-darwin | `claude/stackchan-4.1.0` (main + `SO_NOSIGPIPE` set at listen in hal-socket-darwin + `BLE_peripheral_disconnect` in hal-ble-darwin + hal-task-darwin + an arm64_32 recompile that leaves hal-ble-darwin's Swift build alone + only the `mruby-compiler/vendor/prism` include path); `vendor:r2p2_darwin:setup` hands it the picoruby branch above |
| picoruby-ili9342 | minishibakobo/picoruby-ili9342 | `claude/latest-deps` |
| picoruby-py32-io-expander | minishibakobo/picoruby-py32-io-expander | `main` |
| picoruby-scservo | minishibakobo/picoruby-scservo | `main` |
| picoruby-multicore | minishibakobo/picoruby-multicore | `claude/sleepy-hamilton-7z5dp1` (`aot/multicore.pin`: `claude/spinel-2026.12.22.1` + tasks that keep running on a core, and a lock); not in its `main` |
| picoruby-msgpack | minishibakobo/picoruby-msgpack | `main` (picoruby-multicore's dependency) |
| picoruby-foundation-model | minishibakobo/picoruby-foundation-model | `main` (the Mac VM and the iOS VM) |
| picoruby-vision | minishibakobo/picoruby-vision | `main` (the iOS VM only) |
| spinel-mrbgem | minishibakobo/spinel-mrbgem | `claude/spinel-2026.12.22.1` (fe1ac1c, `aot/spinel-mrbgem.pin`) |
| c-mrbgem | minishibakobo/c-mrbgem | `claude/xcode-clang` (e2127ba, `aot/c-mrbgem.pin`: main + dependency lists that Xcode's clang writes); it wraps kana-c-mini and Koyori-TTS Nano for the robot's voice |
| spinel | matz/spinel | the 2026.12.22.1 release (955e161, spinel-mrbgem's `spinel.pin`) |

The robot speaks Japanese by itself, plays sound streamed from the Mac, and
moves its mouth and LEDs to both (README "Audio path"). `feat/senses`, on top of
`feat/robot-speech` (PR #54), adds the touch panel, the camera and a microphone that
hears while the robot speaks (README "Listening and seeing", #53). Its suites and host
tests pass; none of it has run on the robot.

The robot carries the firmware and the app of 8e06f06, whose deploy part is in
`acceptance/results/20261226-170452.md`; `acceptance:check` has not run on it.
That firmware has no `stream_stop`, and it opens I2S for the speaker alone.
`stack_free` has gone from 3748 to 3636 bytes over a day of use on it, which is the division of #31 below.

QEMU lacks two instructions the echo canceller is made of (`recip0.s` and
`EE.FFT.*`), so `r2p2:qemu_check` opens and closes it and never runs it. The first
sound it cancels is on the robot; `stackchan remote hear_set aec 0` leaves it out.

What the ear, stream and camera tasks decide is Ruby that spinel compiles
(`mrbgems/picoruby-stackchan_logic`). It gives the bytes the C before it gave (100 random runs of the
ear and the stream), and the ESP32-S3 in QEMU gives the bytes of the host. None of it has run on the
robot. In QEMU the ear's 32 ms of sound take 3.6 ms, nearly all of it the filters in C, a camera
picture is made small in 20 ms, and the lock is held for 0.11 ms at most.

The ear, voice and camera tasks and the lock between them are picoruby-multicore's
(`multicore_task.h`). The commit before it made them with FreeRTOS here; if the tasks misbehave on
the robot, `git revert --no-edit e1aaffc^..HEAD` on a branch of its own brings those back to compare.

Opened by hand in QEMU, beyond what the gate runs: I2S accepts the full-duplex settings, the ear task
keeps 4844 of its 6144 bytes with no sound to work on, and a camera whose sensor does not answer fails,
stops and starts again without losing internal RAM. With I2S, the ear, the echo canceller and the camera
task opened, `internal_least` is 191 KB; that is without BLE and without the camera's frames. By the
disassembly, the canceller needs at most about 1.6 KB of the ear task's stack.

The Mac daemon runs from this checkout through `~/Applications/StackchanPico.app` and
launchd. It holds the AI replies and the transcription, which a second process (the
sidecar) did before; the first `pc:up` of this tree removes that job. The one process has
run on Linux with a stub mind and a fake radio, not on the Mac. Run `pc:up` after a change of
the controller.

The robot makes every voice; the Mac and the iPhone only send it sound files. The app
on the iPhone 16e still makes its own voice for Speak, so the build of this tree has
to be installed. Its Stop, Listen, Look and Watch need the new firmware. The watchOS
app is not on a device. The robot's present firmware stays silent on a text with a
word its 44K dictionary lacks; the new one has 228K words, leaves out what it cannot
read and speaks the rest. The CoreS3 is on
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

What is left is on the robot; one firmware write takes all of this to the CoreS3 (it
needs the owner's go). Stop at the first that fails and look for the cause on the host
or in QEMU.

1. `acceptance:deploy` (it runs `r2p2:qemu_check` first; the app partition grows to 9 MB
   and storage moves to `0x910000`, so the whole flash layout is written), then
   `pc:vm_build`, `pc:app_bundle` and `pc:up`.
2. GPIO0 carries MCLK: ten resets, one flash read-back, one power-cycle. If one does
   not boot, `MCLK_PIN` in `boot.rb` goes to -1 (an app write).
3. `acceptance:check`. It covers sound at 48 kHz, the microphone, the echo canceller's
   time and RAM, what the Mac says turned into words, a photo, the touch panel, and
   what it covered before. Its first run on this firmware is also the first time the
   echo canceller computes anything. If a step fails, take the parts apart with
   `remote hear_set aec 0` and `hear_set barge 0`.
4. `remote hear_probe` ten times with the microphone open; the delay goes to
   `bot.hear delay:` (an app write).
5. By hand, since no machine step judges them:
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
6. After an app write, `acceptance:app` and `acceptance:check` again.
7. Write down what the next design is decided from, in the report's vault note:
   - `remote hear` while the robot speaks and listens for ten minutes: `aec_us_max` (of the
     32,000 us of a block), `ear_drop`, `starved`, `ear_stack`, `internal_least`.
   - `remote stream` over a whole song: `late` and `gone`.
   - the ten delays of `hear_probe`, and how far apart they are.

   - `remote stack_free` after more than 36 minutes without a reset (#31): close to what it was
     right after boot.

   No command tells how idle core 1 is; `aec_us_max`, `ear_drop` and `late` stand in for it.

### After the robot passes: is the sound a library?

Much of `picoruby-stackchan-sound` knows nothing of StackChan. A first drawing of the line, not a
decision:

| Could be a gem of its own | Stays with StackChan |
|---|---|
| I2S both ways at 48 kHz, its rings, clock and filters (`stackchan_duplex.c`, `stackchan_dma_clock.h`, most of `stackchan_line.c`) | the pins, which `stackchan_line.c` has written in |
| the echo canceller (`aec/`) | the text to speech (`engine/`) |
| ADPCM, the search for the delay | what counts as speech and as an interruption, and what the robot does about it |
| | the mouth and the LEDs that follow the loudness |

Weigh the cohesion before cutting. The canceller needs the very samples that were played, so the
output and the microphone belong together; the judgement of speech reads the canceller's result and
turns the output down, so it leans on both sides of the line. `picoruby-stackchan_logic` holds the
ear, the stream and the camera in one instance under one lock, and a cut through it costs about
18 KB of PSRAM and a second lock. One user is little to draw an interface from: a second one, such as
a Wi-Fi speaker at a higher rate, would show which settings it needs.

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

The reboots of #31 (`A stack overflow in task picoruby_task`) come from Integers past 32 bits.
`Machine.uptime_us` becomes one 36 minutes after boot, and the idle loop divided it on every
tick. In the firmware of December 1, built again and run in QEMU, `mrb_bint_div`, the
conversion of its divisor and the GC that freed an old value took 2.1 KB each of the 8 KB stack,
and it stopped within seconds of the 36th minute with the robot's own message. In the
mruby of today only the division still took that much. Now it takes 112 bytes
(`MRB_BIGINT_POOL_SIZE=0`), the loop counts milliseconds, `r2p2:qemu_check` fails when an Integer
past 32 bits goes deep into the stack, and an overflow stops where it happens and prints the
calls that led there (`CONFIG_FREERTOS_WATCHPOINT_END_OF_STACK`). On the robot, leave it running
for an hour and read `remote stack_free`. The LoadProhibited panic of October 11 in the same
issue was another fault, the BLE heartbeat timer that touched the VM; the firmware since
November 7 does not have it.

## Going back

1. Check out the branch `baseline/stackchan-20261107`. Every dependency also
   has a `baseline/stackchan-20261107` branch at the commit that baseline pins
   (picoruby has `-firmware` and `-darwin`).
2. On the Mac, `rake acceptance:deploy`: it checks every tree out at the
   `acceptance/lock.yml` shas and flashes that firmware.
3. Apple side: `rake pc:vm_build pc:app_bundle` and `rake acceptance:darwin`
   with the same `lock.yml`'s `darwin` values.

## The gems beside this repository

spinel-mrbgem, c-mrbgem and picoruby-multicore have newer branches (`claude/gracious-ritchie-uu8rgt`),
which the pins here do not follow and do not need. What is left of them is work on the Mac: two
`rake examples:macos` runs, a line of c-mrbgem's README, and the merge of the three into their `main`,
in that order and without squashing, since each pins a commit of the one before. The list and the
commits are in [the comment on PR #55](https://github.com/minishibakobo/stackchan-picoruby/pull/55#issuecomment-8109959164).

## Other work

What is not started is
in the issue tracker (`gh issue list`).
