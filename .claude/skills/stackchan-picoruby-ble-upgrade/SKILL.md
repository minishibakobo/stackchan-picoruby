---
name: stackchan-picoruby-ble-upgrade
description: Move the robot and the apps to another commit of upstream picoruby or R2P2-ESP32 without changing either tree. Manual invocation only.
disable-model-invocation: true
effort: high
---

# Moving to another upstream commit

The firmware is upstream `picoruby/R2P2-ESP32` and `picoruby/picoruby`, each at the commit `check/lock.yml` names, both unchanged: no fork, no patch, no edit of a checkout. What upstream lacks is solved in this repo (`README.md`, "R2P2-ESP32 and picoruby").

## 1. Name the commit

- picoruby: `bin/picorake picoruby:latest` writes the newest commit of master into `check/lock.yml` and prints the comparison to read. Another commit is written by hand in the same line.
- R2P2-ESP32: its line under `firmware:`, by hand.
- The next `bin/picorake` moves `vendor/` and drops what was built from the old commit.

## 2. What may no longer fit

- `lib/idf_components.rb` links every entry of R2P2-ESP32's `components/picoruby-esp32` but `picoruby`, `build_config` and `mrb`. Check that its `CMakeLists.txt` still reads `build_config/${IDF_TARGET_ARCH}-esp-picoruby.rb`.
- Compare `build_config/esp32-stackchan.rb` with the file of that name there: the defines fix `sizeof(mrb_value)` and the layout of `mrb_state`.
- R2P2-ESP32 names a picoruby of its own. A much newer one may want another `picoruby-esp32.c`.
- `_event_popped`, `_event_queue_cleared`, `@event_queue` and `hci_power_control` of `picoruby-ble` are used by `peripheral.rb` and `radio.rb`.
- A workaround that upstream has made needless goes: `LinkLoop#hand_on`, `Daemon#serve_one`, `Radio#heartbeat_callback`.

When the newest commit does not work, find out why and write it down. Do not go back to an older one without saying so.

## 3. The stack

Upstream's `uart.rb`, `ble.rb` and `drb_websocket.rb` raise four times while the gems load in `mrb_open`; the least stack of a whole boot comes later, when the app loads. Measure it with `StackchanBoard.stack_free` in a probe under QEMU. If it gets short, R2P2-ESP32's `PICORB_TASK_STACK_SIZE`, read from the environment, widens the task; each byte comes out of internal RAM.

## 4. Before a merge

1. `bin/picorake picotest:build`, then `bin/picorake test` and `bin/picorake test:inputs`
2. `bin/picorake r2p2:qemu_check`
3. `/stackchan-check` until `verdict: pass`
