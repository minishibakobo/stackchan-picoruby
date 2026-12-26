---
name: stackchan-device-diagnose
description: Inspect CoreS3 USB/flash identity, capture cold-boot serial logs via PTY, verify boot markers, or resolve Guru Meditation Error PC/backtrace addresses with addr2line. Use when debugging boot failures, panics, silent devices, or firmware mismatch.
argument-hint: "[boot-verify|capture|crash-analyze|identity] [DURATION=25] [LOG=/tmp/stackchan-picoruby-debug/boot.log]"
context: fork
model: sonnet
effort: medium
allowed-tools:
  - Bash
  - Read
  - Grep
---

# CoreS3 Diagnostics & Crash Analysis

Execute the requested mode from `$ARGUMENTS` (default: `boot-verify`).
Run `mkdir -p /tmp/stackchan-picoruby-debug` first. Send each command as its own call with its output redirected to the log, judge by its exit code, then `grep` the log for the lines that matter.

## Modes

### `identity` (read-only board & flash check)
```sh
bin/picorake r2p2:boards
bin/picorake r2p2:flash_identity
```
Verify storage offset (`0x410000`) and `App version` against the current tree. If from a different tree, report that `/stackchan-device-firmware` (`full-rebuild`) is needed.

### `capture` (serial boot log capture)
Use the `DURATION` argument in place of 25 when one is given.
Never run raw `cat /dev/cu.usbmodem*`; USB CDC re-enumerates on reset and `cat` goes silent.
```sh
bin/capture-with-pty 25 ${LOG:-/tmp/stackchan-picoruby-debug/boot.log} bin/picorake r2p2:monitor
```
Always follow capture with a reset so the chip is not left in ROM download mode (enumerated on USB without BLE advertising):
```sh
bin/picorake r2p2:reset > /tmp/stackchan-picoruby-debug/reset-after-capture.log 2>&1 && sleep 15
```

### `boot-verify` (reset → capture → reset → marker & panic check)
1. Reset:
   ```sh
   bin/picorake r2p2:reset > /tmp/stackchan-picoruby-debug/reset.log 2>&1 && sleep 15
   ```
2. Run `capture` (includes post-capture reset).
3. Inspect the log from the first anomaly onward for:
   - Healthy markers: `[application] boot`, `[boot] step:`, `[application] LCD cold-boot done (torque-OFF idle)`, `HCI WORKING — advertising`
   - Failure markers: `LoadError`, `cannot load`, `NameError`, `Guru Meditation Error`, `stack overflow`, `Rebooting...`
   - Note: bootloader `Partition Table:` / `App version` lines may be missed depending on USB re-enumeration timing; judge boot health by application markers and faults.
4. If `Guru Meditation Error` appears, immediately run `crash-analyze` on the same log.
5. If neither healthy markers nor a fault appear, report that the capture window may be too short or the board hung, and suggest retrying with a longer capture.

### `crash-analyze` (resolve PC / EXCVADDR / Backtrace)
1. Read `${LOG:-/tmp/stackchan-picoruby-debug/boot.log}`. If no panic is present, report that explicitly and stop.
2. Extract `PC`, `EXCVADDR`, and every `Backtrace:` address. For each `0x82xxxxxx` address, also include its bit-31-cleared twin (`0x42xxxxxx`).
3. Resolve symbols against the built ELF:
   ```sh
   source "${ESP_IDF_EXPORT:-$HOME/esp/esp-idf-v5.5.4/export.sh}" >/dev/null
   xtensa-esp32s3-elf-addr2line -pfiaC -e vendor/R2P2-ESP32/build/R2P2-ESP32.elf <addresses> > /tmp/stackchan-picoruby-debug/crash-analyze.log
   ```
4. Tag each resolved frame as `mruby` / `NimBLE` / `esp-idf` / `FreeRTOS` / `app`.

## Output Format

Return:
- Exact exit codes and log paths
- Boot markers found / missing (verbatim)
- First anomaly and, if panicked, the tagged backtrace table from `/tmp/stackchan-picoruby-debug/crash-analyze.log`
- Recommended off-device reproduction path (`r2p2:qemu_check` or host test) when a fault is found
