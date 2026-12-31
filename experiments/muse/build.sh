#!/usr/bin/env bash
# build.sh sdk|bench|ruby [psram|nopsram|dualkey]    BENCH=1 adds the QEMU test entry to ruby.
#   sdk    the SDK alone, its own project, for QEMU
#   bench  the SDK and the QEMU test entry, without Ruby
#   ruby   the SDK and PicoRuby; without BENCH=1 this is the product build, its test entry not even compiled
set -eu
. "$(dirname "$0")/pins.sh"
kind=$1
board=${2:-psram}
picoruby=$R2P2/components/picoruby-esp32/picoruby
esp32=$SDK/esp32
export LC_ALL=C.UTF-8 IDF_CCACHE_ENABLE=1 R2P2 MUSE_SDK=$SDK MUSE_ROOT
export RBENV_VERSION=$(cat "$MUSE_ROOT/../../.ruby-version")
bench=${BENCH:-}
[ "$kind" != bench ] || bench=1

if [ "$kind" = ruby ] && [ ! -x "$picoruby/bin/mrbc" ]; then
  (cd "$picoruby" && bundle install && rake)
fi
. "$IDF/export.sh" >/dev/null 2>&1

case $board in
psram) defaults="$esp32/devices/sdkconfig.espressif-s3-devkitc-1" ;;
nopsram) defaults="$MUSE_ROOT/overlays/sdkconfig.s3-nopsram" ;;
dualkey) defaults="$MUSE_ROOT/overlays/sdkconfig.s3-nopsram;$MUSE_ROOT/overlays/sdkconfig.chain-dualkey" ;;
esac
if [ -n "$bench" ] || [ "$kind" = sdk ]; then
  defaults="$defaults;$MUSE_ROOT/overlays/sdkconfig.qemu"
  [ "$board" != psram ] || defaults="$defaults;$MUSE_ROOT/overlays/sdkconfig.qemu-psram"
fi

project=$MUSE_ROOT/firmware
if [ "$kind" = sdk ]; then
  project=$esp32
else
  defaults="$defaults;$WORK/sdkconfig.paths"
  # The SDK's own table for 8 MB boards: its default one has slots of 2 MB, too small with Ruby.
  printf '%s\n' "CONFIG_PARTITION_TABLE_CUSTOM_FILENAME=\"$esp32/partitions_muse_8mb.csv\"" \
    "CONFIG_SECURE_BOOT_SIGNING_KEY=\"$esp32/dev_signing_key.pem\"" > "$WORK/sdkconfig.paths"
fi
out=$WORK/$kind${BENCH:+-bench}-$board
export MUSE_KIND=$kind MUSE_BENCH=$bench
export MUSE_APP=${MUSE_APP:-$MUSE_ROOT/app/${BENCH:+bench_}app.rb}
mkdir -p "$out"
rm -f "$out/sdkconfig"
idf() {
  idf.py -C "$project" -B "$out" -DSDKCONFIG="$out/sdkconfig" -DIDF_TARGET=esp32s3 \
    -DSDKCONFIG_DEFAULTS="$esp32/sdkconfig.defaults;$defaults" "$@"
}
idf build
idf size > "$out/size.txt"
idf size-components > "$out/size-components.txt"
