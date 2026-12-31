MRuby::Gem::Specification.new('picoruby-stackchan-live') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.add_dependency 'picoruby-stackchan_logic'
  spec.add_dependency 'picoruby-multicore'
  spec.add_dependency 'picoruby-moqt'
  spec.add_dependency 'picoruby-sdu-streams'
  spec.export_include_paths << "#{dir}/include"
  spec.summary = 'The StackChan live task: sound first, then the newest picture, over an L2CAP channel beside the commands'
end
