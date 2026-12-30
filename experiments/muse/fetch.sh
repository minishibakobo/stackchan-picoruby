#!/bin/sh
# Gets ESP-IDF 6.0.3 with its QEMU (beside any other ESP-IDF), the SDK and R2P2-ESP32 at the commits of pins.sh.
set -eu
. "$(dirname "$0")/pins.sh"

fetch() {
  [ -d "$3/.git" ] || git init -q "$3"
  git -C "$3" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$3" fetch -q --depth 1 "$1" "$2"
  git -C "$3" checkout -q -f --detach "$2"
}

if [ ! -d "$IDF" ]; then
  git clone -q --depth 1 -b "$IDF_TAG" --recursive --shallow-submodules --jobs 8 \
    https://github.com/espressif/esp-idf.git "$IDF"
  "$IDF/install.sh" esp32s3
  python3 "$IDF/tools/idf_tools.py" install qemu-xtensa
fi

mkdir -p "$WORK"
fetch "$SDK_URL" "$SDK_COMMIT" "$SDK"
fetch "$R2P2_URL" "$R2P2_COMMIT" "$R2P2"
git -C "$R2P2" submodule --quiet update --init --recursive --depth 1 --jobs 8
