# rigor

[rigor](https://github.com/rigortype/rigor) is a type-inference static analyzer for Ruby.
It runs on the host over `acceptance/ apps/ lib/ mrbgems/ pc/ test/ test-host/`.

## Why it is not in the Gemfile

This repo pins `prism` to the version picoruby vendors, which the test harness,
`lib/qemu_gate.rb` and the `test-host/` source checks parse against. In the same Gemfile rigor
would constrain that pin, so it gets its own gemset under `vendor/rigor-tool/` (gitignored) and never enters
`Gemfile`. `bin/picorake rigor:setup` installs it; `RIGOR_COMMIT` in `tools/rigor.rb` pins which one.

Anything that shells out to rigor must drop the bundler environment first — `BUNDLE_GEMFILE`
and `RUBYOPT=-rbundler/setup` survive into the child and make it resolve this repo's Gemfile
against the tool gemset, which aborts with `Bundler::GemNotFound`. `tools/rigor.rb`'s `unbundled`
helper does this.

## Tasks

| Task | Does |
|---|---|
| `bin/picorake rigor:check` | Fail on any diagnostic not in `rigor.baseline.json`. `bin/picorake test` runs it. Aborts first if any `signature_paths` entry resolves to nothing — `rigor diff` prints only the diff, so without that check a tree that skipped `bin/picorake vendor:setup` analyses every picoruby type as Dynamic and still reports 0 new. |
| `bin/picorake test:changed` | Makes the same comparison from `rigor check --incremental`, which analyses again only the changed files and those that depend on them. `rigor check --verify-incremental --verify-incremental-edits=N` compares that with a full run (about 9 minutes for N=8); do it when `RIGOR_COMMIT` moves. |
| `bin/picorake rigor:all` | Print every current diagnostic, snapshot or not. |
| `bin/picorake rigor:snapshot` | Rewrite `rigor.baseline.json` from the current diagnostics. |
| `bin/picorake rigor:setup` | Install the tool gemset. Idempotent; the other tasks depend on it. |
| `bin/picorake rigor:mcp` | Run rigor's MCP server over stdio. `.mcp.json` starts it as `rigor`, so a Claude Code session in this repo can call `rigor_type_of`, `rigor_check` and the other tools. The setup it runs first writes to stderr, so stdout carries only the protocol. |

rigor is taken from a commit: 0.5.1, the newest release, refuses Ruby 4.1, and the commit is tested on it. Go back
to a release when one accepts the Ruby of `.ruby-version`. Another Ruby or another commit installs the gemset anew.

## The snapshot

`rigor.baseline.json` freezes the current diagnostics so `rigor:check` reports only
what is new. Regenerate it with `bin/picorake rigor:snapshot` **only** after reading what changed —
the point of the file is that a new diagnostic has to be looked at, not absorbed.

rigor emits absolute paths for source diagnostics and matches `diff` on the raw string, so
`rigor:snapshot` strips the repo root before writing and `rigor:check` puts it back into a
temp copy. The committed file therefore survives a different checkout.

A snapshot entry is not an accepted defect. The entries fall into these kinds, and a new one
has to be placed in one of them (or fixed) before it goes into the file.

False positives of the pinned rigor, in these shapes:

- **A method that returns only from inside its body reads as returning nil.** A `while true`
  that leaves by `return` (`CLI#verb_touch`).
- **A checked value is not narrowed where it is read.** A Hash element read again after the
  `nil?` check that raises on it (`Session#read_pos`), or the first of a pair read after `return code if code` on the second
  (`CLI#calibrate_full`'s `poses`).
- **A variable captured by a Proc keeps its value at the Proc's definition** — whether the Proc
  mutates it (`calls += 1`, a fake clock built from `reads.shift`) or it is assigned after the
  Proc is built (`rx = nil; rx = receiver(pump: -> { rx.reset })`). The first shape folds a
  condition; the second reads the variable as nil.
- **A test's assertion does not narrow a Prism node.** `assert_kind_of`, the `is_a?` on the node an
  argument is read from again, or a check of the method's name says which node it is; rigor keeps
  `Prism::Node`, which has no `name`, `value`, `parts` or `unescaped` (`test-host/`).

Not false positives:

- `call.possible-nil-receiver` on receivers that really are nullable in RBS — `String#unpack1`,
  `String#byteslice`, `String#getbyte`, `String#[]`, `Array#first`, `Enumerable#find`, a
  `rescue`-assigned local read after the block, a regexp capture read after `assert_not_nil` —
  which the code relies on being non-nil without saying so. A `String#[]` used as a Hash key
  makes the inferred key `String?` (`CLI#parse_kw`).
- `test/pc/send_builder_test.rb` passes `:rgb` to `SendBuilder#led` on purpose, to see it
  rejected; the RBS is right that it is outside the colour union.
- `apps/ios/app.rb` passes a `Mind`, which has no `music`, as the voice. The iPhone reads its sound
  files itself, so nothing asks it for one.
- An info that the Gemfile carries gems with no RBS.

## Signatures

`signature_paths` loads picoruby's own RBS for the peripherals `apps/` and `mrbgems/` name, so
`BLE`, `I2C`, `GPIO`, `SPI`, `UART` and `Machine` resolve instead of reading `Dynamic`. This is
also the mechanism by which a picoruby bump becomes a `rigor:check` diff — a renamed method or a
changed return type shows up here rather than in a grep.

`tools/rigor.rb` pins `rbs` at `RBS_VERSION` beside rigor, because rigor takes any version from 3.0
up. From 4.3.0 `rbs` declares `Kernel#trap`, and so does picoruby-machine's `signal.rbs`; 88 classes
then fail to build and read `Dynamic[top]`.

Two constraints on that list:

- **Never point it at the whole `mrbgems` tree.** picoruby reimplements parts of the stdlib, so
  `picoruby-base64/sig/base64.rbs` redeclares the `Base64` that rbs ships. One such collision
  raises `RBS::DuplicatedDeclarationError` and collapses the entire environment to nil —
  `RBS classes available: 0`, every type reads `Dynamic[top]`, and the run reports EMPTY rather
  than clean.
- **The per-gem sig files are not self-contained.** `picoruby-uart/sig/uart.rbs` opens with
  `include IRQ`, declared over in `picoruby-irq`. Loading uart without irq leaves `UART` unbuilt
  and silently Dynamic.

The picoruby paths live under the gitignored `vendor/` checkout, so `bin/picorake vendor:setup` must
have run. That costs nothing: `bin/picorake test` already needs the same tree to build the picotest VM.

This repo's own gems carry hand-written `sig/` in the upstream picoruby layout
(`mrbgems/picoruby-<gem>/sig/*.rbs`), also listed in `signature_paths`. They are hand-written
rather than generated: `rigor sig-gen` emits only the methods it can fully type and says
nothing about the rest, writes them to a mirrored
`sig/<source path>.rbs` instead of the gem's own `sig/`, and with `--params=observed` narrows a
parameter to whatever one call site happened to pass (`def face: (:smile)`). Useful as a
cross-check, not as the artifact.

The collaborators a class takes — the I2C bus, the I2S sink, the PY32 expander, the
controller's central, radio and voice — are declared as interfaces scoped inside the class
(`Si12T::_Bus`, `Session::_Central`) rather than as `I2C` or a concrete class, so the host
fakes satisfy them structurally. The controller's signatures also read
picoruby-ble's, because `Controller::Radio` is a subclass of `BLE`.

The LCD, PY32 and servo gems are fetched by the firmware build into `build/repos/`, not
`vendor/`, so their signatures are not loaded and `ILI9342` still types as Dynamic.
