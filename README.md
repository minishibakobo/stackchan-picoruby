# stackchan-picoruby

A personal port of [Stack-chan](https://github.com/stack-chan/stack-chan) to
[PicoRuby](https://github.com/picoruby/picoruby), running on
[R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) on the
[M5Stack StackChan AI Desktop Robot (CoreS3)](https://www.switch-science.com/products/11129).
It is a work in progress; APIs, protocols, and the build flow can change.

The version is in [`VERSION`](VERSION) and nowhere else: the robot's app, the iPhone and Watch apps, the
Mac's daemon and the MCP server take it from there. The robot answers its version and the commit of its
app (`remote about`), and a controller of another version says so and does not connect. A person says when
a version is released (`/stackchan-release`).

Stack-chan is a robot for the M5Stack platform, created by Shinya Ishikawa and
the Stack-chan community.

## Acknowledgement

- The [Stack-chan](https://github.com/stack-chan/stack-chan) project by Shinya
  Ishikawa and the community for the hardware design, the face, and the
  concept. The official C++ firmware (referenced read-only as [m5stack/StackChan](https://github.com/m5stack/StackChan))
  is the source for pin assignments and cold-boot sequences.
- [PicoRuby](https://github.com/picoruby/picoruby) by
  [@hasumikin](https://github.com/hasumikin) and contributors.
- [R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) for the ESP32 port.

## Architecture

```
+-----------+     BLE, dRuby pair 6e400004/5          +---------------------+
|  macOS    | <--------------------------------------> |  CoreS3 / R2P2      |
|  iPhone   |                                          |  PicoRuby + mrbgems |
|  Watch    |                                          |  LCD / LED / servo  |
+-----------+                                          |  / BLE / speaker    |
                                                       +---------------------+
```

The CoreS3 is an I/O endpoint. It renders faces, drives the 12-pixel WS2812 RGB
ring, moves the two feedback servos, plays audio through the AW88298 amplifier,
reads its touch panel, hears through its microphone, takes pictures,
advertises its dRuby service, and waits for commands.

The controllers — the macOS daemon and the iPhone and Apple Watch apps — are
the orchestrators, each with its own job: the iPhone app is the one people use (talk, camera, React,
music), the Mac is for debugging and for the checks, with an MCP server, and the Watch is a small
remote control for a demo nobody attends. They send commands (face, LED, servo position, audio)
and read the reply lines (an ACK or ERR line plus a detail line).

Every command, reply, head touch and audio clip travels as dRuby over BLE on the
service's characteristic pair (`6e400004` write, `6e400005` notify; the UUIDs sit on the Nordic UART base `6e40xxxx`).
The controller calls the robot's front object; a command is a Hash such as
`{ "F" => 2 }` or `{ "YL" => 40, "PU" => 10, "T" => 600 }` (`StackChan::Controller::SendBuilder` makes it), and the reply is the lines
the robot answers with. The robot checks a whole command before any part of it runs, and answers `?` to one
with a part it cannot do.

Speech is always made by the robot: `say` sends a text, and the robot synthesizes
it. To a controller the robot is otherwise a speaker, and a sound file is streamed with dRuby calls: `stream_open` with a
subtitle, `stream_push` for each part, `stream_finish`, then polling `sounding`.
What the robot
hears and sees goes the other way in parts the controller asks for:
`hear_read` and `camera_part`.

## Code layout

`bin/picorake` fetches the first two trees when it starts, and
`bin/picorake vendor:setup` the third, into `vendor/` (gitignored, never hand-placed):

```
vendor/R2P2-ESP32/    picoruby/R2P2-ESP32. Device firmware build tree.
vendor/picoruby/      picoruby/picoruby, for the robot and the tests here.
vendor/R2P2-darwin/   minishibakobo/R2P2-darwin. Apple platform: builds the Mac
                      PicoRuby VM and the iOS / watchOS apps from this repo's
                      apps/ and build_config/ (its vendor/picoruby is a second
                      clone at the same commit). See
                      "macOS side" below.
```

The firmware's gem list is `build_config/esp32-stackchan.rb`; the `r2p2:*`
tasks put it in the place of R2P2-ESP32's own config without touching that tree
(`lib/idf_components.rb`). Three hardware-driver mrbgems (LCD,
PY32 I/O expander, servo) are separate `minishibakobo/picoruby-*` repos that config
fetches straight from GitHub (`conf.gem github:`) — no local clone or
vendoring needed for those. The AOT kernels and
picoruby-multicore go in as gem dirs; R2P2-ESP32 compiles every listed gem's
`ports/esp32` sources, multicore's among them. The board's settings are here too:
`build_config/partitions.csv`, `build_config/*.sdkconfig`, and the ESP-IDF
components in `mrbgems/picoruby-stackchan-{board,sound,camera}/idf`, which
ESP-IDF takes from `COMPONENT_DIRS`.

The robot's behaviour is one DSL file; the engine gem does everything else:

```
apps/robot/app.rb    The autostart payload: requires and one
                     `StackChan.robot do |bot| ... end.run` naming the faces,
                     the face index, the reactions to head touch, taps and
                     motion, the blink, and the speaker and microphone settings.
mrbgems/             picoruby-stackchan-robot (the engine: DSL, cold-boot
                     init sequence, BLE peripheral, command dispatcher, face
                     rendering, voice, ear, camera, tick loop, dRuby front),
                     picoruby-stackchan-led (WS2812 ring), picoruby-si12t
                     (head touch), picoruby-ft6336 (touch panel), picoruby-es7210
                     (microphone codec), picoruby-aw88298 (amp),
                     picoruby-stackchan_logic (what the ear, stream and camera
                     tasks decide: Ruby that spinel compiles, called on both cores),
                     picoruby-stackchan-sound (I2S both ways, the voice, the
                     stream, the echo canceller), picoruby-stackchan-camera
                     (the camera task) and picoruby-stackchan-board (the task
                     stack left, letting the BLE central go); these four
                     are built into the firmware,
                     picoruby-stackchan-feeling (a small model that picks a face
                     for a sentence, in the iPhone app's VM),
                     picoruby-drb-ble (dRuby over BLE),
                     picoruby-stackchan-controller (the Mac-side engine:
                     `StackChan.controller` DSL, BLE central, link
                     hold/keepalive/reconnect, daemon, CLI, calibration,
                     send builder and error hierarchy, which the Mac loads
                     as source). The device-side gems in Ruby are prepended to
                     the app by tools/device.rb before compiling app.mrb.
apps/mac/app.rb      The Mac's behaviour: one `StackChan.controller do |c|
                     ... end` naming the CLI's actions (face, led, servo,
                     torque, selftest, tell, play, stop, photo, watch, listen)
                     and the link hold time.
apps/ios/            The iPhone app: app.rb (one `StackChan.controller`) plus
                     the Swift shell and XcodeGen project.yml.
apps/watchos/        The Apple Watch app, laid out the same way.
aot/kernels/         Ruby compiled ahead of time (spinel, spinel-mrbgem) into the
                     firmware: glyph expansion and motion
                     detection on core 0. See aot/README.md.
build_config/        picoruby build configs: the firmware
                     (esp32-stackchan.rb), the host test VM, the VM of
                     mutation:run, the Mac VM and the iOS / watchOS VMs.

pc/stackchan-pico/         Launchd and process glue for the macOS side: the
                           `stackchan` wrapper, the boot files, the Mac's sound
                           (a sound file's samples, what was heard as text), the fake BLE radio and the app bundle's plist. See
                           pc/stackchan-pico/README.md.
pc/transcribe/             The Japanese speech recogniser that the daemon runs as a
                           command (Swift).

test/                      Host tests (picotest on a host PicoRuby VM, reusing
                           vendor/picoruby).
test-host/                 CRuby tests for the Rakefile, bin/picorake, tools/,
                           lib/ and check/.
theorems/                  Lean proofs of what holds for every run, and the check
                           that their models do what the code does.
check/                     What is checked before a merge: definition.yml says it,
                           sheet.rb makes the check sheet of a change from it,
                           lock.yml pins the one firmware, runner.rb and ops.rb
                           drive the robot, results/ holds the reports.
tools/                     The CRuby scripts behind the tasks, the dependency
                           guard, the push and device hooks and the AOT setup
                           script.
lib/                       Ruby the tasks use: the picomodem uploader
                           (lib/deploy/), board and lock lookup, QEMU gate,
                           flash identity and the launchd lifecycle.
Rakefile                   build, flash, deploy, vendor fetch, and BLE smoke
                           tasks, run by picorake.
bin/picorake               Builds picorake (build_config/picorake.rb) and runs
                           the Rakefile with it.
```

Host tests run the device-side logic on a host PicoRuby VM through picotest.
The device suite loads the robot gem (all but its `< BLE` peripheral) with
fakes for the display, LEDs, servos and touch, and evaluates
`apps/robot/app.rb` with its requires stripped and `Robot#run` stubbed, so the
app's handlers are exercised without the device. The pc suite loads the
controller gem's mrblib and `apps/mac/app.rb` as they are, against a `BLE`
stub, `FakeRadio` (which can drop the link and refuse connects) and
`FakeRobotRadio`, with an injected clock. Device interaction (build, flash, deploy, capture) goes through the
`stackchan-device-*` skills, which wrap the `r2p2:*` tasks.

## Setting up a new machine

Prerequisites are listed under "Development environment" below; install those
first. Nothing here needs hand-placed sibling clones — every dependency is
either fetched by a task or pulled from GitHub at build time.

Tasks run through `bin/picorake` (`bin/picorake -T` lists them). Its first run
clones `vendor/R2P2-ESP32/` and builds
[picorake](https://github.com/minishibakobo/picorake) into `build/picorake/`
with CRuby's `rake`, a C compiler and OpenSSL.

```bash
git clone https://github.com/minishibakobo/stackchan-picoruby.git
cd stackchan-picoruby
bundle install
bin/picorake vendor:setup              # clone both build trees and the picoruby
                                       # each one builds from (several GB, slow)
```

### Device (ESP32-S3)

```bash
bin/picorake r2p2:setup                # 10-20 min; first time, and after a target switch
bin/picorake r2p2:build_flash_appmrb SRC=apps/robot/app.rb
```

`r2p2:setup` rebuilds the host mruby and runs `idf.py set-target esp32s3`.
Skipping it leaves the target at the default `esp32`, which fails to link with an
IRAM overflow. The second command builds the firmware and bakes
`apps/robot/app.rb` into the littlefs storage partition as `/home/app.mrb`, so
the robot autostarts it. Both need the CoreS3 attached over USB-C.

Every task that flashes firmware first boots the same tree under QEMU
(`r2p2:qemu_check`) and refuses to flash on a FAIL. The gate runs
`bin/picorake qemu:setup`, which downloads the pinned QEMU into `build/qemu/`; on macOS
that QEMU needs `brew install libgcrypt glib pixman sdl2 libslirp`.

Every task that opens the serial port finds the CoreS3 by its USB serial number,
not by port name: port names follow the USB socket, and every ESP32-S3 enumerates
under the same product name. Put the CoreS3's serial in `.stackchan-usb-serial`
(gitignored) or `STACKCHAN_USB_SERIAL`; `bin/picorake r2p2:boards` lists the boards on USB
without opening any port. With several ESP32-S3 boards attached and no serial
set, the tasks stop rather than pick one. They also take the
`~/.cache/r2p2-device-locks/esp32.lock` that
[R2P2-dev-harness](https://github.com/minishibakobo/R2P2-dev-harness) takes, so
sessions driving boards from either repository wait for each other.

Day-to-day iteration on the application alone does not reflash the firmware — use
the `stackchan-device-app` skill, which uploads only `app.mrb`.

### macOS side

The Mac VM (`build_config/darwin-stackchan-pc.rb`) carries no StackChan code;
the daemon and the CLI load it from this checkout. It is built,
then wrapped in an app bundle, because macOS grants CoreBluetooth through TCC
to a bundle identity:

```bash
bin/picorake pc:vm_build               # vendor/R2P2-darwin/build/host/bin/picoruby
bin/picorake pc:app_bundle             # -> ~/Applications/StackchanPico.app (STACKCHAN_PICORUBY_APP= elsewhere)
bin/picorake pc:up                     # start the daemon under launchd
pc/stackchan-pico/bin/stackchan status
pc/stackchan-pico/bin/stackchan face joy
```

Re-run `pc:app_bundle` after every `pc:vm_build`: it copies the new VM into the
bundle and signs it ad hoc with the designated requirement
`identifier "com.bash0c7.stackchanpico"`, which is what the TCC grant follows.
`pc:up` runs the daemon as a LaunchAgent whose program is the binary inside
that bundle, so it uses the bundle's grant; the same binary started from a
shell runs under the terminal app's grant instead.

`pc:up` (re)creates one launchd job and succeeds once the daemon answers
`status` with `connects` of at least 1; a `link=busy` answer fails it unless
`ALLOW_BUSY=1`. Its env, baked into the plist it writes:

| Env | Meaning |
|---|---|
| `BLE_FAKE=1` | the daemon uses `pc/stackchan-pico/app/fake_ble.rb` instead of the radio |
| `ALLOW_BUSY=1` | accept a daemon whose robot is held by another controller or unreachable |
| `PREFIX=` | advertised name prefix to look for (default `StackChan`) |
| `STACKCHAN_PORT=` | daemon port (default 8787); `bin/stackchan` reads the same variable |
| `STACKCHAN_LOGDIR=` | `daemon.log` and the daemon's work files (default `/tmp/stackchan-pico`) |
| `STACKCHAN_PICORUBY_APP=` | the app bundle (default `~/Applications/StackchanPico.app`) |
| `NS=` | launchd label namespace, for a second daemon |

`bin/picorake pc:down` boots the job out and removes its plist.

The iPhone and Apple Watch apps are `apps/ios` and `apps/watchos`: one
`App = StackChan.controller do |c| … end` each, one button per action. They
build on a Mac with Xcode and XcodeGen through `vendor/R2P2-darwin`:

```bash
bin/picorake ios:lib ios:gen ios:build   # Simulator build
bin/picorake ios:device:all            # the connected iPhone (DEVELOPMENT_TEAM in apps/ios/project.yml)
bin/picorake watchos:device:all        # the connected Apple Watch
```

`bin/picorake ios:run` (and so `ios:all`) stops at `open -a Simulator`. To build and
start an app in the Simulator, use the `stackchan-apple-simulator` skill: `bin/picorake`
builds it, and `xcrun simctl` starts it with `-StackchanBatch "actions"` and reads its
console, without a window.
Device builds are signed and need a valid Apple Development certificate.

The Watch app is the demo's remote control: one button starts it and stops it, two set the volume.
It connects by itself.

Both apps have this automatic mode: the app calls `auto_start` once, `auto_step`
about every 1.5 seconds, and `auto_stop` at the end. Each step sets the LEDs and
the face from fixed cycles and moves the head to the next pose; the head moves
again only after 3 seconds of rest. On the iPhone every fifth step asks Apple
Intelligence (Foundation Models) for a reply instead — to a head touch if there
was one, else to the next fixed question — and the robot speaks the reply in
its own voice. On the iPhone the model also picks the robot's face with each reply.

`Feeling` changes who picks that face, and changes it back when pressed again. The app
starts with Apple's model. The other one is a 130 KB model of this repo
(`mrbgems/picoruby-stackchan-feeling`): Apple's model then writes the reply only, and the
small one picks the face from its words, or none when it is not sure, and the robot goes on
with the face of the mode. A press also starts a new conversation. How often the small model
is right, and where its sentences come from, is in the gem's README.

The iPhone app also has a `React` mode (`react_start`, `react_step`,
`react_stop`), which watches the front camera (picoruby-vision) instead of
cycling. New text held up to the camera is corrected by the model, shown on the
robot and becomes the question, and a face appearing in front of an empty
camera gets a greeting; these come at most once every 20 seconds. While a face
is in view, the robot copies its expression (smile, joy, surprised, sad, angry
or neutral, from the mouth and brow shape) and turns its head the way the face
is turned, without the 3-second rest: when the person looks to their right, the
robot looks to its left, so both look the same way. This is the only thing that
moves the head in React; greetings, text and replies do not. Stand the iPhone
upright next to the robot, its front camera facing the same way as the robot.
Every fifth step talks with
the model while a face is in view, and the question carries that face's
expression. With no face in view the robot stays still. The first line of each
step's output names the matched expression with its mouth, brow and turn
numbers (`auto expression=smile open:10 smile:6 brow:10 turn:-20`). While React
runs, the app shows the camera with a box on each face and each recognized
line, next to the output. The iPhone app also has a
`Chat` button: it sends the text field to the model and the robot shows and
speaks the reply. A button does not wait for the one before it: while the model thinks
about a chat, the face, LED and head buttons still move the robot. A pressed
button stays greyed until its action is done and its reply has been spoken,
and Speak, which has the robot speak the text field, stays greyed while any action is under way.

`Listen` hears one utterance through the robot's microphone, turns it into words on
the iPhone (Speech framework) and answers it as Chat does. `Talk`, or a tap on the robot's
screen while no mode runs, does so again and again until nobody speaks for 20 seconds, and
the robot falls silent when someone speaks over it. `Look` takes a photo with
the robot's camera, reads faces and text from it (picoruby-vision) and has the robot
talk about them. `Watch` keeps the robot's camera on for a minute, and the robot
turns towards what moves.

`Play a file…` streams a music file of the iPhone to the robot, under its name as
the subtitle, and `Stop` ends the sound at once.

Launched with `-StackchanBatch "connect;face joy"` an app runs those actions,
prints each output line as `[batch] <line>`, then `[batch] end`, and exits.
Launched with `-StackchanPress "connect;tell こんにちは;wait 1;chat 元気？"` the
iPhone app presses those buttons in that order (`wait` pauses for seconds,
`music <file>` plays a file of the app's `Documents`, `stop` stops it) and
writes each call to the VM and its result, with a timestamp, to
`Documents/press.log` in its container:

```sh
xcrun devicectl device process launch --terminate-existing --device <udid> -- com.bash0c7.picoruby.Stackchan -StackchanPress "connect;tell こんにちは;wait 1;chat 元気？"
xcrun devicectl device copy from --device <udid> --domain-type appDataContainer --domain-identifier com.bash0c7.picoruby.Stackchan --source Documents/press.log --destination press.log
```
`bin/picorake check:iphone` builds both apps for the device, runs the iPhone app
that way against the robot, and hands the robot Mac → iPhone → Mac, when the check
sheet asks for it. The Apple Watch app is driven by hand
or in the Simulator: a watch nobody has woken does not run an app in the
foreground, and the Mac cannot wake it.

### Tests

```bash
bin/picorake picotest:build            # host picoruby VM from build_config/picoruby-test.rb
bin/picorake test:changed              # while developing: only the checks that read what changed since they passed here
bin/picorake test                      # everything a machine without the robot can check: rigor, the PicoRuby suites, the CRuby tests, the theorems
SUITE=pc FILTER=central bin/picorake test   # one PicoRuby suite, test files whose name contains FILTER
bin/picorake test:host                 # only the CRuby tests (test-host/)
bin/picorake theorems:check            # only the theorems
bin/picorake r2p2:qemu_check           # the firmware, booted in QEMU
bin/picorake mutation:build            # the two VMs that mutation:run uses, beside the test VM
GEM=si12t bin/picorake mutation:run    # changes one place of a gem's source at a time and lists the changes its tests miss
```

`bin/picorake test` runs one process per CPU and prints the output of what failed.
It needs [Lean](https://lean-lang.org) for `theorems/`: [elan](https://github.com/leanprover/elan)
fetches the version `theorems/lean-toolchain` names, or `LEAN_BIN` names its `bin` directory.

`bin/picorake test:changed` skips a check only while every file it reads, the build trees under
`vendor/` and the compilers are as they were when it last passed on this machine
(`build/test/passed.json`; `test` writes it too). `lib/test_inputs.rb` says which files each check
reads. A file it does not name runs every check, and so does a new machine or a new picoruby. It
says when `r2p2:qemu_check` has not passed with what it reads now, and `QEMU=1` runs that too; a
`r2p2:qemu_check` run by hand is not recorded. `TIMES=1` prints the seconds of each check. Before
a merge, run `bin/picorake test`, which skips nothing.

`bin/picorake test:inputs` runs every check under `strace` (Linux) and fails on one that reads a
file `lib/test_inputs.rb` does not say. Run it after adding a check or giving one a new file to read.

`r2p2:qemu_check` builds the firmware only when something it is made of has changed
(`lib/firmware_inputs.rb`), and boots it in three machines at once, so three interleavings
of the two cores have to pass.

`bin/picorake test` reads the source of `picoruby-scservo`, which is fetched from GitHub at
firmware-build time rather than vendored here, and runs the Mac's daemon on the host VM that the firmware
build makes. So build the firmware once first; `bin/picorake r2p2:qemu_check` does, without a robot.

The test VM builds as `host-picotest` and the firmware's own host tools build as
`host`, so a firmware build cannot reach it. They are separate because mruby
does not treat MRUBY_CONFIG as a dependency of objects it has already built:
with one build directory, whichever config ran last keeps what the other
left, and every suite fails with `uninitialized constant Picotest`.

`bin/picorake mutation:run` tells whether the tests of a gem notice a wrong source. `GEM` is one of:

| `GEM` | What is changed | Which tests judge |
|---|---|---|
| `stackchan-led` `si12t` `ft6336` `es7210` `aw88298` `drb-ble` | the gem's `mrblib/` | the gem's own `test/` |
| `stackchan-controller` | its `mrblib/` | `test/pc/` |
| `stackchan-robot` | its `mrblib/` without `peripheral.rb`, which no test loads | `test/device/` |
| `stackchan-camera` `stackchan-feeling` | its C (but not `src/mruby/`) and, for the second, `mrbgems/picoruby-stackchan-feeling/lib/bytes_header.rb` | the gem's test in `test-host/` |
| `stackchan_logic` | the kernels and `src/stackchan_desk.c` | `kernel_*` of `test-host/` in CRuby first, then `barge`, `camera`, `ear` and `stream` of the compiled kernel |

`SOURCE` narrows it to the files whose path contains it, `JOBS` is how many run at once and `TIMEOUT` how many seconds
one test may take. The first three rows run in a VM with the gems of the test VM but without its checks of the
memory (`PICOTEST_VM_FAST=1`), which make `test/pc/` 30 times as slow; `PICOTEST_VM=` names another. What changes the source is a VM of its own
(`build_config/picoruby-mutation.rb`, [picoruby-picotest-mutation](https://github.com/minishibakobo/picoruby-picotest-mutation)),
so the test VM gets no gem that the firmware lacks. The last two rows are for CRuby and the C compiler
(`tools/mutation_host.rb`; `lib/c_mutants.rb` finds the places in C). A change that does not
compile is left out of the count. They build through [ccache](https://ccache.dev), or each changed kernel takes a minute.

It exits with 1 while a change survives, and some that survive mean nothing, such as `@x = nil` changed to `nil`. So it
is no part of `bin/picorake test`; read the list. `docs/mutation.md` has the survivors that were looked at, and why each
of them stays.

A changed source is wrong code that runs, so run it in a container. `tools/mutation_box.sh` does: no network, and the
checkout cannot be written to. It needs the VMs built on Linux, on the system of the image (here Ubuntu 24.04), whose `/usr`
it takes; the VMs that a Mac builds do not run in it. For the last two rows, run their tests in `test-host/` once before:

```bash
GEM=si12t tools/mutation_box.sh
GEM=stackchan-controller SOURCE=session tools/mutation_box.sh
```

Every build of PicoRuby goes through `tools/picoruby_build.sh`. It runs the build on the CRuby
that `.ruby-version` names, as everything else here does, and with ZJIT (`rbenv install`, with Rust installed, or
`PICORUBY_BUILD_RUBY=` its `bin` directory). Where that Ruby is missing it says so on stderr and builds on
the present one. Where [ccache](https://ccache.dev) is installed the objects of PicoRuby and ESP-IDF
go through it, so a build from nothing reuses them.

### What is checked before a merge

`bin/picorake check:sheet` compares this tree with the commit that last passed on the
robot (or `BASE=`) and prints the check sheet: the desk checks to run, what the machine
checks on the robot, what a person looks at and hears (one page of six items at most), what no person looks at and is therefore
not called a pass, and what is left out and why.
The stages, who judges each, every item and which file belongs to which function are in
[`check/definition.yml`](check/definition.yml) and nowhere else. The `/stackchan-check`
skill goes through the sheet.

### What the theorems say

A test and the check on the robot look at runs that somebody chose. `theorems/` proves what no run
can break:

| Theorem | Says |
|---|---|
| `Adpcm.the_listener_holds_what_the_sender_holds` | whatever sound is sent, the decoder is in the encoder's state after every sample, so a streamed sound never drifts |
| `Adpcm.every_code_leaves_a_state_that_fits` | whatever bytes arrive, the decoder's value fits 16 bits and its index stays in the table |
| `Adpcm.a_sample_in_reach_is_heard_within_an_eighth_of_the_step` | how far a decoded sample is from the one that was sent |
| `Ring.every_byte_taken_is_played_once_and_in_order` | the stream's ring loses, repeats and reorders nothing, however pushes and playing interleave |
| `Stream.an_abandoned_speaker_is_free_within_22_seconds` | a sender that disappears at any moment gives the speaker back |
| `Goals.a_quiet_controller_hands_the_robot_over` | after a controller's last action the robot is free for the next one within 25 s, plus the delay of the radio and of a tick |
| `Goals.a_holding_controller_keeps_the_robot` | the robot never cuts a controller that holds it, as long as a message takes 3 s at most |
| `Head.no_run_of_orders_drives_a_servo_past_its_end` | no sequence of commands and camera turns writes a servo position outside its range |

The proofs are about models. `theorems/cases.rb` runs the real classes over the edges of every
state and over random runs, and `theorems/Conform.lean` compares each result with the model's, so
a change of the code that the model does not follow fails the test. What the models take for
granted, that the radio delivers and that both sides keep ticking, is for the check on the robot.

### Optional

`minishibakobo/rb-corebluetooth-mac` gives a Bash-callable BLE central for ad-hoc
BLE debugging. It needs `bundle install && bundle exec rake compile` in its own
checkout before first use, and again after any Ruby ABI change.

## Quickstart (macOS side)

```
stackchan <verb>  (pc/stackchan-pico/bin/stackchan)
   │ picoruby-drb TCP :8787
   ▼
daemon  ── BLE central, dRuby over BLE ──▶ StackChan
        ├─ 8 kHz WAV → quieter samples (a sound file)
        └─ build/pc/transcribe, a command (what was heard → text)
```

The daemon is one launchd job on the Mac VM. It serves the action table of
`apps/mac/app.rb` through the controller gem
(`mrbgems/picoruby-stackchan-controller`) and owns the BLE link. It holds no conversation and no
model: a tap on the robot starts nothing here. `pc/stackchan-pico/app/mac_sound.rb` returns the parts of
a WAV file, made quieter, and turns what the robot heard into Japanese text with
`build/pc/transcribe` (Speech framework, built by `bin/picorake pc:transcriber`). A transcription
is waited for in `sleep_ms`, so the link and the other verbs go on meanwhile.

`stackchan` only attaches to the running daemon. Its verbs are the actions
declared in `apps/mac/app.rb` plus the built-ins `connect`, `status`,
`calibrate`, `amp_volume`, `remote` and `touch`; `stackchan` with no verb
lists them, which needs the daemon running:

```bash
bin/picorake pc:up                                       # (re)start the daemon under launchd
pc/stackchan-pico/bin/stackchan connect                  # explicit: bring the link up
pc/stackchan-pico/bin/stackchan status                   # one key=value line: link=held connects=1 ...
pc/stackchan-pico/bin/stackchan face joy                 # neutral / smile / joy / surprised / sad / angry
pc/stackchan-pico/bin/stackchan led both red solid       # side: left|right|both, mode: solid|blink|breathing|off
pc/stackchan-pico/bin/stackchan servo --yaw-left 50 --pitch-up 30 --time 500
pc/stackchan-pico/bin/stackchan torque on                # off lets you move the head by hand
pc/stackchan-pico/bin/stackchan tell "ぼくスタックチャンだよ"  # the robot speaks + shows a subtitle on the LCD (first 19 chars)
pc/stackchan-pico/bin/stackchan play song.mp3            # streams a sound file
pc/stackchan-pico/bin/stackchan stop                     # ends it, from another terminal
pc/stackchan-pico/bin/stackchan listen                   # one utterance through the robot's microphone, as text
pc/stackchan-pico/bin/stackchan photo desk.jpg 80        # a 320x240 JPEG from the robot's camera (quality 80)
pc/stackchan-pico/bin/stackchan watch 120                # the robot turns towards what moves for 120 s; `watch off` ends it
pc/stackchan-pico/bin/stackchan amp_volume -6            # robot amp volume in dB (0 to -96); down / up move 3 dB
pc/stackchan-pico/bin/stackchan touch listen --count 1 --timeout 30   # prints `touch zone=0 (back)` or `tap x=160 y=100` per touch
pc/stackchan-pico/bin/stackchan calibrate --align-only   # torque off → operator aligns forward → torque on
```

### MCP server

`bin/picorake pc:mcp` is an MCP server over stdio (the official Ruby SDK, the RubyGem `mcp`) that
talks to the running daemon; `.mcp.json` starts it. Its tools drive the robot (`face`, `led`, `head`,
`torque`, `say`, `play`, `stop`, `volume`, `watch`), bring back what it senses (`photo` as a picture,
`listen` as text, `touches`, `selftest`) and read its state (`status`, `readings`, `log`). Every answer ends with
the time it took. No tool writes firmware, changes a setting of the microphone or passes a name of
the caller's on to the robot. The list is `RobotMcp::TOOLS` in `lib/robot_mcp.rb`.

`status` prints one line of `key=value` pairs: `link` (`released`, `held`,
`quiet` or `busy`), `connects`, `releases`, `last_connect_ms`, `hold_ms`,
`version`, `robot_version`, `robot_commit`, `ble_connected`, `last_face`, `last_action`,
`host`, `port`. The robot's two are empty until it has connected.

Exit codes: 0 done, 1 error or unknown verb, 6 calibration needed, 7 verify
fail or calibration aborted, 8 busy (`busy: robot is held by another
controller or unreachable`). With the backends down every verb prints how to
start them and exits 1, except `status`, which exits 0. A verb has no time
limit, so against a wedged daemon it hangs.

launchd restarts the daemon only after an abnormal exit (`KeepAlive`); `pc:down`
stops the backends.

The link is held only while it is in use:

- `released`: no link. The next action connects first (scan, connect,
  discover, subscribe) and the link becomes `held`.
- `held`: every 1 s the daemon calls the robot's `touches` as a keepalive, and
  the zones it returns are the head-touch notifications. `touch listen`
  polling counts as use.
- `quiet`: `c.hold` ms (10 s in `apps/mac/app.rb`) after the last action the
  keepalive stops. The robot releases the link 15 s after the last frame it
  received; an action before that uses the link as it is. The darwin central
  cannot close a GAP connection, so this release is how a link ends.
- A disconnect sets the link back to `released`, and an action that handed
  the link back while it waited (on the iPhone, a chat reply) stops with
  `LinkChanged` rather than continuing on a new link.
- `busy`: the connect found nothing — another central (a second Mac process,
  the iOS app) holds the robot, which does not advertise meanwhile, or it is
  out of reach. The verb exits 8; the next action tries again.
- An ACK timeout on a link that is still up fails that verb and keeps the
  link.

### Touch reactions

Head-touch reactions are on-device — the robot polls the Si12T sensor every
50 ms from its 20 ms link loop and updates the face + LED locally the moment a
rising edge fires (no PC round-trip, no perceptible lag even when the BLE
link is idle). Per zone:

| Zone | Face | LED |
|---|---|---|
| 0 (back) | Joy | both halves, green (300ms pulse) |
| 1 (right) | Smile | right half, orange (300ms pulse) |
| 2 (left) | Joy | left half, pink (300ms pulse) |

A tap anywhere on the screen opens the robot's mouth and lights both halves
yellow for 0.6 s; then the robot looks joyful.

The robot queues each touch and the controller collects the queue with its
keepalive, about once a second. A touch nobody collects within 3 s is
forgotten, and a tap older than that when the Mac or the iPhone gets to it starts nothing. So `touch listen` is the
right verb when you want a CLI side-effect (printing events) on top of the
on-device visual feedback. It prints `touch zone=N (back|right|left)` per head
touch and `tap x=X y=Y` per touch of the screen, exits 0 after `--count` taps, and exits 1 on `--timeout` seconds or when
the link is released.

### Calibration

```bash
pc/stackchan-pico/bin/stackchan calibrate --align-only   # daily startup: torque off → align forward → torque on
pc/stackchan-pico/bin/stackchan calibrate --samples 5 --format ruby   # full 5-pose anchor recal, prints constants
```

## Capabilities

| Subsystem | State | Notes |
|---|---|---|
| Faces (Neutral, Smile, Joy, Surprised, Sad, Angry) | yes | photo-derived geometry |
| Closed face | yes | torque-off idle indicator, not an emotion |
| Eye-blink animation | yes | eye-only redraw |
| WS2812 LED ring (12 px) | yes | solid, blink, breathing, off, per side |
| Servo control (yaw, pitch) | yes | normalized YL/YR/PU protocol, BLE calibration CLI |
| BLE control (dRuby service) | yes | dRuby over BLE for commands, replies, touch and audio, 20 ms link loop |
| Speaker (AW88298 over I2S) | yes | its own voice, and sound files streamed as dRuby calls over BLE |
| Microphone (ES7210 over I2S) | yes | full duplex with the speaker, echo cancelled on the robot, words on the Mac or the iPhone |
| IMU (BMI270 + BMM150) | no | planned |
| Touch panel (FT6336) | yes | one finger, `on_tap` in the robot app and in the controllers |
| 3-zone head touch (Si12T) | yes | on-device face + LED pulse per tap, polled by the controller over dRuby |
| WiFi, HTTP, MQTT, WebSocket | no | gems available, wiring pending |
| Camera (GC0308) | yes | 320x240 JPEG photos, turning towards motion; on only when asked for |
| NFC | no | deferred |

## Known issues

- Discovery on the Mac takes about 10 s of the 15 s connect budget
  (`Central::CONNECT_TIMEOUT_MS`), so a reconnect can come back `busy` (exit 8)
  when discovery runs out before both CCCDs are found.
- The robot's GATT table ends with Service Changed, but whether that stops
  the Mac from reusing an old table has not been tried on the robot; until it
  has, `sudo pkill bluetoothd` after a table change.
- `bin/picorake ios:run` (and so `ios:all`) stops at `open -a Simulator` and never
  installs or launches the app.
- There is no retry path: `StackChan::Controller::Central` raises `TimeoutError` on an ACK
  timeout and the CLI command fails rather than the frame being resent once.
  This is a gap in the code, not an observed symptom; it has no effect until a
  frame is actually dropped.
- A client that hangs up mid-call is dropped, not fatal: the daemon's sockets
  carry `SO_NOSIGPIPE` (inherited from the listening socket), so the write to
  the gone peer fails with EPIPE and the dRuby server logs
  `DRb reply not delivered` and keeps accepting. The PicoRuby VM still cannot
  trap SIGPIPE itself (`Signal.list` carries no `PIPE`), so this relies on
  the socket layer. `bin/picorake pc:up` checks the port by asking the kernel who is
  listening, not by connecting.

## Audio path

Sound reaches the speaker in two ways.

**Streamed from outside.** `stackchan play FILE` (any file `afconvert` reads) and
the iPhone's `Play a file…` make 8 kHz mono 16-bit samples on the controller. The controller turns each part of 4096 samples into
2048 bytes of 4-bit IMA ADPCM and sends it with `stream_push`, which answers how
many bytes the robot's 32 KB ring still has room for; the controller waits when
a part does not fit. The robot starts to play once 4096 bytes (1 s) are there or
the stream is finished, and goes on while more arrives, so a sound has no
longest length. When the ring runs dry it plays silence, counts it in
`late` and starts again at 2048 bytes. A sender that stays away for 5 s ends the
sound. `stackchan stop` and the iPhone's Stop throw away what the ring holds.
`stackchan remote stream` answers the counts of the last stream.

**Made by the robot.** `stackchan tell TEXT`, the iPhone's Speak, every reply (Chat,
Look, Auto, React, Talk) and `r.say` in the robot app send or hold only the text. The robot reads it with picoruby-yomi, one
sentence at a time, as katakana with the pitch accent, and synthesizes that with the voice mio-hyo of rubymiotts at 16 kHz. A word the
dictionary lacks is read character by character; a character without a sound (an emoji) is left out. `stackchan remote voice`
answers what the last text took.

The voice is [mio-hyo](https://github.com/minishibakobo/rubymiotts), a synthetic voice under the Apache
License 2.0. A firmware given to others carries with it rubymiotts' `LICENSE` and
[`NOTICE`](https://github.com/minishibakobo/rubymiotts/blob/main/NOTICE), and picoruby-yomi's
`LICENSE` (MIT), [`NOTICE`](https://github.com/minishibakobo/picoruby-yomi/blob/main/NOTICE), `LICENSES/Open-JTalk.txt` and
[`dic/NOTICE`](https://github.com/minishibakobo/picoruby-yomi/blob/main/dic/NOTICE), the notices of its dictionary (BSD).
What is known of the recordings behind the voice is in rubymiotts'
[`voices/SOURCES.md`](https://github.com/minishibakobo/rubymiotts/blob/main/voices/SOURCES.md).
This repository holds none of them; the build fetches them.

Both run on one FreeRTOS task on core 1, so the link, the face and the head go
on meanwhile, and only one of them sounds at a time: the other is refused until
the speaker is free. While either sounds, the mouth and the LEDs follow its
loudness.

The AW88298 Class-D amplifier requires its boost rail (SY7088, via AW9523) and
its 1.8 V digital rail (AXP2101 ALDO1) powered at cold-boot. The I2S link uses
BCLK on GPIO34, WS on GPIO33, data-out on GPIO13, data-in on GPIO14 and MCLK on
GPIO0. It is opened once at boot, both ways, at 48 kHz, and never closed: the
16 kHz voice and the 8 kHz stream are brought up to 48 kHz on the robot.

Two settings set the loudness:

- **Sample gain**, on the controller: the factor applied to the samples before
  they are encoded. It is 0.05 on the Mac. On the iPhone it is the
  `Sound gain` slider (0.07 until changed). It is for sound files only.
- **Amp volume**, on the robot: the AW88298 volume register in dB, from 0 (full)
  to -96, in 0.5 dB steps. `bot.speaker volume_db: -3` in `apps/robot/app.rb`
  sets it at boot. `stackchan amp_volume -6`, `amp_volume down` and
  `amp_volume up` (3 dB steps), and the `Amp volume −`/`Amp volume +` buttons on
  the iPhone and the Apple Watch change it until the next boot.

Audible break-up means the speaker is being overdriven, and the fix is to turn
the amp volume down.

## Listening and seeing

Nothing listens or looks until a controller asks for it. While the microphone is
on, a blue dot is on the screen and one LED is blue; while the camera is on, a red
dot and a red LED. Sound and pictures stay in the robot's RAM and are wiped when the
microphone or the camera stops.

**Microphone.** `hear_open` starts the ES7210. A task on core 0, behind the radio and the
VM, takes the microphone and the samples the speaker really played, both numbered by DMA block, brings them to
16 kHz, takes the robot's own sound out with esp-sr's echo canceller, and keeps
8 kHz 4-bit ADPCM in blocks of 32 ms, about 8 seconds of them. `hear_read` hands them
over, 15 blocks at most. Each block says whether it holds speech. When someone speaks
over the robot, the robot turns its own sound down after about 0.15 s and stops it
after about 0.4 s; `remote voice` and `remote stream` then answer `cut`. What the
canceller leaves of the robot's own sound is no speech: the robot takes a block that still
follows the played samples for its own, and learns, from the first half second of sound
after the microphone opens, how loud the rest is.
The microphone stops when the link drops or nobody reads for a minute.

The canceller takes most of core 0, so the task works in the time the VM leaves. When
110 ms of sound wait, of the 170 ms that fit, the two share the core until it has caught up;
sound that no longer fits is dropped and counted in `ear_drop`. `remote pace` answers how
long the slowest round of the VM took since it was last asked.

`bot.hear aec: 1, barge: 1, delay: N` in `apps/robot/app.rb` sets the canceller, the
interruption and the delay between speaker and microphone in 16 kHz samples.
`stackchan remote hear_set NAME VALUE` changes one of `aec`, `barge`, `delay`, `leak`,
`over_noise`, `over_echo`, `filter` (the length of the canceller's filter, 1 to 4, taken when
`aec` next goes from 0 to 1) and `ahead` (1 puts the task before the VM, to measure the
canceller alone) until the next boot, `remote hear_probe` plays half a
second of noise and measures the delay in a few seconds, `remote hear_record SAMPLES` and `hear_tape`
keep and hand over the raw microphone and speaker sound, and `remote hear` answers the
counts.

**Camera.** `camera_shoot` takes a photo one second after the camera starts, and
`camera_size` and `camera_part` hand the JPEG over. `camera_start` keeps the camera
on for 30 s or the seconds asked for, 600 at most; meanwhile the robot compares
40x30 pictures five times a second and `bot.on_motion` gets where something moved.
Motion is ignored for 0.8 s after the head moved. `remote camera` answers the state
and the times.

**Touch panel.** `bot.on_tap(x: 80..240, y: 70..130) { |r, x, y| … }` answers a touch
in an area, the first area that holds it wins, and one without an area takes the whole
screen. `remote screen` answers how many reads and touches there were.

## Hardware

[M5Stack StackChan AI Desktop Robot (Switch Science 11129)](https://www.switch-science.com/products/11129):

- SoC: ESP32-S3 dual-core LX7 at 240MHz, 16MB Flash, 8MB Quad PSRAM
- LCD: 2.0" IPS 320x240 (ILI9342)
- LEDs: 12 WS2812 RGB
- PMIC: AXP2101
- IO expanders: AW9523 and PY32
- Audio: AW88298 Class-D amplifier, 1W speaker
- BLE 5.0 LE (NimBLE ESP32 port)

## Development environment

macOS, for everything that reaches a robot, an iPhone or a Watch. The suites, the firmware
build and the QEMU gate also run on Linux (`firmware.yml` has the packages). The device tasks assume macOS paths and the macOS
[`serialport`](https://github.com/larskanis/ruby-serialport) gem. It needs
Xcode with the Swift toolchain (for the `picoruby-ble` Darwin port used by
`pc/stackchan-pico`'s BLE central), esp-idf v5.5.4 at `~/esp/esp-idf-v5.5.4`, the Ruby
of `.ruby-version` with Bundler, Lean through elan, and for the QEMU gate in front of every flash
`brew install libgcrypt glib pixman sdl2 libslirp`. Building and controlling
the device fetches its build trees on demand via `bin/picorake
vendor:setup` (see "Code layout" above) rather than requiring hand-placed
sibling clones.

## Dependencies

Everything below is fetched on demand — no hand-placed sibling clones needed.
Repo/ref pins are the single source of truth for what a build actually runs;
this table exists so that fact doesn't have to be re-derived from Rakefiles
and build_configs each time.

| Repo | Role | Ref and sha live in |
|---|---|---|
| [picoruby/R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) | ESP32 device firmware build tree | `check/lock.yml` |
| [minishibakobo/R2P2-darwin](https://github.com/minishibakobo/R2P2-darwin) | Apple platform: Mac PicoRuby VM, iOS / watchOS app builds, and the darwin ports as `hal-*-darwin` gems (CoreBluetooth BLE, sockets, the Mac's task tick) | `Rakefile` (`R2P2_DARWIN_REPO`/`R2P2_DARWIN_REF`), sha in `check/lock.yml` |
| [picoruby/picoruby](https://github.com/picoruby/picoruby) | PicoRuby itself, for the robot and the apps | `check/lock.yml` |
| [minishibakobo/picoruby-ili9342](https://github.com/minishibakobo/picoruby-ili9342) | LCD driver, drawing primitives in C | `build_config/esp32-stackchan.rb` |
| [minishibakobo/picoruby-py32-io-expander](https://github.com/minishibakobo/picoruby-py32-io-expander) | PY32 I/O expander driver | same build_config |
| [minishibakobo/picoruby-scservo](https://github.com/minishibakobo/picoruby-scservo) | Servo driver | same build_config |
| [minishibakobo/picoruby-foundation-model](https://github.com/minishibakobo/picoruby-foundation-model) | Apple Foundation Models for the iPhone app's replies | `Rakefile` (`FOUNDATION_MODEL_REF`), sha in `check/lock.yml`; `bin/picorake vendor:foundation_model:setup` |
| [minishibakobo/picoruby-vision](https://github.com/minishibakobo/picoruby-vision) | Apple Vision faces and text, from the iPhone's front camera and from the robot's photos | `Rakefile` (`VISION_REF`), sha in `check/lock.yml`; `bin/picorake vendor:vision:setup` |
| [minishibakobo/spinel-mrbgem](https://github.com/minishibakobo/spinel-mrbgem) | Compiles the AOT kernels and picoruby-stackchan_logic into gems | `aot/spinel-mrbgem.pin` (`bin/picorake aot:setup`) |
| [matz/spinel](https://github.com/matz/spinel) | Ruby-to-C compiler behind the AOT kernels | spinel-mrbgem's `spinel.pin` |
| [minishibakobo/picoruby-multicore](https://github.com/minishibakobo/picoruby-multicore) | The ear task on core 0, the voice and camera tasks on core 1, and the lock between them | `aot/multicore.pin`, sha in `check/lock.yml` |
| [minishibakobo/picoruby-msgpack](https://github.com/minishibakobo/picoruby-msgpack) | picoruby-multicore's dependency | picoruby-multicore's `mrbgem.rake`, sha in `check/lock.yml` |
| [minishibakobo/c-mrbgem](https://github.com/minishibakobo/c-mrbgem) | Wraps the two C libraries of the robot's voice as a gem | `aot/c-mrbgem.pin`, sha in `check/lock.yml` |
| [minishibakobo/picoruby-yomi](https://github.com/minishibakobo/picoruby-yomi) | Japanese text to kana with the pitch accent, for the robot's voice | `mrbgems/picoruby-stackchan-sound/engine/mrbgem.rake` |
| [minishibakobo/rubymiotts](https://github.com/minishibakobo/rubymiotts) | Kana to speech, for the robot's voice (mio-hyo) | same mrbgem.rake |
| [espressif/esp-sr](https://github.com/espressif/esp-sr), [dl_fft](https://components.espressif.com/components/espressif/dl_fft) | The echo canceller of the microphone; for Espressif chips only | sha256 of each file in `mrbgems/picoruby-stackchan-sound/aec/mrbgem.rake` |
| [espressif/esp32-camera](https://github.com/espressif/esp32-camera) | Camera driver and JPEG encoder | `mrbgems/picoruby-stackchan-camera/idf/stackchan_camera/idf_component.yml`, component hash in `check/lock.yml` |
| [minishibakobo/picorake](https://github.com/minishibakobo/picorake) | The task runner that reads this repo's `Rakefile` | `build_config/picorake.rb` |

The WS2812, Si12T, FT6336, ES7210, AW88298 and dRuby-over-BLE gems are mrbgems in this
repo's `mrbgems/` bundled into `app.mrb` at compile time.

### Staying reproducible

Two of those pins can be satisfied on one disk and nowhere else. A submodule sha
becomes fetchable only when someone pushes a branch containing it, and committing
the pointer says nothing about whether that happened; a gem `branch:` disappears
when its pull request is merged with "delete branch". Either one leaves a tree
that builds here forever and stops a fresh clone dead.

`tools/check_deps_pushed.sh` asks both questions, counting only URLs whose host is
github.com — the clones on this machine sit under `~/dev/src/github.com/...`, so a
remote naming another directory on this disk spells the string while proving
nothing. It walks every pin, including the ones inside picoruby, and resolves the
build trees through the main checkout so it answers the same from a worktree.

It also reads the vendored trees themselves, because a tree can disagree with its
own configuration in two more ways. A submodule checked out somewhere other than
the sha its parent pins means the firmware on the bench is nobody else's build —
the state you are in mid-way through switching a lineage. And a `conf.gem` clone
under `build/repos` is fetched once and never pulled, so a ref that resolves on
GitHub says nothing about the commit the build actually compiles. Both fail.

Uncommitted edits in a vendored tree fail too: everything under `vendor/` is a
copy of someone else's work, so an edit there is code no clone can get, which is
a worse version of the unpushed pin since there is no commit at all. Two things
are named rather than failed — untracked leftovers from switching lineages, and
a file a committed patch is applied to at build time, which a fresh clone
reproduces on its own.

It runs in two places. Before a push Claude Code makes, `tools/hooks/pre_push_guard.sh`
— a PreToolUse hook in `.claude/settings.json`, not a git hook — runs it in
`--pins-only` mode and refuses the push if a pin would not survive. Publishing a
pin is itself a push, so that one command gets through by saying so:
`STACKCHAN_DEPS_GUARD=off git -C … push …`. And
`.github/workflows/deps.yml` clones the firmware tree from nothing on every push to
main, on every pull request, weekly and on demand, running the whole script,
which catches a ref that rots while nobody is looking.

`.github/workflows/firmware.yml` answers the larger question the dependency
check cannot: it builds the firmware in `espressif/idf:v5.5.4` from a fresh
clone, boots it under the QEMU gate and runs both suites, so "it works on
another machine" is measured rather than assumed. It does not flash and there
is no CoreS3 on a runner, so the bench is still the only thing that can say
whether the robot moves. A full esp-idf build is tens of minutes, so it runs
weekly and on demand rather than per push.

`test-host/deps_guard_test.rb` builds git fixtures that are broken in each of
those ways and asserts the guard says so.

## Related repositories

### R2P2-ESP32 and picoruby

The firmware is built from two upstream trees as they are:
[picoruby/R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32) and
[picoruby/picoruby](https://github.com/picoruby/picoruby), each at the commit
`check/lock.yml` names. Its one line `picoruby:` is the PicoRuby of the robot, the Mac,
the iPhone and the Watch; the picoruby submodule inside R2P2-ESP32 is neither fetched nor
used. `tools/pinned_tree.sh` brings a tree to its commit, and `bin/picorake` and the Apple
tasks run it first, so a changed line takes effect at the next command. It stops at a tree
with edits or with commits no branch holds.

`bin/picorake picoruby:latest` writes the newest commit of upstream's master into that
line and does nothing else. The checks (`bin/picorake check:sheet` lists them) and the
commit are yours.

Nothing in either tree is changed. What the robot needs beyond them is here:

- `lib/idf_components.rb` hands ESP-IDF the component directories (`COMPONENT_DIRS`):
  the board's own, and R2P2-ESP32's `picoruby-esp32` as links in `build/idf/`, where
  `picoruby` is `vendor/picoruby` and `build_config/xtensa-esp-picoruby.rb` is this repo's
  `build_config/esp32-stackchan.rb`.
- A BLE peripheral on ESP32 reports a disconnection twice;
  `picoruby-stackchan-robot`'s `LinkLoop` handles it once.
- A caller that hangs up before its answer raises out of DRb's server;
  `picoruby-stackchan-controller`'s `Daemon` goes on answering the others.
- `BLE#heartbeat_callback` blinks a LED through `Shell`, which the iPhone and Watch apps
  do not have; the controller's `Radio` does nothing there.

### [R2P2-darwin](https://github.com/minishibakobo/R2P2-darwin)

`mrbgems/hal-ble-darwin` is the macOS and iOS (CoreBluetooth) central and
peripheral port used by `pc/stackchan-pico`'s BLE central and the Apple apps.
The central role can receive a GAP disconnect but has no call to initiate one.
The port gives back a connection the decoder abandoned: a connect still pending
when a scan ends, and whatever is still held when the next scan starts. An ACK
timeout on a live link does not drop the link; the robot frees it
`release_after` (15 s in `apps/robot/app.rb`) after the central arrived or
last spoke. `mrbgems/hal-task-darwin` delivers the Mac VM's scheduler tick to
the VM thread only.

### [rb-corebluetooth-mac](https://github.com/minishibakobo/rb-corebluetooth-mac)

A macOS CoreBluetooth binding for Ruby, used for BLE dev/debug tooling.
The operational PC-side BLE transport is the
native `picoruby-ble` darwin port used by `pc/stackchan-pico`.

## License

MIT, see [LICENSE](./LICENSE).

## See also

- [Stack-chan official repository](https://github.com/stack-chan/stack-chan)
- [PicoRuby](https://github.com/picoruby/picoruby)
- [R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32)
