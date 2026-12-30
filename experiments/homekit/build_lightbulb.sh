#!/usr/bin/env bash
# Builds the SDK's lightbulb twice: untouched, and with its Wi-Fi helper replaced by QEMU's Ethernet.
set -eu
. "$(dirname "$0")/pins.sh"
. "$IDF_EXPORT" >/dev/null
export HOMEKIT_SDK=$SDK IDF_TARGET=${CHIP:-esp32s3}
example=$SDK/examples/lightbulb
partitions=$example/partitions_hap_optimised.csv

build() {
  out=$WORK/$1-$IDF_TARGET
  idf.py -C "$2" -B "$out" -DSDKCONFIG="$out/sdkconfig" -DSDKCONFIG_DEFAULTS="$3" -DIDF_TARGET="$IDF_TARGET" build
  idf.py -C "$2" -B "$out" -DSDKCONFIG="$out/sdkconfig" size
}

case ${1:-qemu} in
stock) build lightbulb-stock "$example" "$example/sdkconfig.defaults" ;;
qemu)
  mkdir -p "$WORK/lightbulb-qemu-$IDF_TARGET"
  printf 'CONFIG_PARTITION_TABLE_CUSTOM_FILENAME="%s"\n' "$partitions" > "$WORK/lightbulb-qemu-$IDF_TARGET.partitions"
  build lightbulb-qemu "$HOMEKIT_ROOT/lightbulb" \
    "$example/sdkconfig.defaults;$HOMEKIT_ROOT/sdkconfig.qemu;$WORK/lightbulb-qemu-$IDF_TARGET.partitions" ;;
esac
