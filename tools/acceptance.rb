require "bundler/setup"
require "json"
require "yaml"
require_relative "device"

ACCEPTANCE_LOCK = File.expand_path("acceptance/lock.yml", ROOT)
ACCEPTANCE_RESULTS = File.expand_path("acceptance/results", ROOT)

def acceptance_session(stamp)
  require_relative "../acceptance/runner"
  require_relative "../acceptance/ops"
  device_env = -> { { "ESPPORT" => resolve_espport, "STACKCHAN_USB_SERIAL" => EspPort.serial_from(ENV, ROOT) } }
  ops = Acceptance::Ops.new("/tmp/stackchan-picoruby-debug/acceptance/#{stamp}", device_env: device_env)
  Acceptance::Runner.new(lock: YAML.safe_load(File.read(ACCEPTANCE_LOCK)), root: ROOT, ops: ops, bundled: DEVICE_GEM_DIRS, stamp: stamp)
end

def write_acceptance_report(t)
  mkdir_p ACCEPTANCE_RESULTS
  base = File.join(ACCEPTANCE_RESULTS, t.report["stamp"])
  File.write("#{base}.json", JSON.pretty_generate(t.report))
  File.write("#{base}.md", t.markdown)
  puts "[acceptance] verdict: #{t.report['verdict']} -> #{base}.md"
end

def acceptance_report
  json = ENV["STAMP"] ? File.join(ACCEPTANCE_RESULTS, "#{ENV['STAMP']}.json") : Dir[File.join(ACCEPTANCE_RESULTS, "*.json")].max_by { |f| File.mtime(f) }
  abort "[acceptance] no report #{json || "under #{ACCEPTANCE_RESULTS}"}" unless json && File.exist?(json)
  t = acceptance_session(File.basename(json, ".json"))
  t.report.merge!(JSON.parse(File.read(json)))
  t
end

def acceptance_do(t)
  yield t
  write_acceptance_report(t)
rescue Acceptance::Stop => e
  abort "[acceptance] #{e.message}"
end

task "acceptance:deploy" do
  stamp = ENV["STAMP"] || Time.now.strftime("%Y%m%d-%H%M%S")
  t = File.exist?(File.join(ACCEPTANCE_RESULTS, "#{stamp}.json")) ? acceptance_report : acceptance_session(stamp)
  acceptance_do(t) { |r| r.deploy }
end

task "acceptance:app" do
  acceptance_do(acceptance_report) { |t| t.upload_app }
end

task "acceptance:check" do
  acceptance_do(acceptance_report) { |t| t.check(from: ENV["FROM"]) }
end

task "acceptance:darwin" do
  acceptance_do(acceptance_report) { |t| t.run_darwin }
end

task "acceptance:filters" do
  acceptance_do(acceptance_report) { |t| t.compare_filters }
end

task "acceptance:touch" do
  acceptance_do(acceptance_report) { |t| t.run_touch }
end

task "acceptance:answer" do
  acceptance_do(acceptance_report) { |t| t.answer }
end

run_named_task(["acceptance:"])
