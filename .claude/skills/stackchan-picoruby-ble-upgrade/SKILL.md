---
name: stackchan-picoruby-ble-upgrade
description: Move the robot and the apps to another commit of upstream R2P2-ESP32 and picoruby without changing either tree. Manual invocation only.
disable-model-invocation: true
effort: high
---

# Moving to another upstream commit

The firmware is upstream `picoruby/R2P2-ESP32` at one commit, with the `picoruby` that commit names, both unchanged: no fork, no patch, no edit of a checkout. What upstream lacks is solved in this repo (`README.md`, "R2P2-ESP32 and picoruby").

## 1. The pins

- `Rakefile`: `R2P2_ESP32_REF`, and `DARWIN_PICORUBY_REF` at the picoruby commit that R2P2-ESP32 names.
- `check/lock.yml`: the same commits. `test-host/r2p2_ref_test.rb` compares them.

## 2. What may no longer fit

- `lib/idf_components.rb` links every entry of upstream's `components/picoruby-esp32` but `build_config` and `mrb`, and gives its own build config the name `xtensa-esp-picoruby.rb`. Check that upstream's `CMakeLists.txt` still reads `build_config/${IDF_TARGET_ARCH}-esp-picoruby.rb`.
- Compare `build_config/esp32-stackchan.rb` with upstream's file of that name: the defines fix `sizeof(mrb_value)` and the layout of `mrb_state`.
- `_event_popped`, `_event_queue_cleared`, `@event_queue` and `hci_power_control` of `picoruby-ble` are used by `peripheral.rb` and `radio.rb`.
- A workaround that upstream has made needless goes: `LinkLoop#hand_on`, `Daemon#serve_one`, `Radio#heartbeat_callback`.

## 3. The stack

Upstream's `uart.rb`, `ble.rb` and `drb_websocket.rb` raise four times while the gems load in `mrb_open`. At 09dbb9d that is harmless: 5,876 B of the 8 KB are left at the deepest raise, and the least of a whole boot comes later, when the app loads. Measure it again with `StackchanBoard.stack_free` in a probe under QEMU. If it gets short, upstream's `PICORB_TASK_STACK_SIZE`, read from the environment, widens the task; each byte comes out of internal RAM.

## 4. Before a merge

1. `bin/picorake picotest:build`, then `bin/picorake test`
2. `bin/picorake r2p2:qemu_check`
3. `/stackchan-check` until `verdict: pass`
