# HANDOFF

What the next session needs to pick the work up: the current state only, rewritten in
place. README.md is what the robot is and does, CLAUDE.md is how to work on it, work
that is not started is an issue, and reviews and evidence live in the Obsidian vault
under `02_dev_docs/stackchan-picoruby/review/`. Every sha a build takes is in
`acceptance/lock.yml`; the refs it follows are in `Rakefile` and
`build_config/esp32-stackchan.rb`.

## Now

Everything is on `main`, here and in the libraries. What a machine without the robot can check
passes on the Mac: `bin/picorake test`, `bin/picorake r2p2:qemu_check` and the Mac VM, and the
iPhone and Watch apps link for a device. The robot has not run this tree.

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

What QEMU says about the parts it can run: the ear's 32 ms of sound take 3.6 ms, a
camera picture is made small in 20 ms, the lock is held for 0.11 ms at most, and
`internal_least` is 191 KB with I2S, the ear, the canceller and the camera task open,
without BLE and without camera frames.

## Next

#56 holds what the robot showed: speech breaks up while the microphone is open, `listen` gives
no words, the first `look` fails, a tap shows no answer, the head touches answer unkindly, and
steps of `acceptance:check` do not fit the robot.

1. Fix #56 off the robot, a failing test first. It says which items a cloud session can check, and
   has what the Mac measured.
2. Back on the Mac, `/stackchan-device-acceptance`: deploy, check, darwin. What it does is in its `SKILL.md`; what
   it does not check yet is in #56.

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
