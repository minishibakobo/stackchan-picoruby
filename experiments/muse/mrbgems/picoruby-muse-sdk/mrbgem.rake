MRuby::Gem::Specification.new('picoruby-muse-sdk') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = "Muse's own commands of a gadget, answered by Ruby blocks (Meta Muse Gadget SDK)"
  spec.require_name = 'muse'

  spec.add_dependency 'mruby-task'
  spec.add_dependency 'picoruby-machine'

  spec.cc.include_paths << "#{dir}/include"
  spec.cc.include_paths << ENV.fetch('MUSE_CJSON_DIR')
end
