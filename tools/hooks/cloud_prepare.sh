#!/bin/sh
# SessionStart hook of a cloud session: builds in the background what the environment's setup script
# leaves (the firmware of the QEMU check), behind a lock that the builds of bin/picorake wait for.
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
[ -d "$HOME/esp/esp-idf-v5.5.4" ] || exit 0
command -v flock >/dev/null || exit 0

root=$(cd "$(dirname "$0")/../.." && pwd)
r2p2="$root/vendor/R2P2-ESP32"
picoruby="$r2p2/components/picoruby-esp32/picoruby"
log=/tmp/stackchan-picoruby-debug/prepare.log
export LC_ALL=C.UTF-8 STACKCHAN_PREPARING=1

mkdir -p "$root/build" "${log%/*}"
exec 9> "$root/build/prepare.lock"
flock -n 9 || exit 0
exec >> "$log" 2>&1

# The setup script's tree can be days old. An untouched one moves to the commit bin/picorake would
# clone today, and the host VM built from the old picoruby goes.
default_of() {
  sed -n "s/^$1 *= *ENV\\[[^]]*\\] *|| *\"\\([^\"]*\\)\".*/\\1/p" "$root/Rakefile"
}

refresh() {
  ref=$(default_of R2P2_ESP32_REF)
  repo=$(default_of R2P2_ESP32_REPO)
  was=$(git -C "$r2p2" rev-parse HEAD) || return 0
  [ "$was" != "$ref" ] || return 0
  [ -n "$(git -C "$r2p2" branch -r --contains "$was")" ] || return 0
  [ -z "$(git -C "$r2p2" status --porcelain --untracked-files=no)" ] || return 0
  git -C "$r2p2" remote set-url origin "$repo"
  git -C "$r2p2" fetch -q --filter=blob:none origin "$ref" || return 0
  rm -rf "$picoruby/build/host" "$picoruby/bin"
  git -C "$r2p2" checkout -q --detach "$ref" &&
    git -C "$r2p2" submodule --quiet sync --recursive &&
    git -C "$r2p2" submodule --quiet update --init --recursive --filter=blob:none --jobs 8
}

date -u +"[prepare] start %FT%TZ"
{
  flock 7
  [ ! -d "$r2p2" ] || refresh
} 7> "$root/build/picorake.lock"
rc=0
"$root/bin/picorake" r2p2:qemu_check || rc=$?
date -u +"[prepare] end %FT%TZ rc=$rc"
