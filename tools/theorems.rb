require "open3"
require "rbconfig"
require_relative "tasks"

THEOREMS = File.expand_path("../theorems", __dir__)
LEAN = File.read(File.join(THEOREMS, "lean-toolchain"))[/v([\d.]+)/, 1]

def lean_bin
  [ENV["LEAN_BIN"], *ENV["PATH"].split(":"), File.expand_path("~/.elan/bin")].compact.find { |dir| File.executable?(File.join(dir, "lake")) } or
    abort "no Lean: install elan (https://github.com/leanprover/elan), or set LEAN_BIN to the bin directory of Lean #{LEAN}"
end

task "theorems:check" do
  ENV["PATH"] = "#{lean_bin}:#{ENV['PATH']}"
  Dir.chdir(THEOREMS) do
    version, = Open3.capture2("lean", "--version")
    abort "theorems/ is written for Lean #{LEAN}, got #{version}" unless version.include?("version #{LEAN}")
    sh "lake", "build"
    cases, status = Open3.capture2(RbConfig.ruby, "-W0", "cases.rb")
    abort "theorems/cases.rb failed" unless status.success?
    out, status = Open3.capture2(File.join(".lake", "build", "bin", "conform"), stdin_data: cases)
    puts out
    abort "a model in theorems/ is not what the code does" unless status.success?
  end
end

run_named_task(["theorems:"])
