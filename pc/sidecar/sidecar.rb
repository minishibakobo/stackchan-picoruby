root   = ARGV[0] || "."
port   = (ARGV[1] || "8788").to_i
logdir = ARGV[2] || "/tmp"
stub   = ENV["STACKCHAN_SIDECAR_STUB"] == "1"
require "drb"
load "#{root}/mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/mind.rb"
load "#{root}/mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm.rb"
load "#{root}/mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/hearing.rb"
load "#{root}/pc/sidecar/service.rb"

service = if stub
            StackchanSidecar::StubService.new
          else
            StackchanSidecar::Service.new(
              mind: StackChan::Controller::Mind.new(timeout_ms: 60_000),
              ears: StackchanSidecar::Ears.new(logdir, port, command: "#{root}/build/pc/transcribe")
            )
          end
DRb.start_service("druby://127.0.0.1:#{port}", service)
puts "[sidecar] #{stub ? 'STUB' : 'REAL'} listening on druby://127.0.0.1:#{port}"
DRb.thread.join
