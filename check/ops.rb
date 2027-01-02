require "fileutils"
require "open3"
require "bundler"
require_relative "../lib/device_lock"
require_relative "stop"

module DeviceCheck
  class Ops
    DEVICE_TASKS = %w[r2p2:build_flash r2p2:upload_appmrb r2p2:flash_identity r2p2:reset_and_capture r2p2:reset].freeze

    ANSWERS = { "y" => "y=良い", "n" => "n=だめ", "r" => "r=やり直す" }.freeze

    def initialize(log_dir, device_env: -> { {} })
      @log_dir = log_dir
      @device_env = device_env
      @n = 0
      FileUtils.mkdir_p(log_dir)
    end

    def exist?(path) = File.exist?(path) || File.symlink?(path)
    def read(path) = File.exist?(path) ? File.binread(path) : nil

    def write(path, bytes) = File.binwrite(path, bytes)

    def git(dir, *args)
      out, status = Open3.capture2e("git", "-C", dir, *args)
      [status.success?, out, 0]
    end

    def pinned_tree(root, name, dir, *stale)
      out, status = Open3.capture2e(File.join(root, "tools", "pinned_tree.sh"), name, dir, *stale)
      [status.success?, out, 0]
    end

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
      puts "[check] (#{dir}) bin/picorake #{tasks.join(' ')}  -> #{log}"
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
              line = "[check] stopped after #{limit} s\n"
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
      puts "[check] #{envs}stackchan #{args.join(' ')} -> rc=#{status.exitstatus} #{format('%.3f', t)}s"
      [status.success?, out.force_encoding(Encoding::UTF_8), t, status.exitstatus]
    end

    def mac_says(text)
      out, status = Open3.capture2e("say", "-v", "Kyoko", text)
      puts "[check] say #{text} -> rc=#{status.exitstatus}"
      [status.success?, out]
    rescue Errno::ENOENT => e
      [false, e.message]
    end

    def meanwhile(work)
      other = Thread.new(&work)
      other.report_on_exception = false
      done = yield
      other.value
      done
    ensure
      other&.join
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    def sleep(seconds) = Kernel.sleep(seconds)
    def notice(text) = puts("[check] >>> #{text}")
    def tty? = $stdin.tty?

    def wait(text)
      print "[check] #{text}Enter "
      line
    end

    def prompt(question, answers)
      loop do
        print "[check] #{question} [#{answers.map { |a| ANSWERS.fetch(a) }.join('/')}] "
        said = line.downcase
        return said if answers.include?(said)
      end
    end

    def ask(question)
      print "[check] #{question}: "
      line
    end

    def line
      said = $stdin.gets or raise Stop, "端末が閉じたので、返事を聞けない"
      said.strip
    end
  end
end
