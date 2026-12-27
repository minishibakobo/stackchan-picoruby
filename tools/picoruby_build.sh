#!/bin/sh
# usage: tools/picoruby_build.sh COMMAND [ARG...]
# Runs COMMAND, a build of PicoRuby, on the CRuby that .ruby-version names, with ZJIT, through ccache where it is installed.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
want=$(cat "$root/.ruby-version")

is_wanted() {
  [ -x "$1/ruby" ] && [ "$("$1/ruby" -e 'print RUBY_VERSION')" = "$want" ]
}

export BUNDLE_FROZEN=true
unset $(env | sed -n 's/^\(BUNDLER_ORIG_[A-Z_]*\)=.*/\1/p') \
  RUBYOPT RUBYLIB GEM_HOME GEM_PATH BUNDLE_GEMFILE BUNDLE_LOCKFILE BUNDLE_BIN_PATH BUNDLER_VERSION BUNDLER_SETUP

if command -v ccache >/dev/null; then
  export CC="${CC:-ccache gcc}" CXX="${CXX:-ccache g++}" IDF_CCACHE_ENABLE=1
fi

for bin in ${PICORUBY_BUILD_RUBY:+"$PICORUBY_BUILD_RUBY"} \
           "$HOME/.rbenv/versions/$want/bin" "$HOME/.rubies/ruby-$want/bin" "$HOME/.asdf/installs/ruby/$want/bin" \
           "$HOME/.local/share/mise/installs/ruby/$want/bin" "/opt/hostedtoolcache/Ruby/$want/x64/bin" \
           "/opt/ruby-$want/bin" "$(dirname "$(command -v ruby)")"; do
  if is_wanted "$bin"; then
    PATH="$bin:$PATH"
    export PATH
    if "$bin/ruby" --zjit -e 0 2>/dev/null; then
      export RUBYOPT="--zjit --zjit-call-threshold=1000"
    else
      echo "picoruby_build: $bin/ruby has no ZJIT; building without it" >&2
    fi
    exec "$@"
  fi
done
echo "picoruby_build: no Ruby $want (PICORUBY_BUILD_RUBY names its bin directory); building with $(ruby -v)" >&2
exec "$@"
