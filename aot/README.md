# AOT kernels (spinel → spinel-mrbgem)

`kernels/*.rb` is plain Ruby, tested as such by `aot/test` on the host VM (the
device suite also runs it in place of the compiled kernels). A build
compiles it ahead of time with [spinel](https://github.com/matz/spinel) through
[spinel-mrbgem](https://github.com/minishibakobo/spinel-mrbgem). The kernels are
`def self.` methods of `module StackchanAot`, typed with inline RBS (`#:`). The entries are
listed in `lib/aot_kernels.rb` (`ENTRIES`); other methods stay inside the kernel.

| Kernel | Called as | Used by |
|---|---|---|
| `StackchanAot.glyph16(w, fg, bg, r0..r15) -> String` | `Kernel#glyph16` (robot gem), core 0 | `ILI9342#blit_glyph` (16-row glyphs) |
| `StackchanAot.motion(prev, now, threshold) -> Integer` | robot gem, core 0 | `40x30` gray pictures of `StackchanCamera.thumbnail`; `amount * 65536 + x * 256 + y` |

**One instance per caller.** The VM calls its own instance (`StackchanAot.*`), a
gem `lib/aot_kernels.rb` writes with spinel-mrbgem into `build/aot/gems`. An
instance takes one call at a time.

The ear, stream and camera tasks have another,
`mrbgems/picoruby-stackchan_logic`, whose kernel is not here but in that gem. C tasks on core 1 call
its typed entries directly, one at a time under a lock; the tasks and
the lock are picoruby-multicore's (`multicore_task.h`). The two run at the same
time and share only libc: stdout among it, which the runtime writes without a
lock on this board, so a kernel does not print.

## Build

```
bin/picorake aot:setup       # spinel-mrbgem @ spinel-mrbgem.pin, spinel (matz/spinel) @ spinel-mrbgem's spinel.pin, picoruby-multicore @ multicore.pin
bin/picorake aot:esp32       # build/aot/stackchan_aot.rb and build/aot/gems/picoruby-stackchan_aot
bin/picorake aot:host        # host VM with the kernels -> build/host-aot
```

`aot:esp32` and `aot:host` run `aot:setup` themselves, and the firmware tasks
(`r2p2:setup`, `r2p2:build`, `r2p2:qemu_check`) run `aot:esp32`. The firmware and
host builds get `SPINEL` and `SPINEL_MRBGEM_DIR`, and both instances are compiled
during the mruby build with that build's own compiler, so spinel takes the
ESP32-S3's Integer width and newlib build from `xtensa-esp32s3-elf-gcc`.

## Benchmarks (host)

```
build/host-aot/bin/picoruby bench/aot_ab.rb
```

Each pair is checked for equal bytes before it is timed. Host wall-clock only;
device timings come from
`/stackchan-device-acceptance`.
