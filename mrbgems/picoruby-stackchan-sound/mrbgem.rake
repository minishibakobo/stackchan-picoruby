MRuby::Build.current.gem(File.expand_path('engine', __dir__))
MRuby::Build.current.gem(File.expand_path('aec', __dir__))

MRuby::Gem::Specification.new('picoruby-stackchan-sound') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.add_dependency 'picoruby-stackchan_logic'
  spec.add_dependency 'picoruby-multicore'
  spec.add_dependency 'picoruby-stackchan-live'
  spec.summary = 'The task, the memory and the I2S output that the StackChan voice runs on'
end
