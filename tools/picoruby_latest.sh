#!/bin/sh
# Writes the newest commit of upstream picoruby's master into check/lock.yml. It builds, tests and
# commits nothing: the next bin/picorake moves vendor/picoruby to it.
set -eu
lock=$(cd "$(dirname "$0")/.." && pwd)/check/lock.yml
new=$(git ls-remote https://github.com/picoruby/picoruby.git refs/heads/master | cut -f1)
old=$(sed -n 's/^picoruby: *\([0-9a-f]\{40\}\).*/\1/p' "$lock")
[ ${#new} = 40 ] && [ ${#old} = 40 ] || { echo "picoruby:latest: GitHub said '$new', check/lock.yml says '$old'" >&2; exit 1; }
if [ "$new" = "$old" ]; then echo "picoruby $old is the newest"; exit 0; fi
sed "s/^picoruby: *$old/picoruby: $new/" "$lock" > "$lock.new"
cat "$lock.new" > "$lock"
rm "$lock.new"
echo "picoruby $old -> $new"
echo "https://github.com/picoruby/picoruby/compare/$old...$new"
echo "What to run before it is committed: bin/picorake check:sheet"
