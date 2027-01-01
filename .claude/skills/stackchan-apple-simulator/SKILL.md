---
name: stackchan-apple-simulator
description: Cross-build the iOS or watchOS PicoRuby VM and the app with bin/picorake, then run the app with -StackchanBatch "actions;status" in a Simulator that shows no window (simctl). Use after changing apps/ios, apps/watchos, picoruby-stackchan-controller, or darwin build_config.
argument-hint: "<ios|watchos>"
effort: medium
---

# Apple Simulator Batch Verification

Verify that `apps/<platform>` (`ios` or `watchos`, from `$ARGUMENTS`) builds and runs its controller inside the real Darwin PicoRuby VM without a robot or signing certificate. Nothing here opens a window: neither Xcode nor Simulator.app is started.

## Prerequisites

- `which -a swift` lists Xcode's `/usr/bin/swift` first (Swiftly's `swift` fails with `unknown argument: '-target-arch-variant'`). If `~/.swiftly/bin` comes first, drop it from `PATH` for the build; putting `/usr/bin` at the front instead makes `bundle` resolve to the system Ruby 2.6, which cannot load this Gemfile.lock.
- `xcrun simctl list runtimes` names a runtime of the platform. It may be older than Xcode's SDK, down to the `deploymentTarget` of `project.yml`.

## Procedure

1. **Build the VM and the app**:
   ```sh
   mkdir -p /tmp/stackchan-picoruby-debug
   bin/picorake <platform>:lib <platform>:gen <platform>:build > /tmp/stackchan-picoruby-debug/<platform>-sim-build.log 2>&1
   ```
   - A failure before `xcodebuild` starts is a VM/gem/`build_config`/`vendor/R2P2-darwin` failure, not an Xcode failure.
   - `<platform>:lib` and `<platform>:device:lib` overwrite the same `Vendor/lib/libmruby.a`. After any device build, re-run `<platform>:lib` before a Simulator build (wrong-arch archive still reports `BUILD SUCCEEDED` and crashes in `dyld`).
   - `bin/picorake <platform>:device:check` links the app for a device without signing, which shows what only the device SDK refuses.
2. **Make a Simulator of its own and boot it** (the first boot migrates data and takes a few minutes):
   ```sh
   xcrun simctl create stackchan-check <device type> <runtime>   # prints the UDID; `xcrun simctl list devicetypes runtimes`
   xcrun simctl bootstatus <UDID> -b
   ```
3. **Install and run the batch**. The app is under `vendor/R2P2-darwin/build/<platform>-stackchan-app/Build/Products/`, in `Debug-iphonesimulator/Stackchan.app` or `Debug-watchsimulator/WatchStackchan.app`. On iOS the batch is `"actions;feeling;feeling;status"`:
   ```sh
   xcrun simctl install <UDID> <app>
   xcrun simctl launch --console-pty <UDID> com.bash0c7.picoruby.<Stackchan|WatchStackchan> -StackchanBatch "actions;status" > /tmp/stackchan-picoruby-debug/<platform>-sim.console 2>&1
   ```
   The command returns when the app exits at `[batch] end`.
4. **Clean up**: `xcrun simctl shutdown <UDID>` and `xcrun simctl delete <UDID>`, for the Simulator made in step 2 only.

`xcrun simctl io <UDID> screenshot <file>` takes the screen of an app that runs without a batch. `-StackchanPress` (README) presses the iPhone app's buttons; its `press.log` is under `xcrun simctl get_app_container <UDID> com.bash0c7.picoruby.Stackchan data`.

## Pass Criteria

Console shows:
1. One `[batch] <name><TAB><label>` line per declared action
2. `[batch] link=released …` (output of `status` — the first call that instantiates the BLE central inside the Darwin VM, catching missing language-extension gems such as `mruby-hash-ext`/`mruby-numeric-ext`/`mruby-method` that produce `[batch] vm_call:1: undefined method …`)
3. On iOS, `[batch] OK feeling=own` and then `[batch] OK feeling=apple`, before the status and with no robot
4. `[batch] end`

The Simulator has no speech recogniser (`SpeechTranscriber.isAvailable` is false), so what the iPhone makes of a voice shows only on an iPhone.

Do not run `bin/picorake ios:run` or `bin/picorake ios:all` (they block on `open -a Simulator`). Batches reaching a physical robot (`"connect;joy"`) belong to `/stackchan-check` (`iphone`).
