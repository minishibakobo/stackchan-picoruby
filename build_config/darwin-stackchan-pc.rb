HAL_DARWIN = File.expand_path("../vendor/R2P2-darwin/mrbgems", __dir__)

MRuby::Build.new do |conf|
  conf.toolchain :gcc

  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "PICORB_ALLOC_ALIGN=8"
  conf.cc.defines << "PICORB_ALLOC_ESTALLOC"
  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "PICORB_PLATFORM_DARWIN"
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  conf.picoruby

  conf.linker.libraries << "ssl"
  conf.linker.libraries << "crypto"

  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gembox "shell"
  conf.gembox "networking"
  conf.gem gemdir: "#{HAL_DARWIN}/hal-socket-darwin"
  conf.gem core: "picoruby-bin-picoruby"
  conf.gem core: "picoruby-bin-r2p2"
  conf.gem core: "picoruby-ble"
  conf.gem gemdir: "#{HAL_DARWIN}/hal-ble-darwin"
  conf.gem gemdir: "#{HAL_DARWIN}/hal-cyw43-darwin"
  conf.gem core: "picoruby-picotest"
  conf.gem gemdir: "#{HAL_DARWIN}/hal-task-darwin"
  conf.gem github: "minishibakobo/picoruby-foundation-model", branch: "main"
  conf.gem github: "minishibakobo/picoruby-vision", branch: "main"
end
