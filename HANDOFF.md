# HANDOFF

What the next session needs to pick the work up: the current state only, rewritten in
place. README.md is what the robot is and does, CLAUDE.md is how to work on it, work
that is not started is an issue, and reviews and evidence live in the Obsidian vault
under `02_dev_docs/stackchan-picoruby/review/`. Every sha a build takes is in
`check/lock.yml`; the refs it follows are in `Rakefile` and
`build_config/esp32-stackchan.rb`.

## Now

Everything is on `main`, here and in the libraries. The known problems of #56 are fixed as far as
a machine without the robot can check: `bin/picorake test` and `bin/picorake r2p2:qemu_check`
pass on Linux, and on the Mac the VM builds and the iPhone and Watch apps pass their Simulator
batches. `bin/picorake test:changed` runs only the checks that read what changed; `bin/picorake test` still
runs all before a merge. The robot has not run it. No library changed for it. #58, #60, #61 and #62 went in before
the robot ran them, an exception the owner made for these four alone.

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
`check/results/20261228-092058.md`; no item of `check:auto` has run on it. The app on
the iPhone 16e still makes its own voice for Speak, so this tree's build has to be
installed. The watchOS app is on no device. The CoreS3 is on `/dev/cu.usbmodem1101`;
on another Mac port it left USB several times in one evening.

QEMU has no interrupt of I2S and cannot run the canceller. With a task and a wait of the
processor's time in their places, the VM's slowest round with the microphone open is about 50 ms
at the canceller's measured 14 to 33 ms (it was 130 to 160), and 100 ms or less at a steady
28 ms in 11 runs of 12, 129 ms in one (it was 280 to 980). The VM stands before the ear on
core 0, and the two share the core when 110 ms of sound wait. How long the real canceller takes there is for the robot to show:
`remote pace`, and `chunk_us`, `wait_ms_max` and `ear_drop` of `remote hear`.

The iPhone app can pick the robot's face with a small model of its own instead of Apple's
(`Feeling`, off at start). Its tests pass on Linux, and the app switched it in the Simulator; no iPhone has run it.

A cloud session of the environment `stackchan-picoruby` starts with the tools, `vendor/R2P2-ESP32`,
the host VM and picorake in place. The environment's setup script makes them in about four and a half
minutes, and its snapshot starts a later session on `main` in about 3 s; it is made anew after about two
days or when the script changes. The script is kept in the environment's settings, not in this repo. What
it has no time for, spinel and the firmware, `tools/hooks/cloud_prepare.sh` builds and boots under QEMU
in the background when the session starts. That took 6 min 28 s in one container and 8 min 45 s in
another (`/tmp/stackchan-picoruby-debug/prepare.log`), and a `r2p2:qemu_check` after it takes under 20 s.
Until it is done, `bin/picorake` holds back every command but those that build nothing
(`.claude/rules/hooks-and-deps.md` has the list). Lean is in the script too, for the theorems; no session
has started from the script that has it yet.

## Next

The last comment of #56 lists what is left in three parts: what a machine judges, what a person
looks at or listens to, and what the Mac does without the robot. The comments before it say what
was changed for each problem.

1. On the Mac without the robot: `bin/picorake pc:vm_build`, `bin/picorake pc:app_bundle`, and
   `stackchan-apple-simulator` for iOS (with `feeling` in its batch) and watchOS.
2. Take the check sheet of `main` (`bin/picorake check:sheet`) and go through it with `/stackchan-check`.
   Nothing has passed on the robot since 20261226-125221, so the sheet holds nearly every item. The items
   the machine judges do not wait for a person; `check:human` starts when they are all settled. This order,
   the items `watch` and `screen` of the machine and all of `check:human` have run against no robot yet. A person
   gets six items at most; what no person looks at is listed on the sheet and in the result. `hears the Mac` and
   `stops when spoken to` let the Mac speak with `say -v Kyoko`, and that, `stop a sound` and `iPhone chat` have
   run nowhere: how loud the Mac has to be is for the first run to show.
3. On the Mac, approve the `stackchan` MCP server of `.mcp.json` and ask it for `status` and `photo`.
4. `bin/picorake check:filters` only when `voice over the microphone` fails on `ear_drop` or the VM's
   slowest round is far over its 100 ms. The canceller's filter stays 4 until the robot has shown what a
   shorter one leaves.
5. In React on the iPhone, compare the faces with `Feeling` off and on. Apple's model stays the one
   at start until the small one does as well in real talk.

Two checks are left of the cloud session's background build:

- In a new cloud session on `main`: `prepare.log` ends with `rc=0`, and while it builds
  `bin/picorake -T` answers at once and `bin/picorake test` waits. Start the session in the environment
  `stackchan-picoruby`: one that starts in another and switches keeps its machine, which has no ESP-IDF, so
  the hook does nothing. The hook has run in a new session only before the commands that build nothing were
  let through.
- On the Mac: `bin/picorake -T` and `bin/picorake test` run as before. Without `flock` neither lock is
  used, and the hook does nothing outside the cloud.

### Towards 0.0.0

`VERSION` is `0.0.0-dev`. `release/needs.yml` holds what a person has to settle first: that the voice is good as built in. The owner has accepted what the
apps lost when each got one job. The robot's voice is mio-hyo of rubymiotts, and picoruby-yomi gives it
the reading with the accent. It misreads some words (`何か食べに` as ショクベニ, `昔々` as ムカシ, `青巻紙` as アオマキシ); that is
for picoruby-yomi to mend, and its pin is in `engine/mrbgem.rake`. Nobody has heard it from the
robot's speaker, and `Voice::LOUDNESS` (130) only matches the level the voice before it had on a host. `/stackchan-release` starts when a person names the number.

What changed since the robot last ran and only a Mac can show: the Swift of `Recogniser.swift` and both
`ContentView.swift` has not been compiled; the Mac VM has not been built without Foundation Models and
Vision; `plutil` writes the version into the app bundle. Robot, iPhone, Watch and Mac have to be installed from the same
tree, because a controller refuses a robot of another version, and the robot in use now has none.

The Gemfile has the RubyGem `mcp`. A cloud session from a snapshot older than that needs `bundle install` once.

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
