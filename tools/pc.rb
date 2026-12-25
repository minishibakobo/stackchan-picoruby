require "bundler/setup" if File.exist?(File.expand_path("../Gemfile", __dir__))
require_relative "tasks"
require_relative "../lib/build_paths"

ROOT = File.expand_path("..", __dir__)

def pc_lifecycle
  require_relative "../lib/pc_lifecycle"
  PcLifecycle.new(
    { root:         ROOT,
      vm_app:       PC_APP,
      port:         (ENV["STACKCHAN_PORT"] || ENV["PORT"] || "8787").to_i,
      sidecar_port: (ENV["STACKCHAN_SIDECAR_PORT"] || ENV["SIDECAR_PORT"] || "8788").to_i,
      prefix:       ENV["PREFIX"] || "StackChan",
      ble_fake:     ENV["BLE_FAKE"] == "1",
      allow_busy:   ENV["ALLOW_BUSY"] == "1",
      stub:         ENV["STUB"] == "1",
      logdir:       ENV["STACKCHAN_LOGDIR"] || "/tmp/stackchan-pico",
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

run_named_task(["pc:"])
