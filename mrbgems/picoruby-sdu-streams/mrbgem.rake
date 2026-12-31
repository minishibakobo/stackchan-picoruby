MRuby::Gem::Specification.new('picoruby-sdu-streams') do |spec|
  spec.license = 'MIT'
  spec.author  = 'bash0C7'
  spec.summary = 'Streams and datagrams, numbered as in QUIC, over one ordered channel of packets such as BLE L2CAP'
  spec.export_include_paths << "#{dir}/include"
end
