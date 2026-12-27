# AOT kernels (spinel → spinel-mrbgem)

`kernels/*.rb` is plain Ruby, tested as such by `aot/test` on the host VM (the
device and aw88298 suites also run it in place of the compiled kernels). A build
compiles it ahead of time with [spinel](https://github.com/matz/spinel) through
[spinel-mrbgem](https://github.com/minishibakobo/spinel-mrbgem). The kernels are
`def self.` methods of `module StackchanAot`, typed with inline RBS (`#:`). The entries are
listed in `lib/aot_kernels.rb` (`ENTRIES`) and in the `spec.kernel` lines of
`build_config/esp32-stackchan.rb` and `build_config/picoruby-aot-host.rb`; other
methods stay inside the kernel.

| Kernel | Called as | Used by |
|---|---|---|
| `StackchanAot.ulaw_decode(String) -> String` | `Multicore.spawn(:ulaw_decode, chunk)` on core 1 | `AW88298#play_ulaw` |
| `StackchanAot.glyph16(w, fg, bg, r0..r15) -> String` | `Kernel#glyph16` (robot gem), core 0 | `ILI9342#blit_glyph` (16-row glyphs) |
| `StackchanAot.motion(prev, now, threshold) -> Integer` | robot gem, core 0 | `40x30` gray pictures of `StackchanCamera.thumbnail`; `amount * 65536 + x * 256 + y` |

`ulaw_decode` runs on core 1 so the decode of one chunk overlaps the blocking
I2S write of the previous one. Arguments and results cross to the worker as
MessagePack, and a reply must fit picoruby-multicore's 4096-byte output
buffer; `play_ulaw` sends 40 ms of mu-law (320 bytes at 8 kHz) per call.

**One instance per caller.** The VM calls its own instance (`StackchanAot.*`), a
gem `lib/aot_kernels.rb` writes with spinel-mrbgem into `build/aot/gems`.
picoruby-multicore compiles a second copy of the kernels and the spinel runtime
for its worker on core 1 from the same kernel file (`spec.kernel`) and keeps only
its `multicore_kernels` table global. The two run at the same time. Each instance
takes one call at a time, and the two share only libc: stdout among it, which the
runtime writes without a lock on this board, so a kernel does not print.

The ear, stream and camera tasks have an instance of their own,
`mrbgems/picoruby-stackchan_logic`, whose kernel is not here but in that gem. C tasks on core 1 call
its typed entries directly, one at a time under a lock, without picoruby-multicore.

## Build

```
bin/picorake aot:setup       # spinel-mrbgem @ spinel-mrbgem.pin, spinel (matz/spinel) @ spinel-mrbgem's spinel.pin, picoruby-multicore @ multicore.pin
bin/picorake aot:esp32       # build/aot/stackchan_aot.rb and build/aot/gems/picoruby-stackchan_aot
bin/picorake aot:host        # host VM with the kernels + multicore's pthread port -> build/host-aot
```

spinel-mrbgem stays at the commit picoruby-multicore's `spinel/kernel.rb` pins:
multicore refuses a build whose loaded spinel-mrbgem differs from it.
`aot:esp32` and `aot:host` run `aot:setup` themselves, and the firmware tasks
(`r2p2:setup`, `r2p2:build`, `r2p2:qemu_check`) run `aot:esp32`. The firmware and
host builds get `SPINEL` and `SPINEL_MRBGEM_DIR`, and both instances are compiled
during the mruby build with that build's own compiler, so spinel takes the
ESP32-S3's Integer width and newlib build from `xtensa-esp32s3-elf-gcc`.

## Benchmarks (host)

```
cat mrbgems/picoruby-aw88298/mrblib/aw88298.rb bench/aot_ab.rb > build/aot_ab.rb
build/host-aot/bin/picoruby build/aot_ab.rb
```

Each pair is checked for equal bytes before it is timed. Host wall-clock only;
`play_ulaw` waits for the clip's own playing time, and device timings come from
`/stackchan-device-acceptance`.
