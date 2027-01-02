#!/bin/sh
# usage: GEM=NAME [SOURCE=part-of-a-path] [JOBS=n] [TIMEOUT=s] tools/mutation_box.sh
# Runs the changed sources of a gem in a container with no network that cannot write to the checkout.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
ruby=$(ruby -e 'print RbConfig::CONFIG["prefix"]')
prism=$(bundle show prism)
case "${GEM:-si12t}" in
  stackchan-camera|stackchan-feeling|stackchan_logic) set -- "$ruby/bin/bundle" exec "$ruby/bin/ruby" tools/mutation_host.rb ;;
  *) set -- "$root/build/mutation/host-mutation/bin/picorake" -f "$root/tools/mutation.rake" run ;;
esac
scservo=${SCSERVO_RB:-$(dirname "$root")/picoruby-scservo/mrblib/scservo.rb}
[ ! -f "$scservo" ] || set -- -v "$scservo:$scservo:ro" -e SCSERVO_RB="$scservo" ubuntu:24.04 "$@"
[ -f "$scservo" ] || set -- ubuntu:24.04 "$@"
exec docker run --rm --network none --read-only --tmpfs /tmp:exec -v /usr:/usr:ro -v /etc/alternatives:/etc/alternatives:ro -v "$root:$root:ro" -v "$ruby:$ruby:ro" \
  -w "$root" -e "PATH=$ruby/bin:/usr/bin:/bin" -e HOME=/tmp -e LC_ALL=C.UTF-8 -e REPO="$root" -e PRISM_LIB="$prism/lib" \
  -e GEM="${GEM:-si12t}" ${SOURCE:+-e SOURCE="$SOURCE"} ${JOBS:+-e JOBS="$JOBS"} ${TIMEOUT:+-e TIMEOUT="$TIMEOUT"} ${PICOTEST_VM:+-e PICOTEST_VM="$PICOTEST_VM"} "$@"
