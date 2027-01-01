require "fileutils"
require "tmpdir"
require_relative "../../lib/build_paths"
require_relative "suites"

module PicotestHarness
  module_function

  def jobs(filter: nil, suite: nil)
    prepare
    (suite ? [suite] : SUITES.keys).flat_map do |name|
      of = SUITES.fetch(name) { abort "unknown SUITE=#{name} (expected one of #{SUITES.keys.join(' / ')})" }
      Dir[File.join(of[:dir], "*_test.rb")].sort.select { |f| filter.nil? || File.basename(f).include?(filter) }.map do |file|
        JobPool::Job.new("#{name} #{File.basename(file)}", -> { run_file(of, file) }, reads(of, file))
      end
    end
  end

  def reads(suite, file)
    [file, *suite[:load_files].call].map { |path| path == EXTRACTED_ROBOT_APP_RB ? ROBOT_APP_RB : path }
      .select { |path| path.start_with?("#{REPO_ROOT}/") }.map { |path| path.delete_prefix("#{REPO_ROOT}/") }
      .reject { |path| path.start_with?("vendor/") }
  end

  def prepare
    require File.join(PICORUBY_ROOT, "mrbgems", "picoruby-picotest", "mrblib", "picotest.rb")
    ENV["RUBY"] = ENV["PICOTEST_VM"] || PICORUBY_VM
    ENV["STACKCHAN_REPO_ROOT"] = REPO_ROOT
    extract_robot_app(ROBOT_APP_RB, EXTRACTED_ROBOT_APP_RB)
    at_exit { FileUtils.rm_f(EXTRACTED_ROBOT_APP_RB) }
  end

  def run_file(suite, file)
    suite[:cruby].call
    Dir.mktmpdir do |dir|
      ENV["TMPDIR"] = dir
      Picotest::Runner.new(suite[:dir], entries: [file], tmpdir: dir, load_files: suite[:load_files].call).run == 0
    end
  end
end
