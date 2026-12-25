MRuby::Build.new("picorake") do |conf|
  conf.toolchain :gcc

  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  conf.picoruby(alloc_estalloc: false)

  conf.linker.libraries << "ssl"
  conf.linker.libraries << "crypto"

  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  mruby_gems = "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems"
  %w[mruby-errno mruby-exit mruby-process mruby-struct mruby-signal].each { |g| conf.gem gemdir: "#{mruby_gems}/#{g}" }
  conf.gem core: "picoruby-digest"
  conf.gem github: "minishibakobo/picorake", path: "mrbgems/picorake-bin", checksum_hash: "911b1a8d7b87d8a402867af4c6c472e08fe8403b"
end
