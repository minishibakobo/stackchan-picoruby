require "bundler/setup"
require "json"
require "yaml"
require_relative "device"
require_relative "../check/sheet"

CHECK_LOCK = File.expand_path("check/lock.yml", ROOT)
CHECK_RESULTS = File.expand_path("check/results", ROOT)

def check_reports = Dir[File.join(CHECK_RESULTS, "*.json")].sort.reverse.map { |file| JSON.parse(File.read(file)) }

def check_sheet
  base = ENV["BASE"]
  why = "BASE=の指定"
  unless base
    passed = check_reports.find { |report| report["verdict"] == "pass" && commit_here?(report["root"]) }
    abort "[check] 合格した記録のcommitがこのcloneに無い。BASE=<commit>で比べる元を指定する" unless passed
    base = passed["root"]
    why = "最後に実機で合格したcommit、#{passed['stamp']}"
  end
  changes = DeviceCheck::Changes.new(ROOT, base, ENV["COMMIT"], why)
  DeviceCheck::Sheet.new(DeviceCheck.definition, changes.paths, base: changes.base, head: changes.head, why: changes.why)
end

def commit_here?(sha) = system("git", "-C", ROOT, "cat-file", "-e", "#{sha}^{commit}", err: File::NULL)

def check_session(stamp, sheet: nil)
  require_relative "../check/runner"
  require_relative "../check/ops"
  if sheet && !ENV["BASE"]
    ENV["BASE"] = sheet["base"]
    ENV["COMMIT"] ||= sheet["head"]
  end
  device_env = -> { { "ESPPORT" => resolve_espport, "STACKCHAN_USB_SERIAL" => EspPort.serial_from(ENV, ROOT) } }
  runner = nil
  ops = DeviceCheck::Ops.new("/tmp/stackchan-picoruby-debug/check/#{stamp}", device_env: device_env)
  runner = DeviceCheck::Runner.new(lock: YAML.safe_load_file(CHECK_LOCK), root: ROOT, ops: ops, bundled: DEVICE_GEM_DIRS, stamp: stamp, sheet: check_sheet,
                                   earlier: check_reports.select { |report| report["stamp"] < stamp }, keep: -> { write_check_report(runner) })
end

def write_check_report(runner)
  mkdir_p CHECK_RESULTS unless Dir.exist?(CHECK_RESULTS)
  base = File.join(CHECK_RESULTS, runner.report["stamp"])
  File.write("#{base}.json", JSON.pretty_generate(runner.report))
  File.write("#{base}.md", runner.markdown)
end

def check_report
  json = ENV["STAMP"] ? File.join(CHECK_RESULTS, "#{ENV['STAMP']}.json") : Dir[File.join(CHECK_RESULTS, "*.json")].max
  abort "[check] no report #{json || "under #{CHECK_RESULTS}"}" unless json && File.exist?(json)
  before = JSON.parse(File.read(json))
  abort "[check] #{json}は前の形の記録なので、続きから流せない。check:deployで新しい記録を作る" unless before.key?("waived")
  check_session(before["stamp"], sheet: before["sheet"]).tap { |runner| runner.report.merge!(before) }
end

def check_do(runner)
  yield runner
  write_check_report(runner)
  puts "[check] verdict: #{runner.report['verdict']} -> #{File.join(CHECK_RESULTS, runner.report['stamp'])}.md"
rescue DeviceCheck::Stop => e
  abort "[check] #{e.message}"
end

task "check:sheet" do
  puts check_sheet.markdown
end

task "check:deploy" do
  stamp = ENV["STAMP"] || Time.now.strftime("%Y%m%d-%H%M%S")
  runner = File.exist?(File.join(CHECK_RESULTS, "#{stamp}.json")) ? check_report : check_session(stamp)
  check_do(runner) { |r| r.deploy }
end

task "check:app" do
  check_do(check_report) { |r| r.upload_app }
end

task "check:auto" do
  check_do(check_report) { |r| r.run_auto(only: ENV["ONLY"]) }
end

task "check:iphone" do
  check_do(check_report) { |r| r.run_iphone }
end

task "check:waive" do
  check_do(check_report) { |r| r.waive(ENV["ITEM"].to_s, ENV["REASON"]) }
end

task "check:human" do
  check_do(check_report) { |r| r.run_human(only: ENV["ONLY"]) }
end

task "check:filters" do
  check_do(check_report) { |r| r.compare_filters }
end

run_named_task(["check:"])
