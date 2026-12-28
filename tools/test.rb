require "bundler/setup"
require "rbconfig"
require_relative "tasks"

ROOT = File.expand_path("..", __dir__)
$LOAD_PATH.unshift File.join(ROOT, "test"), File.join(ROOT, "lib")
require "job_pool"

TOTAL = /Total: success: (\d+)|^\d+ tests, (\d+) assertions|^(\d+) cases agree/

def picotest_jobs
  require "picotest/harness"
  PicotestHarness.jobs(filter: ENV["FILTER"], suite: ENV["SUITE"])
end

def host_jobs
  Dir[File.join(ROOT, "test-host", "*_test.rb")].sort_by { |file| -File.size(file) }.map do |file|
    JobPool::Job.new("host #{File.basename(file)}", -> { system(RbConfig.ruby, "-Ilib", "-Itest-host", file, chdir: ROOT) })
  end
end

def rigor_job
  JobPool::Job.new("rigor", -> { system(RbConfig.ruby, File.join(ROOT, "tools", "rigor.rb"), "rigor:check") })
end

def theorems_job
  JobPool::Job.new("theorems", -> { system(RbConfig.ruby, File.join(ROOT, "tools", "theorems.rb"), "theorems:check") })
end

def run_all(jobs)
  abort "no test matches SUITE=#{ENV['SUITE']} FILTER=#{ENV['FILTER']}" if jobs.empty?
  started = JobPool.now
  results = JobPool.run(jobs)
  results.group_by { |r| r.name.split.first }.each do |group, of_group|
    puts "#{group}: #{of_group.size} run, #{of_group.sum { |r| r.out.scan(TOTAL).flatten.compact.sum(&:to_i) }} checks"
  end
  failed = results.reject(&:ok)
  failed.each { |r| puts "\n== FAILED #{r.name}", r.out }
  puts format("%s in %.1f s", failed.empty? ? "all pass" : "#{failed.size} failed: #{failed.map(&:name).join(', ')}", JobPool.now - started)
  exit failed.empty?
end

task "test:all" do
  narrowed = ENV["SUITE"] || ENV["FILTER"]
  run_all(narrowed ? picotest_jobs : [rigor_job, theorems_job, *host_jobs, *picotest_jobs])
end

task "picotest:run" do
  run_all(picotest_jobs)
end

task "test:host" do
  run_all(host_jobs)
end

run_named_task(["picotest:", "test:"])
