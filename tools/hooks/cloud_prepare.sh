#!/bin/sh
# SessionStart hook of a cloud session: builds in the background what the environment's setup script
# leaves (the firmware of the QEMU check), behind a lock that the builds of bin/picorake wait for.
[ "${CLAUDE_CODE_REMOTE:-}" = true ] || exit 0
[ -d "$HOME/esp/esp-idf-v5.5.4" ] || exit 0
command -v flock >/dev/null || exit 0

root=$(cd "$(dirname "$0")/../.." && pwd)
log=/tmp/stackchan-picoruby-debug/prepare.log
export LC_ALL=C.UTF-8 STACKCHAN_PREPARING=1

mkdir -p "$root/build" "${log%/*}"
exec 9> "$root/build/prepare.lock"
flock -n 9 || exit 0
exec >> "$log" 2>&1

date -u +"[prepare] start %FT%TZ"
rc=0
"$root/bin/picorake" r2p2:qemu_check || rc=$?
date -u +"[prepare] end %FT%TZ rc=$rc"
