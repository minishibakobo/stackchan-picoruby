require "bundler/setup"
require "etc"
require "fileutils"
require "rbconfig"
require "tmpdir"
require_relative "../lib/c_mutants"

ROOT = File.expand_path("..", __dir__)
CAMERA = "mrbgems/picoruby-stackchan-camera"
FEELING = "mrbgems/picoruby-stackchan-feeling"
LOGIC = "mrbgems/picoruby-stackchan_logic"
COPIED = %w[lib mrbgems test-host tools aot].freeze
COMPILE_C = %W[cc -std=gnu11 -O1 -Wall -Wextra -Werror -Ibuild/feeling -Ibuild/test-host/logic/gen/include -I#{LOGIC}/include
               -Ibuild/aot/picoruby-multicore/include -c -o /dev/null].freeze
COMPILE_KERNEL = [RbConfig.ruby, "-Ilib", "-Itest-host", "-rlogic_library", "-e", "LogicLibrary.cc_args"].freeze
FIND_IN_RUBY = Dir[File.join(ROOT, "build/mutation/repos/host-mutation/picoruby-picotest-mutation/mrblib/picotest-mutation/mutants.rb")].first
SOURCES = {
  "stackchan-camera" => { "#{CAMERA}/src/stackchan_camera.c" => %w[compile camera] },
  "stackchan-feeling" => { "#{FEELING}/src/stackchan_feeling.c" => %w[compile feeling], "#{FEELING}/lib/bytes_header.rb" => %w[feeling] },
  "stackchan_logic" => {
    "#{LOGIC}/src/stackchan_desk.c" => %w[compile camera stream ear],
    "#{LOGIC}/kernel/adpcm.rb" => %w[kernel_adpcm compile stream],
    "#{LOGIC}/kernel/barge.rb" => %w[kernel_barge barge compile ear],
    "#{LOGIC}/kernel/camera.rb" => %w[kernel_camera compile camera],
    "#{LOGIC}/kernel/ear.rb" => %w[kernel_ear compile ear],
    "#{LOGIC}/kernel/stream.rb" => %w[kernel_stream compile stream],
    "#{LOGIC}/kernel/stackchan_logic.rb" => %w[compile camera stream ear],
  },
}.freeze

def mutants(path)
  source = File.read(File.join(ROOT, path), encoding: "UTF-8")
  return CMutants.find(source) if path.end_with?(".c")
  abort "run bin/picorake mutation:build first" unless FIND_IN_RUBY
  require FIND_IN_RUBY
  Picotest::Mutants.find(source)
end

class Tree
  def initialize(dir, timeout)
    @dir = dir
    @timeout = timeout
    @env = { "CCACHE_DIR" => File.join(File.dirname(dir), "ccache"), "CCACHE_BASEDIR" => dir, "CCACHE_NOHASHDIR" => "1" }
    COPIED.each { |name| FileUtils.cp_r(File.join(ROOT, name), dir) }
    FileUtils.mkdir_p(File.join(dir, "build"))
    FileUtils.ln_s(File.join(ROOT, "build/aot"), File.join(dir, "build/aot"))
    FileUtils.cp_r(File.join(ROOT, "build/test-host"), File.join(dir, "build/test-host"), preserve: true)
    require File.join(dir, FEELING, "lib/bytes_header")
    BytesHeader.write(File.join(dir, FEELING, "model/faces.pik"), "stackchan_feeling_model", File.join(dir, "build/feeling/stackchan_feeling_model.h"))
  end

  def check(path, steps)
    steps.each do |step|
      verdict = run(step == "compile" ? compile(path) : [RbConfig.ruby, "-Ilib", "-Itest-host", "test-host/#{step}_test.rb"])
      next if verdict == :passed
      return step == "compile" && verdict == :failed ? :refused : { failed: :detected, timed_out: :timed_out }.fetch(verdict)
    end
    :survived
  end

  def with(path, mutant)
    file = File.join(@dir, path)
    source = File.binread(file)
    changed = source.dup
    changed[mutant[:offset], mutant[:before].bytesize] = mutant[:after].b
    File.binwrite(file, changed)
    yield
  ensure
    File.binwrite(file, source)
  end

  private

  def compile(path) = path.end_with?(".c") ? [*COMPILE_C, path] : COMPILE_KERNEL

  def run(argv)
    pid = Process.spawn(@env, *argv, chdir: @dir, pgroup: true, in: File::NULL, %i[out err] => File.join(@dir, "said"))
    limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @timeout
    until (ended = Process.wait2(pid, Process::WNOHANG))
      if limit < Process.clock_gettime(Process::CLOCK_MONOTONIC)
        Process.kill(:KILL, -pid)
        Process.wait(pid)
        return :timed_out
      end
      sleep 0.02
    end
    ended.last.success? ? :passed : :failed
  end
end

name = ENV["GEM"] || "stackchan-camera"
of = SOURCES.fetch(name) { abort "unknown GEM=#{name} (expected one of #{SOURCES.keys.join(' / ')})" }
of = of.select { |path, _| ENV["SOURCE"].nil? || path.include?(ENV["SOURCE"]) }
abort "no source of #{name} matches SOURCE=#{ENV['SOURCE']}" if of.empty?
started = Time.now
total = Hash.new(0)
Dir.mktmpdir do |dir|
  trees = Array.new((ENV["JOBS"] || Etc.nprocessors).to_i) do |i|
    FileUtils.mkdir_p(File.join(dir, i.to_s))
    Tree.new(File.join(dir, i.to_s), (ENV["TIMEOUT"] || 120).to_f)
  end
  of.each do |path, steps|
    first = trees.first.check(path, steps)
    abort "#{path}: #{first} before any change" unless first == :survived
    queue = Queue.new
    found = mutants(path)
    found.each { |mutant| queue << mutant }
    queue.close
    verdicts = {}.compare_by_identity
    trees.map do |tree|
      Thread.new do
        while (mutant = queue.pop)
          verdicts[mutant] = tree.with(path, mutant) { tree.check(path, steps) }
        end
      end
    end.each(&:value)
    { timed_out: "Timed out", survived: "Survived" }.each do |verdict, title|
      found.each { |m| puts "#{title}: #{path}:#{m[:line]}: #{m[:before]} -> #{m[:after]}" if verdicts[m] == verdict }
    end
    verdicts.each_value { |verdict| total[verdict] += 1 }
    puts "#{path}: #{found.size} changes, #{verdicts.values.tally}"
    $stdout.flush
  end
end
compiled = total.values.sum - total[:refused]
puts "#{name}: #{compiled} mutants, detected #{total[:detected]}, timed out #{total[:timed_out]}, survived #{total[:survived]}, #{total[:refused]} more do not compile, #{(Time.now - started).round} s"
abort "#{total[:survived]} mutants survived" if total[:survived].positive?
