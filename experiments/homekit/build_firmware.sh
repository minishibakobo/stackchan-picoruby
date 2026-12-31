#!/usr/bin/env bash
# Builds PicoRuby with (homekit) or without (baseline) the HomeKit gem and SDK.
set -eu
. "$(dirname "$0")/pins.sh"
picoruby=$R2P2/components/picoruby-esp32/picoruby
kind=${1:-homekit}
export LC_ALL=C.UTF-8

if [ ! -x "$picoruby/bin/mrbc" ]; then
  (cd "$picoruby" && bundle install && rake)
fi

. "$IDF_EXPORT" >/dev/null
export HOMEKIT_SDK=$SDK R2P2 PICORB_VM=mruby IDF_TARGET=${CHIP:-esp32s3}
out=$WORK/$kind${PSRAM:+-psram}${WIFI_RAM:+-wifi}-$IDF_TARGET
export STORAGE_DIR=$out.storage
mkdir -p "$STORAGE_DIR/home"
defaults="$HOMEKIT_ROOT/firmware/sdkconfig.defaults"
case $kind in
dualkey*)
  defaults="$defaults;$HOMEKIT_ROOT/sdkconfig.dualkey"
  export HEAP_SIZE=${HEAP_SIZE:-176128} ;;
esac
case $kind in
homekit)
  app=$HOMEKIT_ROOT/app/app.rb
  export PICORUBY_EXTRA_GEMS=$HOMEKIT_ROOT/picoruby_gems.rb ;;
dualkey)
  app=$HOMEKIT_ROOT/app/dualkey.rb
  export BOARD_WIFI=1 PICORUBY_EXTRA_GEMS=$HOMEKIT_ROOT/picoruby_gems.rb ;;
dualkey-qemu)
  app=$HOMEKIT_ROOT/app/app.rb
  export WIFI_RAM=1 PICORUBY_EXTRA_GEMS=$HOMEKIT_ROOT/picoruby_gems.rb ;;
baseline)
  app=$HOMEKIT_ROOT/app/baseline.rb
  export WITHOUT_HOMEKIT=1 ;;
esac
"$picoruby/bin/mrbc" -o "$STORAGE_DIR/home/app.mrb" "$app"

case $kind in
dualkey) defaults="$defaults;$HOMEKIT_ROOT/sdkconfig.usb" ;;
*) defaults="$defaults;$HOMEKIT_ROOT/sdkconfig.qemu" ;;
esac
[ -z "${PSRAM:-}" ] || defaults="$defaults;$R2P2/sdkconfigs/$PSRAM"
[ "$kind" != homekit ] || [ -z "${WIFI_RAM:-}" ] || export USE_WIFI=yes
rm -rf "$picoruby/build/esp32-picoruby"
rm -f "$out/sdkconfig"
idf.py -C "$HOMEKIT_ROOT/firmware" -B "$out" -DSDKCONFIG="$out/sdkconfig" -DSDKCONFIG_DEFAULTS="$defaults" \
  -DIDF_TARGET="$IDF_TARGET" -DPICORB_VM=mruby build
idf.py -C "$HOMEKIT_ROOT/firmware" -B "$out" -DSDKCONFIG="$out/sdkconfig" size
idf.py -C "$HOMEKIT_ROOT/firmware" -B "$out" -DSDKCONFIG="$out/sdkconfig" size-components > "$out.components"
