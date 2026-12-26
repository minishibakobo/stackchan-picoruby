require "bundler/setup"
require_relative "tasks"

ROOT = File.expand_path("..", __dir__)

def load_face_context
  $LOAD_PATH.unshift(File.expand_path('lib', ROOT))
  $LOAD_PATH.unshift(File.expand_path('test', ROOT))
  load File.expand_path('test/picotest/stubs.rb', ROOT)
  Dir[File.expand_path('mrbgems/picoruby-stackchan-robot/mrblib/**/*.rb', ROOT)].sort.reject { |f| File.basename(f) == 'peripheral.rb' }.each { |f| load f }
  require 'fake_display'
  require 'face_golden_hash'
end

def write_face_golden(name, face)
  out = File.expand_path("spec/golden/face_#{name}.dump", ROOT)
  File.write(out, FaceGoldenHash.compute_dump(face))
  puts "[face:register_golden] wrote #{out}"
end

task "face:register_golden" do
  name = ENV.fetch('FACE') { abort 'FACE=<name> required' }
  load_face_context
  face = FaceGoldenHash::FACE_CASES.fetch(name.to_sym) do
    abort "unknown FACE=#{name}; one of: #{FaceGoldenHash::FACE_CASES.keys.join(' / ')}"
  end
  write_face_golden(name, face)
end

task "face:register_all_goldens" do
  load_face_context
  FaceGoldenHash::FACE_CASES.each { |name, face| write_face_golden(name, face) }
end

run_named_task(["face:"])
