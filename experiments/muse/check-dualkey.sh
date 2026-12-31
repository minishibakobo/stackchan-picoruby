#!/bin/sh
set -eu
cd "$(dirname "$0")"
rm -f build/ruby-dualkey/checked.sha256
./build.sh ruby dualkey
BENCH=1 ./build.sh ruby dualkey
ruby check.rb build/ruby-bench-dualkey
shasum -a 256 build/ruby-dualkey/muse-picoruby.bin > build/ruby-dualkey/checked.sha256
