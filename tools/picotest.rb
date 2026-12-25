require "bundler/setup"
require_relative "tasks"

ROOT = File.expand_path("..", __dir__)

task "picotest:run" do
  $LOAD_PATH.unshift File.expand_path("test", ROOT)
  require "picotest/harness"
  exit PicotestHarness.run(filter: ENV["FILTER"], suite: ENV["SUITE"])
end

run_named_task(["picotest:"])
