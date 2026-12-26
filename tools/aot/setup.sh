#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
DEST="$ROOT/build/aot"
SPINEL_MRBGEM_REPO=${SPINEL_MRBGEM_REPO:-https://github.com/minishibakobo/spinel-mrbgem.git}
SPINEL_REPO=${SPINEL_REPO:-https://github.com/matz/spinel.git}
MULTICORE_REPO=${MULTICORE_REPO:-https://github.com/minishibakobo/picoruby-multicore.git}
C_MRBGEM_REPO=${C_MRBGEM_REPO:-https://github.com/minishibakobo/c-mrbgem.git}
mkdir -p "$DEST"

fetch_at() {
  local repo=$1 sha=$2 dir=$3
  if [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" = "$sha" ]; then return 0; fi
  rm -rf "$dir"
  local format=sha1
  if [ ${#sha} = 64 ]; then format=sha256; fi
  git init -q --object-format=$format "$dir"
  git -C "$dir" fetch -q --depth 1 "$repo" "$sha"
  git -C "$dir" checkout -q --detach FETCH_HEAD
}

SPINEL_MRBGEM_PIN=$(tr -d '[:space:]' < "$ROOT/aot/spinel-mrbgem.pin")
fetch_at "$SPINEL_MRBGEM_REPO" "$SPINEL_MRBGEM_PIN" "$DEST/spinel-mrbgem"
SPINEL_PIN=$(tr -d '[:space:]' < "$DEST/spinel-mrbgem/spinel.pin")
if [ "$(git -C "$DEST/spinel" rev-parse HEAD 2>/dev/null || true)" != "$SPINEL_PIN" ] || [ ! -x "$DEST/spinel/bin/spinel" ]; then
  fetch_at "$SPINEL_REPO" "$SPINEL_PIN" "$DEST/spinel"
  make -C "$DEST/spinel" deps
  make -C "$DEST/spinel" -j"$(nproc 2>/dev/null || sysctl -n hw.ncpu)"
fi
MULTICORE_PIN=$(tr -d '[:space:]' < "$ROOT/aot/multicore.pin")
fetch_at "$MULTICORE_REPO" "$MULTICORE_PIN" "$DEST/picoruby-multicore"
MULTICORE_SPINEL_MRBGEM=$(sed -n "s/^ *COMMIT = '\([0-9a-f]*\)'.*/\1/p" "$DEST/picoruby-multicore/spinel/kernel.rb")
if [ "$MULTICORE_SPINEL_MRBGEM" != "$SPINEL_MRBGEM_PIN" ]; then
  echo "aot/spinel-mrbgem.pin is $SPINEL_MRBGEM_PIN, but picoruby-multicore $MULTICORE_PIN builds with spinel-mrbgem $MULTICORE_SPINEL_MRBGEM" >&2
  exit 3
fi
C_MRBGEM_PIN=$(tr -d '[:space:]' < "$ROOT/aot/c-mrbgem.pin")
fetch_at "$C_MRBGEM_REPO" "$C_MRBGEM_PIN" "$DEST/c-mrbgem"
echo "spinel-mrbgem $SPINEL_MRBGEM_PIN, spinel $SPINEL_PIN, picoruby-multicore $MULTICORE_PIN, c-mrbgem $C_MRBGEM_PIN"
