MRuby::Gem::Specification.new('picoruby-moqt') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'Messages and objects of MOQT (draft-ietf-moq-transport-23) as bytes, whatever carries them'
  spec.export_include_paths << "#{dir}/include"
end
