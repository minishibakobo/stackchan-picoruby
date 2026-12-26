AOT_BUILD = File.expand_path('../build/aot', __dir__)

MRuby::Build.new("host-aot") do |conf|
  conf.toolchain :gcc

  conf.cc.defines << "PICORB_PLATFORM_POSIX"
  conf.cc.defines << "MRB_TICK_UNIT=4"
  conf.cc.defines << "MRB_TIMESLICE_TICK_COUNT=3"
  conf.cc.defines << "MRB_INT64"
  conf.cc.defines << "MRB_NO_BOXING"
  conf.cc.defines << "MRB_UTF8_STRING"

  conf.picoruby

  conf.linker.libraries << 'ssl'
  conf.linker.libraries << 'crypto'

  conf.gembox "mruby-posix"
  conf.gembox "minimum"
  conf.gembox "core"
  conf.gembox "stdlib"
  conf.gem core: 'picoruby-bin-picoruby'

  conf.gem gemdir: "#{AOT_BUILD}/picoruby-multicore" do |spec|
    spec.kernel "#{AOT_BUILD}/stackchan_aot.rb", %w[StackchanAot.ulaw_decode StackchanAot.glyph16 StackchanAot.motion]
  end
  conf.gem gemdir: "#{AOT_BUILD}/gems/picoruby-stackchan_aot"
end
