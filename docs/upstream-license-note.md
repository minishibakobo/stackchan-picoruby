# Upstream license note

Source: `m5stack/StackChan@f8bbb9084d8410194ea3efd5a78b184ee2e3b6d4` (`firmware/main/hal/board/stackchan_display.cc`).

License: per-file `SPDX-License-Identifier: MIT` (`SPDX-FileCopyrightText: 2026 M5Stack Technology CO LTD`). The repository has no top-level LICENSE file; the in-file SPDX identifier is the authoritative declaration.

Decision: pin numbers, register addresses, and ILI9342 initialization byte sequences may be transcribed from the upstream C++ source into `picoruby-ili9342` and this repo. MIT permits it; attribution is kept by reproducing the MIT text with a `Copyright (c) 2026 M5Stack Technology CO LTD` line alongside `Copyright (c) 2026 bash0C7` in `picoruby-ili9342/LICENSE`.

Source: `espressif/esp-sr@77f8309a37fae911809bb6385efc94506b70256e` (`lib/esp32s3/*.a`, `include/esp32s3/esp_aec*.h`) and `espressif/dl_fft` 0.6.0.

License: esp-sr is under the ESPRESSIF MIT License, which allows use on Espressif products only; its headers carry Apache-2.0. dl_fft is MIT.

Decision: `mrbgems/picoruby-stackchan-sound/aec` fetches the archives at build time by sha256 and links the echo canceller's objects into the ESP32-S3 firmware. No archive, object or header of them is committed.
