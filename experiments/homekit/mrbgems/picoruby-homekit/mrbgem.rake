MRuby::Gem::Specification.new('picoruby-homekit') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'HomeKit accessory on Espressif esp-homekit-sdk'

  spec.add_dependency 'mruby-task'
  spec.add_dependency 'picoruby-machine'

  spec.cc.include_paths << "#{dir}/include"
end
