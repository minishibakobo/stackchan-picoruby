require "bundler/setup"
require "json"
require "tempfile"
require "yaml"
require_relative "tasks"

ROOT = File.expand_path("..", __dir__)

# Rigor is a standalone CLI, not a bundled gem: in the Gemfile it would constrain
# the prism this repo pins to the version picoruby vendors. It gets its own gemset
# under the gitignored vendor/ tree instead.
RIGOR_VERSION  = ENV["RIGOR_VERSION"] || "0.5.1"
RBS_VERSION    = "4.2.0"
RIGOR_ROOT     = File.expand_path("vendor/rigor-tool", ROOT)
RIGOR_CMD      = [File.join(RIGOR_ROOT, "bin", "rigor"), "_#{RIGOR_VERSION}_"]
RIGOR_ENV      = { "GEM_HOME" => RIGOR_ROOT, "GEM_PATH" => RIGOR_ROOT }
RIGOR_SNAPSHOT = File.expand_path("rigor.baseline.json", ROOT)

# rigor runs on its own gemset, so it must not inherit this script's bundler
# environment: BUNDLE_GEMFILE and RUBYOPT=-rbundler/setup survive into the child
# and make it resolve the project's Gemfile against RIGOR_ROOT, which has none of
# those gems. Under `bundle exec` that aborts with Bundler::GemNotFound.
def unbundled(&blk)
  defined?(Bundler) ? Bundler.with_unbundled_env(&blk) : blk.call
end

# rigor reports source diagnostics with an absolute path while config-level
# ones (`.rigor.dist.yml`) stay relative, so only a Ruby file is made absolute.
def rigor_relativize(path) = path.delete_prefix("#{ROOT}/")
def rigor_absolutize(path) = path.end_with?(".rb") ? File.join(ROOT, path) : path

task "rigor:setup" do
  specs = File.join(RIGOR_ROOT, "specifications")
  { "rbs" => RBS_VERSION, "rigortype" => RIGOR_VERSION }.each do |name, version|
    next if File.exist?(File.join(specs, "#{name}-#{version}.gemspec"))
    unbundled { sh RIGOR_ENV, "gem", "install", name, "-v", version, "--no-document" }
  end
  Dir[File.join(specs, "rbs-*.gemspec")].each do |spec|
    version = File.basename(spec, ".gemspec").delete_prefix("rbs-")
    unbundled { sh RIGOR_ENV, "gem", "uninstall", "rbs", "-v", version, "-x", "-I" } unless version == RBS_VERSION
  end
end

# `rigor diff` prints only the diff, so the config warnings `rigor check` emits
# — including a signature_paths entry that resolves to nothing — never reach
# the gate. Without them a checkout that skipped `bin/picorake vendor:setup` analyses
# every picoruby type as Dynamic and still reports 0 new.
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

task "rigor:check", ["rigor:assert_signatures"] do
  # The committed snapshot holds repo-relative paths so it survives a different
  # checkout; `rigor diff` matches on the raw path string against a live run's
  # absolute ones, so it is fed an absolutized copy.
  absolute = JSON.parse(File.read(RIGOR_SNAPSHOT))
  absolute["diagnostics"].each { |d| d["path"] = rigor_absolutize(d["path"]) }
  Tempfile.create(["rigor-baseline", ".json"]) do |f|
    f.write(JSON.generate(absolute))
    f.flush
    unbundled { sh RIGOR_ENV, *RIGOR_CMD, "diff", f.path }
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
  json = unbundled { IO.popen(RIGOR_ENV, [*RIGOR_CMD, "check", "--format=json"], &:read) }
  abort "rigor check produced no JSON" if json.nil? || json.strip.empty?
  report = JSON.parse(json)
  report["diagnostics"].each { |d| d["path"] = rigor_relativize(d["path"]) }
  File.write(RIGOR_SNAPSHOT, JSON.pretty_generate(report) + "\n")
  puts "wrote #{RIGOR_SNAPSHOT} (#{report["diagnostics"].size} diagnostics)"
end

run_named_task(["rigor:"])
