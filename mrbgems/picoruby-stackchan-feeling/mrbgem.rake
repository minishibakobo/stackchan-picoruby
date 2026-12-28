require_relative 'lib/bytes_header'

MRuby::Gem::Specification.new('picoruby-stackchan-feeling') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'Which of the six StackChan faces goes with a short Japanese sentence, from a small model in the program'

  model = "#{dir}/model/faces.pik"
  header = "#{build_dir}/include/stackchan_feeling_model.h"
  file header => [model, "#{dir}/lib/bytes_header.rb"] do |t|
    BytesHeader.write(model, 'stackchan_feeling_model', t.name)
  end
  Rake::Task[header].invoke
  spec.cc.include_paths << "#{build_dir}/include"
end
