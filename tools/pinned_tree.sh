#!/bin/sh
# pinned_tree.sh [--check] NAME DIR [STALE...]
# Leaves DIR at the commit check/lock.yml names for picoruby/NAME, cloned if it is not there. What was
# built from another commit goes: DIR/bin, DIR/build but its clones, and each STALE. A tree that someone
# has edited or committed to stays as it is, and this fails. --check only says whether DIR is there.
set -eu
check=
[ "$1" != --check ] || { check=1; shift; }
name=$1 dir=$2
shift 2
root=$(cd "$(dirname "$0")/.." && pwd)
want=$(sed -n "s/^ *$name: *\([0-9a-f]\{40\}\).*/\1/p" "$root/check/lock.yml")
[ ${#want} = 40 ] || { echo "pinned_tree: check/lock.yml names no one commit of $name" >&2; exit 1; }
done="$dir/.git/stackchan-pin"

if [ "$(cat "$done" 2>/dev/null)" = "$want" ] && [ "$(git -C "$dir" rev-parse HEAD)" = "$want" ]; then exit 0; fi
[ -z "$check" ] || exit 1

fill() {
  git -C "$1" checkout -q --detach "$want"
  if [ "$name" = picoruby ]; then
    git -C "$1" submodule --quiet sync --recursive
    git -C "$1" submodule --quiet update --init --recursive --filter=blob:none --jobs 8
  else
    # R2P2-ESP32's own picoruby is not used, and where an older checkout left it is no change.
    git -C "$1" config submodule.components/picoruby-esp32/picoruby.ignore all
  fi
  echo "$want" > "$1/.git/stackchan-pin"
}

url="https://github.com/picoruby/$name.git"
if [ ! -e "$dir/.git" ]; then
  echo "pinned_tree: $name $want -> $dir" >&2
  rm -rf "$dir.part"
  git clone -q --filter=blob:none --no-checkout "$url" "$dir.part"
  fill "$dir.part"
  mv "$dir.part" "$dir"
  exit 0
fi

was=$(git -C "$dir" rev-parse HEAD)
echo "pinned_tree: $name $was -> $want" >&2
if [ -n "$(git -C "$dir" status --porcelain --untracked-files=no --ignore-submodules=all)" ]; then
  echo "pinned_tree: $dir has edits; commit or drop them first" >&2
  exit 1
fi
git -C "$dir" remote set-url origin "$url"
git -C "$dir" fetch -q --filter=blob:none origin
if [ -z "$(git -C "$dir" for-each-ref --contains "$was" --count=1)" ]; then
  echo "pinned_tree: no branch holds $was of $dir; name it with a branch first" >&2
  exit 1
fi
rm -f "$done"
fill "$dir"
rm -rf "$dir/bin" "$@"
[ ! -d "$dir/build" ] || find "$dir/build" -mindepth 1 -maxdepth 1 ! -name repos -exec rm -rf {} +
