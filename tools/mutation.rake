REPO = ENV.fetch("REPO")
$LOAD_PATH << ENV.fetch("PRISM_LIB")
require "#{REPO}/lib/build_paths"
require "#{REPO}/test/picotest/suites"

SUITE_OF = { "stackchan-controller" => "pc", "stackchan-robot" => "device" }
SOURCES = { "stackchan-controller" => PicotestHarness::CONTROLLER_MRBLIB, "stackchan-robot" => PicotestHarness::ROBOT_MRBLIB,
            "drb-ble" => PicotestHarness::DRB_BLE_MRBLIB }
PicotestHarness::DEVICE_GEMS.each do |gem|
  SOURCES[File.basename(gem).delete_prefix("picoruby-")] = Dir["#{gem}/mrblib/*.rb"].sort
end

def methods_of(node, found = [])
  return found << node.body.location if node.is_a?(Prism::DefNode) && node.body
  node.compact_child_nodes.each { |child| methods_of(child, found) }
  found
end

def without_methods(source, methods)
  methods.sort_by { |body| -body.start_offset }.each do |body|
    source = source.byteslice(0, body.start_offset) + "(raise Exception, 'reached')" +
             source.byteslice(body.end_offset, source.bytesize - body.end_offset)
  end
  source
end

def tests_that_reach(path, source, methods, tests, **given)
  reached = []
  runner = Picotest::Runner.new(File.dirname(tests[0]), entries: tests, **given)
  runner.define_singleton_method(:mutation_check_unchanged) { |*| nil }
  runner.define_singleton_method(:mutation_verdict) do |job|
    reached << job[:entry] unless super(job) == :survived
    :survived
  end
  runner.define_singleton_method(:mutation_report) { |*| nil }
  runner.run_mutations(path, [{ line: 1, offset: 0, before: source, after: without_methods(source, methods) }], **LIMITS)
  reached = reached.uniq
  name = File.basename(path, ".rb")
  near = reached.select { |test| File.basename(test).include?(name) }
  near + (reached - near)
end

def run_source(path, tests, **given)
  source = File.read(path)
  methods = methods_of(Prism.parse(source).value)
  inside, outside = Picotest::Mutants.find(source).partition do |mutant|
    methods.any? { |body| body.start_offset <= mutant[:offset] && mutant[:offset] < body.end_offset }
  end
  reached = methods.empty? ? [] : tests_that_reach(path, source, methods, tests, **given)
  puts "#{File.basename(path)} is reached by #{reached.map { |test| File.basename(test) }.join(' ')}"
  [[inside, reached], [outside, tests]].each do |mutants, judges|
    next if mutants.empty?
    if judges.empty?
      mutants.each { |m| puts "Survived: #{path}:#{m[:line]}: #{m[:before]} -> #{m[:after]}" }
      yield({ survived: mutants })
    else
      yield Picotest::Runner.new(File.dirname(judges[0]), entries: judges, **given).run_mutations(path, mutants, **LIMITS)
    end
  end
end

LIMITS = { jobs: (ENV["JOBS"] || 4).to_i, timeout: (ENV["TIMEOUT"] || 10).to_f }

task :run do
  require "picotest"
  require "picotest-parallel"
  require "picotest-mutation"
  name = ENV["GEM"] || "si12t"
  abort "unknown GEM=#{name} (expected one of #{SOURCES.keys.join(' / ')})" unless SOURCES.key?(name)
  sources = SOURCES[name].select { |source| ENV["SOURCE"].nil? || source.include?(ENV["SOURCE"]) }
  abort "no source of #{name} matches SOURCE=#{ENV['SOURCE']}" if sources.empty?
  suite = PicotestHarness::SUITES[SUITE_OF[name] || name]
  ENV["RUBY"] = ENV["PICOTEST_VM"] || "#{REPO}/build/mutation/host-picotest/bin/picoruby"
  ENV["STACKCHAN_REPO_ROOT"] = REPO
  PicotestHarness.extract_robot_app(PicotestHarness::ROBOT_APP_RB, PicotestHarness::EXTRACTED_ROBOT_APP_RB)
  files = suite[:load_files].call
  suite[:cruby].call
  tests = Dir["#{suite[:dir]}/*_test.rb"].sort
  started = Time.now
  total = { detected: 0, timed_out: 0, survived: 0 }
  sources.each do |source|
    run_source(source, tests, load_files: files, tmpdir: ENV["TMPDIR"] || "/tmp") do |result|
      result.each { |verdict, mutants| total[verdict] += mutants.size }
    end
  end
  puts "#{name}: #{total.values.sum} mutants, detected #{total[:detected]}, timed out #{total[:timed_out]}, survived #{total[:survived]}, #{Time.now - started} s"
  abort "#{total[:survived]} mutants survived" if 0 < total[:survived]
end
