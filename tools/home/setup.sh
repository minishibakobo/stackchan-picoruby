#!/bin/sh
# usage: tools/home/setup.sh
# Puts what home mode is built from, at the commits of tools/home/*.pin, into build/home. None of it is in this repo.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
out=$(cd "$here/../.." && pwd)/build/home
mkdir -p "$out"
for pin in "$here"/*.pin; do
  read -r url commit <"$pin"
  dir=$out/$(basename "$pin" .pin)
  [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null || true)" = "$commit" ] && continue
  git init -q "$dir"
  git -C "$dir" fetch -q --depth 1 "$url" "$commit"
  git -C "$dir" checkout -q -f --detach "$commit"
  echo "[home:setup] $(basename "$dir") $commit"
done
