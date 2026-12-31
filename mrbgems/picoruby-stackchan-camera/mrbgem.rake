MRuby::Gem::Specification.new('picoruby-stackchan-camera') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.add_dependency 'picoruby-stackchan_logic'
  spec.add_dependency 'picoruby-multicore'
  spec.add_dependency 'picoruby-stackchan-live'
  spec.summary = 'The StackChan camera task: thumbnails for motion, and JPEG photos'
end
