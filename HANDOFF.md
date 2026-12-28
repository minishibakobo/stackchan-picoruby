# HANDOFF

What the next session needs to pick the work up: the current state only, rewritten in
place. README.md is what the robot is and does, CLAUDE.md is how to work on it, work
that is not started is an issue, and reviews and evidence live in the Obsidian vault
under `02_dev_docs/stackchan-picoruby/review/`. Every sha a build takes is in
`acceptance/lock.yml`; the refs it follows are in `Rakefile` and
`build_config/esp32-stackchan.rb`.

## Now

Everything is on `main`, here and in the libraries. The known problems of #56 are fixed as far as
a machine without the robot can check: `bin/picorake test` and `bin/picorake r2p2:qemu_check`
pass on Linux. The Mac VM and the Apple apps have not been built from this tree, and the robot has
not run it. No library changed for it. #58 and #60 went in before the robot's acceptance, an
exception the owner made for these two alone.

It builds on ESP-IDF v5.5.4 (the version R2P2-ESP32 pins), picoruby master after 4.1.0,
matz/spinel at spinel-mrbgem's `spinel.pin`, prism 2.1.0 (the one picoruby vendors) and rigor
at a commit after 0.5.1 (`docs/rigor.md`). Everything runs on the CRuby 4.1.0 of `.ruby-version`, and the
PicoRuby builds on its ZJIT (`tools/picoruby_build.sh`).

The libraries (R2P2-darwin, spinel-mrbgem, c-mrbgem, picoruby-multicore, ili9342, py32-io-expander,
scservo, msgpack, foundation-model, vision) are at their `main`. Two forks have one branch for
this repo each, `stackchan-picoruby`, a straight line on upstream's master:

| Fork | What the branch adds |
|---|---|
| bash0C7/R2P2-ESP32 | the external build config and component directories, `flash_storage` at the partition table's offset, and on top the submodule pointer to the picoruby branch |
| bash0C7/picoruby | a BLE peripheral reports a disconnection once, `extern(name, true)` and `const_defined?` so `mrb_open` raises nothing on ESP32, the DRb accept-loop fix, the `blink_led` guard |

What is about StackChan or its board is in this repo. Nothing goes to upstream without the
owner's word.

esp-sr is the 3.0.0 release and dl_fft 0.6.0, the version that release names; a newer
dl_fft would be the first thing to suspect in a canceller that QEMU cannot run.

The robot and the Mac's daemon carry 627969b, whose deploy part is in
`acceptance/results/20261228-092058.md`; `acceptance:check` has not run on it. The app on
the iPhone 16e still makes its own voice for Speak, so this tree's build has to be
installed. The watchOS app is on no device. The CoreS3 is on `/dev/cu.usbmodem1101`;
on another Mac port it left USB several times in one evening.

QEMU has no interrupt of I2S and cannot run the canceller. With a task and a wait of the
processor's time in their places, the VM's slowest round with the microphone open is about 50 ms
at the canceller's measured 14 to 33 ms (it was 130 to 160), and 100 ms or less at a steady
28 ms in 11 runs of 12, 129 ms in one (it was 280 to 980). The VM stands before the ear on core 0, and the two share the core when
110 ms of sound wait. How long the real canceller takes there is for the robot to show:
`remote pace`, and `chunk_us`, `wait_ms_max` and `ear_drop` of `remote hear`.

The iPhone app can pick the robot's face with a small model of its own instead of Apple's
(`Feeling`, off at start). Its tests pass on Linux; no VM or app of a Mac has been built with it.

## Next

#56 has, for each problem, what was changed and what the robot has to show, with commands and
values. Its last comment is the VM's delay beside the open microphone, with the comparison of
the canceller's shorter filters (`hear_set filter`), whose length stays 4 until the robot has
shown what they leave.

1. On the Mac, `bin/picorake pc:vm_build`, `bin/picorake pc:app_bundle` and `bin/picorake pc:up`: the
   daemon has a new argument, and `look` runs `pc/stackchan-pico/app/boot_see.rb`.
2. `/stackchan-device-acceptance`: deploy, check, darwin. A person says a sentence to the robot
   when `listen` asks for it; the Mac makes no sound.
3. What no step of it checks is listed in #56.
4. `Feeling` on the iPhone: `stackchan-apple-simulator` up to `status`, then on the device talk in
   React with it off and on, and compare the faces. Apple's model stays the one at start until the
   small one does as well in real talk.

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
