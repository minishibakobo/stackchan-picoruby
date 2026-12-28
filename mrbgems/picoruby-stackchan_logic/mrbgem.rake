$LOAD_PATH.unshift("#{ENV.fetch('SPINEL_MRBGEM_DIR')}/lib") unless $LOAD_PATH.include?("#{ENV.fetch('SPINEL_MRBGEM_DIR')}/lib")
require 'spinel_mrbgem'

MRuby::Gem::Specification.new('picoruby-stackchan_logic') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.add_dependency 'picoruby-multicore'
  spec.summary = 'What the StackChan ear, stream and camera tasks decide, in Ruby compiled by spinel'

  kernel = File.join(__dir__, 'kernel', 'stackchan_logic.rb')
  entries = File.read(kernel).scan(/^  def self\.(\w+)/).map { |name,| "StackchanLogic.#{name}" }
  spec.cc.defines << 'SP_GC_THRESHOLD_INIT=16384'
  SpinelMrbgem::Mrbgem.setup(spec, kernel: kernel, entries: entries, name: 'stackchan_logic')
  spec.export_include_paths << "#{dir}/include"
end
