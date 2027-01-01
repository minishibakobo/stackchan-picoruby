require "bundler/setup"
require_relative "tasks"
require_relative "../lib/build_paths"

ROOT = File.expand_path("..", __dir__)

def pc_port = (ENV["STACKCHAN_PORT"] || ENV["PORT"] || "8787").to_i
def pc_logdir = ENV["STACKCHAN_LOGDIR"] || "/tmp/stackchan-pico"

def pc_lifecycle
  require_relative "../lib/pc_lifecycle"
  PcLifecycle.new(
    { root:         ROOT,
      vm_app:       PC_APP,
      port:         pc_port,
      prefix:       ENV["PREFIX"] || "StackChan",
      ble_fake:     ENV["BLE_FAKE"] == "1",
      allow_busy:   ENV["ALLOW_BUSY"] == "1",
      logdir:       pc_logdir,
      ns:           ENV["NS"] },
    dir: File.expand_path("~/Library/LaunchAgents"),
  )
end

task "pc:up" do
  status = pc_lifecycle.up
  puts "[pc:up] backends running — #{status.inspect}"
rescue PcLifecycle::Error => e
  abort "[pc:up] #{e.message}"
end

task "pc:down" do
  pc_lifecycle.down
  puts "[pc:down] backends stopped"
end

task "pc:mcp" do
  require_relative "../lib/robot_mcp"
  require_relative "../lib/version"
  RobotMcp.serve(port: pc_port, logdir: pc_logdir, version: StackchanVersion.read(ROOT))
end

run_named_task(["pc:"])
