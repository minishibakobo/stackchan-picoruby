---
name: stackchan-device-acceptance
description: Run the pre-merge CoreS3 acceptance gate (acceptance:deploy, acceptance:app, acceptance:check, and acceptance:darwin for changes that reach the iPhone link) pinned by acceptance/lock.yml and writing acceptance/results/<stamp>.{md,json}. Manual invocation only.
argument-hint: "[deploy|app|check|darwin] [STAMP=...]"
disable-model-invocation: true
effort: medium
---

# Pre-Merge Device Acceptance Gate

Required before merging any branch that changes firmware, gems, app, or the BLE link.
Prerequisites: CoreS3 connected on USB, Mac Bluetooth granted to `~/Applications/StackchanPico.app`, ESP-IDF available (`ESP_IDF_EXPORT` if not `~/esp/esp-idf-v5.5.4/export.sh`), no serial monitor open.

## Step-by-Step Procedure

1. **Check board & lock**: run `bin/picorake r2p2:boards` and verify the CoreS3 serial is present and unlocked.
2. **`acceptance:deploy`** (firmware write — run ONCE per report when the pinned firmware is not yet on the board):
   Delegate to a **haiku subagent** so main context stays clean and `device_guard.sh` allows it. It sends each command as its own call, no pipe or `tee`:
   1. `bin/picorake r2p2:boards`, `git status -sb`, and Read this file and `acceptance/lock.yml`, so the facts an auto-mode check asks for are already on screen.
   2. In the background, once:
      ```sh
      bin/picorake acceptance:deploy > /tmp/stackchan-picoruby-debug/acceptance-deploy.log 2>&1
      ```
      An auto-mode pause is not a denial: follow its message and resend the same command once.
   3. `grep` the log for `[acceptance]`, `PASS` and `FAIL`; read the tail only on failure.

   Require the subagent to report the exit code and the `[acceptance] verdict:` line verbatim. This pins every tree, runs `r2p2:setup` and `r2p2:build_flash` (behind `r2p2:qemu_check`), sends the app, verifies flash identity, and boots.
3. **`acceptance:app`** (when only the app changed — never touches firmware):
   Delegate to a **haiku subagent** the same way:
   ```sh
   bin/picorake acceptance:app > /tmp/stackchan-picoruby-debug/acceptance-app.log 2>&1
   ```
   Checks pins, boots under QEMU, and only on PASS uploads and resets. Follow with `acceptance:check`.
4. **`acceptance:check`** (read-only verification from Mac; never writes flash):
   Claude runs it once, start to finish, in tmux session `stackchan-acceptance`, watches the robot through the camera, and types the answers in. The owner speaks one sentence to the robot; the Mac makes no sound.
   - Ask the owner for two things. First, turn the robot's face to the Mac, in a quiet room, with something in front of the robot's camera. Second, when `say to the robot: …` appears, say that sentence to the robot within 15 s, or play it from a device that is not the Mac; the robot has to hear 「天気」. Tell the owner when it comes. Check with one `snapshot`, and start with whatever is in view.
   - Before starting, run both in the background, and stop both after the verdict:
     ```sh
     ~/dev/src/github.com/bash0C7/agent-camera/build/camera burst --count 3600 --interval-ms 500 --device-id <Mac camera id from "camera devices"> > <scratchpad>/burst.json
     ffmpeg -f avfoundation -list_devices true -i "" 2>&1 | grep -A9 "audio devices"
     ffmpeg -nostdin -y -f avfoundation -i ":<name of the Mac's own microphone>" -t 1800 -ac 1 <scratchpad>/check-audio.wav > <scratchpad>/check-audio.log 2>&1
     ```
     Frames land in `/tmp/agent-camera/<date>/`; tile them with `ffmpeg` and read one sheet. Photos and sound can hold people: keep them under `/tmp`.
     Name the microphone: the numbers move when an iPhone is connected.
   - Answer from evidence: servo and LED from the frames; subtitle from the frames, or by asking the owner when the screen is out of view; audio gaps by comparing the recording's spectrum with an earlier recording of the same text. Distortion is the owner's ear: ask whether it sounded as usual.
   - The machine judges the senses: `play` (a scale of eight notes, none late), `microphone` (the robot plays noise and finds it in its own microphone), `probe cut short` (the microphone shut in the middle of it, nothing raised), `voice over the microphone` (it speaks three times with the echo canceller on, in time, without taking itself for a person, and no round of the VM takes over 100 ms), `canceller alone` (how long the canceller takes, for the report), `music over the microphone` (the scale to its end with the microphone open), `silence` (nothing is heard in a quiet room), `listen`, `camera` (a whole JPEG, sensor up within 1 s), `look` (the first one after `pc:up` answers without losing the link, and a second one, both timed) and the reads of `screen`. Nobody may speak during them, except in `listen` and `interruption`.
   - `photo` is answered by reading `/tmp/stackchan-picoruby-debug/acceptance/photo.jpg`; delete it after the verdict. `music` is answered from the recording: eight rising notes.
   - Head touch is optional: tell the owner they may touch the back of the head whenever `touch the back of the head` appears, and the screen whenever `touch the robot's screen` does. A tap starts a conversation on the Mac, and the check waits until it ends, about 20 s of silence. An untouched one shows as `incomplete` in the report: only the panel's reads were checked.
   - Three more things are optional and wait 30 s at most for the owner, who follows the lines that start with `>>>`: `interruption` (speak over the robot, three times; two stops pass), `corners` (touch the four corners in turn), and `old tap` (one touch while the Mac has let go; 20 s later no conversation may start). The machine judges each; `iPhone look` of `acceptance:darwin` is optional too.
   - Log with `tmux pipe-pane`: a pipe hides the `[y/n]` prompts.
   - Do not split the run, resume it part-way, or hold separate listening sessions: it proves that the whole tree works on the robot end to end.
   - What nobody touches or speaks over is recorded as `incomplete` and does not block `pass`. `bin/picorake acceptance:touch` asks for all of it again, and for the sentence of `listen` when nobody was there to say it.
   - When someone touched the head or the screen, the check also asks whether the reaction was seen and was a glad one: the owner answers, or the frames.
   - Stops before touching the board if `acceptance/lock.yml` firmware pins, firmware inputs, or app inputs diverge from what the board runs.
   - `chat` runs last and requires a live reply from Apple Foundation Models.
5. **`acceptance:darwin`** (required when the change reaches the Mac/iPhone link layer in `CLAUDE.md`「検証の層」):
   Read `references/apple-device.md` in this skill directory before running. Requires an unlocked paired iPhone and a valid signing certificate (`DEVELOPMENT_TEAM=<team>`).
6. **`acceptance:filters`** (only when `voice over the microphone` fails on `slowest_ms` or `ear_drop`): measures the canceller with its filter at 4, 3 and 2 on the same firmware and adds a table to the report. A quiet room, about 3 min; the verdict does not change. A shorter filter is out when it leaves clearly more of the robot's own sound or the robot stops itself even once.
7. **Commit & Verdict**: commit `acceptance/results/<stamp>.md` and `.json`. Pass `STAMP=<stamp>` to target a specific report. Merge only on `verdict: pass`.

## On Failure

The run stops at the failing step and names the tree, marker, or command:
- `pins hold ...`: a checkout moved. Fix the checkout; do not edit `acceptance/lock.yml` to match drift.
- `flash identity` / `boot`: board is running different firmware or faulted. Analyze the named boot log with `stackchan-device-diagnose` (`crash-analyze`), then reproduce under `r2p2:qemu_check` or host tests before touching the robot again.
- Fix firmware/app faults off the robot. Whether and when a fix goes onto the robot is the owner's decision.
