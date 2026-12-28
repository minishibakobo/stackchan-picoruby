require "bundler/setup"
require "digest"
require "open3"
require "rbconfig"
require "tempfile"
require_relative "tasks"

ROOT = File.expand_path("..", __dir__)
$LOAD_PATH.unshift File.join(ROOT, "test"), File.join(ROOT, "lib")
require "job_pool"
require "firmware_inputs"
require "test_inputs"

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

def rigor_job(task = "rigor:check")
  JobPool::Job.new("rigor", -> { system(RbConfig.ruby, File.join(ROOT, "tools", "rigor.rb"), task) })
end

def theorems_job
  JobPool::Job.new("theorems", -> { system(RbConfig.ruby, File.join(ROOT, "tools", "theorems.rb"), "theorems:check") })
end

def every_job(rigor: rigor_job) = [rigor, theorems_job, *host_jobs, *picotest_jobs]

def qemu_job
  JobPool::Job.new("qemu_check", -> { Bundler.with_unbundled_env { system(File.join(ROOT, "bin", "picorake"), "r2p2:qemu_check") } })
end

def outside
  require "picotest/harness"
  trees = [R2P2_ROOT, PICORUBY_ROOT].flat_map { |dir| [FirmwareInputs.git(dir, "rev-parse", "HEAD"), FirmwareInputs.git(dir, "diff", "HEAD", "--submodule=diff")] }
  made = [ENV["PICOTEST_VM"] || PicotestHarness::PICORUBY_VM, File.join(PICORUBY_ROOT, "build", "host", "bin", "picoruby"), PicotestHarness::SCSERVO_RB,
          File.join(ROOT, "build", "picorake", "stamp"), File.join(ROOT, "vendor", "rigor-tool", "stamp")]
  digests = made.map { |path| File.file?(path) ? Digest::SHA256.file(path).hexdigest : "none" }
  Digest::SHA256.hexdigest([trees, digests, RUBY_DESCRIPTION, Open3.capture2e("cc", "--version").first].inspect)
end

def inputs = @inputs ||= TestInputs.new(root: ROOT, jobs: [*every_job, qemu_job], outside: outside)

def report(jobs)
  started = JobPool.now
  results = JobPool.run(jobs)
  inputs.record(results.select(&:ok).map(&:name))
  results.group_by { |r| r.name.split.first }.each do |group, of_group|
    puts "#{group}: #{of_group.size} run, #{of_group.sum { |r| r.out.scan(TOTAL).flatten.compact.sum(&:to_i) }} checks"
  end
  results.sort_by { |r| -r.seconds }.each { |r| puts format("%6.1f s  %s", r.seconds, r.name) } if ENV["TIMES"]
  failed = results.reject(&:ok)
  failed.each { |r| puts "\n== FAILED #{r.name}", r.out }
  puts format("%s in %.1f s", failed.empty? ? "all pass" : "#{failed.size} failed: #{failed.map(&:name).join(', ')}", JobPool.now - started)
  failed.empty?
end

def run_all(jobs)
  abort "no test matches SUITE=#{ENV['SUITE']} FILTER=#{ENV['FILTER']}" if jobs.empty?
  inputs
  exit report(jobs)
end

def explain(choice, chosen, all)
  choice.changed.sort_by { |path, count| [-count, path] }.each do |path, count|
    puts "changed: #{path} (#{choice.unknown.include?(path) ? 'no check is known to read it, so every check runs' : "read by #{count}"})"
  end
  unproven = chosen.count { |job| choice.unproven.include?(job.name) }
  puts "#{unproven} have not passed here with these build trees and tools" if unproven.positive?
  puts "runs #{chosen.size} of #{all.size} checks"
end

task "test:all" do
  narrowed = ENV["SUITE"] || ENV["FILTER"]
  run_all(narrowed ? picotest_jobs : every_job)
end

task "test:changed" do
  abort "test:changed picks the checks itself; SUITE= and FILTER= belong to test" if ENV["SUITE"] || ENV["FILTER"]
  all = every_job(rigor: rigor_job("rigor:check_changed"))
  choice = inputs.choose
  chosen = all.select { |job| choice.runs.include?(job.name) }
  explain(choice, chosen, all)
  exit 1 unless chosen.empty? || report(chosen)
  next unless choice.runs.include?(qemu_job.name)
  next puts("not run: r2p2:qemu_check has not passed with what it reads now; QEMU=1 runs it here") unless ENV["QEMU"]
  exit 1 unless report([qemu_job])
end

task "test:one" do
  job = every_job.find { |one| one.name == ENV.fetch("JOB") } or abort "no check is named #{ENV['JOB']}"
  File.exist?(TestInputs::STARTS)
  exit job.body.call
end

task "test:inputs" do
  abort "test:inputs watches the checks with strace (Linux)" unless system("strace", "-V", out: File::NULL, err: File::NULL)
  audits = every_job.map do |job|
    JobPool::Job.new(job.name, lambda do
      Tempfile.create("trace") do |trace|
        ok = system({ "JOB" => job.name, "ASAN_OPTIONS" => "detect_leaks=0" }, "strace", "-f", "-qq", "-y", "-s", "4096", "-e", "trace=open,openat,execve,stat,lstat,newfstatat,statx,access,faccessat2", "-o", trace.path,
                    RbConfig.ruby, __FILE__, "test:one")
        undeclared = inputs.undeclared(job.name, trace.read.scrub)
        puts "reads what lib/test_inputs.rb does not say:", undeclared unless undeclared.empty?
        ok && undeclared.empty?
      end
    end)
  end
  inputs
  failed = JobPool.run(audits).reject(&:ok)
  failed.each { |r| puts "\n== FAILED #{r.name}", r.out }
  puts "#{audits.size - failed.size} of #{audits.size} checks read only what lib/test_inputs.rb says"
  exit failed.empty?
end

task "picotest:run" do
  run_all(picotest_jobs)
end

task "test:host" do
  run_all(host_jobs)
end

run_named_task(["picotest:", "test:"])
