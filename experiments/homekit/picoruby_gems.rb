MRuby::CrossBuild.new('esp32-picoruby') do |conf|
  conf.gem gemdir: File.expand_path('mrbgems/picoruby-homekit', __dir__)
end
