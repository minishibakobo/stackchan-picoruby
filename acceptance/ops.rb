# What Acceptance::Runner (acceptance/runner.rb) does to the machine: git, bin/picorake in the
# checkout, the stackchan CLI, the operator's y/n.
require "fileutils"
require "open3"
require "bundler"
require_relative "../lib/device_lock"

module Acceptance
  class Ops
    DEVICE_TASKS = %w[r2p2:build_flash r2p2:upload_appmrb r2p2:flash_identity r2p2:reset_and_capture r2p2:reset].freeze

    def initialize(log_dir, device_env: -> { {} })
      @log_dir = log_dir
      @device_env = device_env
      @n = 0
      FileUtils.mkdir_p(log_dir)
    end

    def exist?(path) = File.exist?(path) || File.symlink?(path)
    def read(path) = File.exist?(path) ? File.binread(path) : nil

    def write(path, bytes) = File.binwrite(path, bytes)

    def speak_later(text, seconds)
      Process.detach(Process.spawn("sh", "-c", 'sleep "$1"; exec say "$2"', "sh", seconds.to_s, text))
    end

    def git(dir, *args)
      out, status = Open3.capture2e("git", "-C", dir, *args)
      [status.success?, out, 0]
    end

    # Streams to the terminal and to one log per call; the caller gets the output
    # and the command's own exit status (no pipe in between).
    def rake(dir, *tasks, env: {}, limit: nil)
      return run_rake(dir, *tasks, env: env, limit: limit) unless DEVICE_TASKS.include?(tasks.first)
      DeviceLock.synchronize("esp32") do
        key = DeviceLock.env_key("esp32")
        run_rake(dir, *tasks, env: @device_env.call.merge(key => ENV[key]).merge(env), limit: limit)
      end
    end

    def run_rake(dir, *tasks, env: {}, limit: nil)
      @n += 1
      log = File.join(@log_dir, format("%02d-%s.log", @n, tasks.first.tr(":", "_")))
      cmd = [File.join(dir, "bin", "picorake"), *tasks]
      puts "[acceptance] (#{dir}) bin/picorake #{tasks.join(' ')}  -> #{log}"
      out = +""
      stopped = false
      ok = Bundler.with_unbundled_env do
        opts = { chdir: dir, err: [:child, :out] }
        opts[:pgroup] = true if limit
        IO.popen(env, cmd, **opts) do |io|
          watcher = limit && Thread.new do
            Kernel.sleep(limit)
            stopped = true
            Process.kill("TERM", -io.pid)
          rescue Errno::ESRCH
            nil
          end
          File.open(log, "w") do |f|
            io.each_line { |l| print l; f.write(l); out << l }
            if stopped
              line = "[acceptance] stopped after #{limit} s\n"
              print line
              f.write(line)
              out << line
            end
          end
          watcher&.kill
          watcher&.join
        end
        $?.success? == true && !stopped
      end
      [ok, out, 0]
    end

    def cli(root, *args, env: {}, stdin: nil)
      cli = File.join(root, "pc", "stackchan-pico", "bin", "stackchan")
      t0 = now
      out, status = Bundler.with_unbundled_env { Open3.capture2e(env, cli, *args, stdin_data: stdin.to_s) }
      t = now - t0
      envs = env.map { |k, v| "#{k}=#{v} " }.join
      puts "[acceptance] #{envs}stackchan #{args.join(' ')} -> rc=#{status.exitstatus} #{format('%.3f', t)}s"
      [status.success?, out.force_encoding(Encoding::UTF_8), t, status.exitstatus]
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def sleep(seconds) = Kernel.sleep(seconds)
    def notice(text) = puts("[acceptance] >>> #{text}")
    def tty? = $stdin.tty?

    def prompt(question)
      return nil unless $stdin.tty?
      loop do
        print "[acceptance] #{question} [y/n] "
        a = $stdin.gets.to_s.strip.downcase
        return a if %w[y n].include?(a)
      end
    end
  end
end
