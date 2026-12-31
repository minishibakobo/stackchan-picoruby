require_relative '../lib/external_bss'

MRuby::CrossBuild.new('esp32-picoruby') do |conf|
  conf.toolchain('gcc')

  ccache = ENV['IDF_CCACHE_ENABLE'] == '1' ? 'ccache ' : ''
  conf.cc.command = "#{ccache}xtensa-#{ENV['CONFIG_IDF_TARGET']}-elf-gcc"
  conf.linker.command = "xtensa-#{ENV['CONFIG_IDF_TARGET']}-elf-ld"
  conf.archiver.command = "xtensa-#{ENV['CONFIG_IDF_TARGET']}-elf-ar"

  conf.cc.host_command = 'gcc'
  conf.cc.flags << '-Wall'
  conf.cc.flags << '-Wno-format'
  conf.cc.flags << '-Wno-unused-function'
  conf.cc.flags << '-Wno-maybe-uninitialized'
  conf.cc.flags << '-mlongcalls'
  conf.cc.flags << '-specs=picolibc.specs' if ENV['CONFIG_LIBC_PICOLIBC']

  conf.cc.defines << 'MRB_TICK_UNIT=10'
  conf.cc.defines << 'MRB_TIMESLICE_TICK_COUNT=1'
  conf.cc.defines << 'MRBC_CONVERT_CRLF=1'
  conf.cc.defines << 'MRB_UTF8_STRING'
  conf.cc.defines << 'MRB_INT32'
  conf.cc.defines << 'MRB_WORD_BOXING'
  conf.cc.defines << 'MRB_32BIT'
  conf.cc.defines << 'MRB_BIGINT_POOL_SIZE=0'
  conf.cc.defines << 'PICORB_ALLOC_ESTALLOC'
  conf.cc.defines << 'PICORB_ALLOC_ALIGN=8'
  conf.cc.defines << 'NDEBUG'
  conf.cc.defines << "PICORB_PLATFORM_ESP32"
  conf.cc.defines << 'PM_ARENA_INITIAL_SIZE=2048'
  conf.cc.defines << 'PM_CONSTANT_POOL_MIN_CAPACITY=128'
  conf.cc.defines << "USE_WIFI" if ENV['USE_WIFI']

  if ENV['PICORB_DEBUG']
    conf.cc.defines << 'ESTALLOC_DEBUG'
    conf.enable_debug
  end

  conf.picoruby
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-bigint"
  conf.gembox 'minimum'
  conf.gembox 'core'
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-kernel-ext"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-string-ext"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-array-ext"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-objectspace"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-metaprog"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-error"
  conf.gem gemdir: "#{MRUBY_ROOT}/mrbgems/picoruby-mruby/lib/mruby/mrbgems/mruby-sprintf"
  conf.gem core: 'picoruby-esp32'
  conf.gem core: "picoruby-shell"
  conf.gem core: 'picoruby-base64'
  conf.gem core: 'picoruby-yaml'
  conf.gem core: 'picoruby-shinonome'
  conf.gem core: 'picoruby-gpio'
  conf.gem core: 'picoruby-i2c'
  conf.gem core: 'picoruby-spi'
  conf.gem core: 'picoruby-uart'
  conf.gem core: 'picoruby-ble'
  conf.gem core: 'picoruby-drb'
  conf.gem github: 'minishibakobo/picoruby-ili9342',            branch: 'main'
  conf.gem github: 'minishibakobo/picoruby-py32-io-expander',   branch: 'main'
  conf.gem github: 'minishibakobo/picoruby-scservo',            branch: 'main'
  conf.gem(gemdir: File.expand_path('../build/aot/gems/picoruby-stackchan_aot', __dir__)) { |spec| ExternalBss.move(spec) }
  conf.gem(gemdir: File.expand_path('../build/aot/picoruby-multicore', __dir__)) { |spec| spec.no_kernels }
  conf.gem(gemdir: File.expand_path('../mrbgems/picoruby-stackchan_logic', __dir__)) { |spec| ExternalBss.move(spec) }
  conf.gem gemdir: File.expand_path('../mrbgems/picoruby-stackchan-board', __dir__)
  conf.gem gemdir: File.expand_path('../mrbgems/picoruby-stackchan-sound', __dir__)
  conf.gem gemdir: File.expand_path('../mrbgems/picoruby-stackchan-camera', __dir__)
  if ENV['HOME_GEMS']
    conf.gem gemdir: File.expand_path('../mrbgems/picoruby-stackchan-home', __dir__)
    conf.gem gemdir: "#{ENV['HOME_GEMS']}/picoruby-homekit"
    conf.gem gemdir: "#{ENV['HOME_GEMS']}/picoruby-muse"
  end
  conf.gem core: 'picoruby-mbedtls'
  conf.gem core: 'picoruby-socket'
  conf.gem core: 'picoruby-network'
end
