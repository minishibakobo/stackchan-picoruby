# R2P2-ESP32's xtensa-esp-picoruby.rb without its shell, filesystem, network and drivers: the VM, GPIO and Muse.
MRuby::CrossBuild.new('muse-picoruby') do |conf|
  conf.toolchain('gcc')
  prefix = "xtensa-#{ENV.fetch('CONFIG_IDF_TARGET')}-elf"
  conf.cc.command = "#{prefix}-gcc"
  conf.linker.command = "#{prefix}-ld"
  conf.archiver.command = "#{prefix}-ar"
  conf.cc.host_command = 'gcc'
  conf.cc.flags.concat(%w[-Wall -Wno-format -Wno-unused-function -Wno-maybe-uninitialized -mlongcalls])
  conf.cc.flags.concat(%w[-Os -ffunction-sections -fdata-sections])
  conf.cc.defines.concat(%w[
    MRB_TICK_UNIT=10 MRB_TIMESLICE_TICK_COUNT=1 MRBC_CONVERT_CRLF=1 MRB_UTF8_STRING
    MRB_INT32 MRB_WORD_BOXING MRB_32BIT PICORB_ALLOC_ESTALLOC PICORB_ALLOC_ALIGN=8
    NDEBUG PICORB_PLATFORM_ESP32 PM_ARENA_INITIAL_SIZE=2048 PM_CONSTANT_POOL_MIN_CAPACITY=128
  ])

  conf.picoruby
  conf.gembox 'minimum'
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-task"
  conf.gem core: 'picoruby-require'
  conf.gem core: 'picoruby-machine'
  conf.gem core: 'picoruby-gpio'
  conf.gem gemdir: File.expand_path('../mrbgems/picoruby-muse-sdk', __dir__)
end
