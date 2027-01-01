require "bundler/setup"
require "fileutils"
require "json"
require "rbconfig"
require "tempfile"
require "tmpdir"
require "yaml"
require_relative "tasks"
require_relative "one_at_a_time"

ROOT = File.expand_path("..", __dir__)

RIGOR_REPO     = "https://github.com/rigortype/rigor.git"
RIGOR_COMMIT   = "3e1953f852a05ec43cf743b80d040ae704d4c26e"
RBS_VERSION    = "4.2.0"
RIGOR_ROOT     = File.expand_path("vendor/rigor-tool", ROOT)
RIGOR_CMD      = [File.join(RIGOR_ROOT, "bin", "rigor")]
RIGOR_ENV      = { "GEM_HOME" => RIGOR_ROOT, "GEM_PATH" => RIGOR_ROOT }
RIGOR_SNAPSHOT = File.expand_path("rigor.baseline.json", ROOT)

def unbundled(&blk)
  defined?(Bundler) ? Bundler.with_unbundled_env(&blk) : blk.call
end

def rigor_relativize(path) = path.delete_prefix("#{ROOT}/")
def rigor_absolutize(path) = path.end_with?(".rb") ? File.join(ROOT, path) : path

def rigor_install(stamp, want)
  FileUtils.rm_rf(RIGOR_ROOT)
  gem = File.join(RbConfig::CONFIG["bindir"], "gem")
  Dir.mktmpdir do |dir|
    unbundled do
      sh "git", "init", "-q", dir
      sh "git", "-C", dir, "fetch", "-q", "--depth", "1", RIGOR_REPO, RIGOR_COMMIT
      sh "git", "-C", dir, "checkout", "-q", "--detach", "FETCH_HEAD"
      sh gem, "-C", dir, "build", "rigortype.gemspec", "-o", "rigortype.gem"
      sh RIGOR_ENV, gem, "install", "rbs", "-v", RBS_VERSION, "--no-document"
      sh RIGOR_ENV, gem, "install", File.join(dir, "rigortype.gem"), "--no-document"
    end
  end
  File.write(stamp, want)
end

task "rigor:setup" do
  stamp = File.join(RIGOR_ROOT, "stamp")
  want = [RIGOR_COMMIT, RBS_VERSION, RUBY_DESCRIPTION, RbConfig.ruby].join("\n")
  OneAtATime.hold { rigor_install(stamp, want) unless File.exist?(stamp) && File.read(stamp) == want }
end

task "rigor:assert_signatures" do
  config = YAML.load_file(File.expand_path(".rigor.dist.yml", ROOT))
  missing = (config["signature_paths"] || []).reject { |p| Dir.exist?(File.expand_path(p, ROOT)) }
  next if missing.empty?
  abort <<~MSG
    rigor: #{missing.size} signature_paths entr#{missing.size == 1 ? "y" : "ies"} resolve to nothing:
    #{missing.map { |p| "  #{p}" }.join("\n")}
    Those types would silently read Dynamic and the diff would still pass.
    Run `bin/picorake vendor:setup` to fetch the picoruby tree.
  MSG
end

def rigor_diff(*options)
  absolute = JSON.parse(File.read(RIGOR_SNAPSHOT))
  absolute["diagnostics"].each { |d| d["path"] = rigor_absolutize(d["path"]) }
  Tempfile.create(["rigor-baseline", ".json"]) do |f|
    f.write(JSON.generate(absolute))
    f.flush
    unbundled { sh RIGOR_ENV, *RIGOR_CMD, "diff", f.path, *options }
  end
end

def rigor_report(*options)
  json = unbundled { IO.popen(RIGOR_ENV, [*RIGOR_CMD, "check", "--format=json", *options], &:read) }
  abort "rigor check produced no JSON" if json.nil? || json.strip.empty?
  json
end

task "rigor:check", ["rigor:assert_signatures"] do
  rigor_diff
end

task "rigor:check_changed", ["rigor:assert_signatures"] do
  Tempfile.create(["rigor-current", ".json"]) do |f|
    f.write(rigor_report("--incremental"))
    f.flush
    rigor_diff "--current=#{f.path}"
  end
end

task "rigor:all" do
  unbundled { sh RIGOR_ENV, *RIGOR_CMD, "check" }
end

task "rigor:mcp" do
  out = $stdout.dup
  $stdout.reopen($stderr)
  invoke "rigor:setup"
  $stdout.reopen(out)
  unbundled { exec RIGOR_ENV, *RIGOR_CMD, "mcp" }
end

task "rigor:snapshot" do
  report = JSON.parse(rigor_report)
  report["diagnostics"].each { |d| d["path"] = rigor_relativize(d["path"]) }
  File.write(RIGOR_SNAPSHOT, JSON.pretty_generate(report) + "\n")
  puts "wrote #{RIGOR_SNAPSHOT} (#{report["diagnostics"].size} diagnostics)"
end

run_named_task(["rigor:"])
