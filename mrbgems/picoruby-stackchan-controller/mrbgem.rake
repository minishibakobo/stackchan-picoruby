MRuby::Gem::Specification.new('picoruby-stackchan-controller') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'StackChan controller engine: BLE central, daemon, CLI and calibration'
  spec.add_dependency 'picoruby-ble'
  spec.add_dependency 'picoruby-drb-ble'
  spec.add_dependency 'picoruby-json'

  version = "module StackChan\n  VERSION = #{File.read(File.expand_path('../../VERSION', __dir__)).strip.dump}\nend\n"
  stamp = "#{build_dir}/version.rb"
  FileUtils.mkdir_p(build_dir)
  File.write(stamp, version) unless File.exist?(stamp) && File.read(stamp) == version
  spec.rbfiles << stamp
end
