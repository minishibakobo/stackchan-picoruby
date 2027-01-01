require "bundler/setup"
require_relative "tasks"
require_relative "../lib/release_sync"

ROOT = File.expand_path("..", __dir__)

task "release:check" do
  version = ENV["VERSION"] or abort "VERSION=は人間が決めた番号。人間が言うまで流さない"
  found = ReleaseSync.new(root: ROOT, version: version).findings
  found.each { |f| puts "#{f.ok ? '合っている' : 'ずれている'} | #{f.name} | #{f.detail}" }
  behind = found.reject(&:ok)
  abort "[release:check] #{version}の準備はできていない（#{behind.size}件）" if behind.any?
  puts "[release:check] #{version}の準備ができている。tagとreleaseは人間が打つ"
end

run_named_task(["release:"])
