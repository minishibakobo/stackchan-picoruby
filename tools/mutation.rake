require "#{ENV.fetch("REPO")}/lib/build_paths"

GEMS = %w[stackchan-led si12t ft6336 es7210 aw88298]

task :run do
  require "picotest"
  require "picotest-parallel"
  require "picotest-mutation"
  repo = ENV.fetch("REPO")
  name = ENV["GEM"] || "si12t"
  abort "unknown GEM=#{name} (expected one of #{GEMS.join(' / ')})" unless GEMS.include?(name)
  ENV["RUBY"] = "#{PICORUBY_ROOT}/build/host-picotest/bin/picoruby"
  $LOAD_PATH << ENV.fetch("PRISM_LIB")
  source = "#{repo}/mrbgems/picoruby-#{name}/mrblib/#{name}.rb"
  files = ["#{repo}/test/picotest/stubs.rb", *Dir["#{repo}/aot/kernels/*.rb"].sort, *Dir["#{repo}/test/fake_*.rb"].sort, source]
  files.each { |file| load file }
  tests = Picotest::Runner.new("#{repo}/mrbgems/picoruby-#{name}/test", load_files: files, tmpdir: ENV["TMPDIR"] || "/tmp")
  started = Time.now
  result = tests.run_mutations(source, Picotest::Mutants.find(File.read(source)), jobs: (ENV["JOBS"] || 4).to_i, timeout: (ENV["TIMEOUT"] || 10).to_f)
  puts "#{Time.now - started} s"
  abort "#{result[:survived].size} mutants survived" unless result[:survived].empty?
end
