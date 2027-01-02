require 'test/unit'
require 'yaml'
require 'json'
require 'fileutils'
require 'tmpdir'
require_relative '../check/runner'
require_relative '../check/ops'

class CheckRunnerTest < Test::Unit::TestCase
  ROOT = "/repo"
  LOCK = YAML.safe_load(<<~YAML)
    picoruby: 9c4636a48c4b712f6f0e55bb8dfe90aac1bdddba
    firmware:
      R2P2-ESP32: 97166052a334fcc959bcdf6fe7da4c35792f80a6
      repos:
        picoruby-ili9342: 6adc482994ce420c491c442bd0a3c2c8834a6296
        picoruby-py32-io-expander: 8f8b3d3d9aab03ca4dac2b78004b36a0459366c9
        picoruby-scservo: 36281109f3051b510634c6ae3f3d521d197e9064
      aot:
        spinel-mrbgem: a5449a394c6d6ef31afebdbabd56be563208a83e
        spinel: 4a28d45f01fef4605eedca6d7008771d51306e07
      app: apps/robot/app.rb
      boot_markers:
        - "[application] boot"
        - "[boot] step:led-init-ok"
        - "[application] BLE peripheral starting"
    darwin:
      R2P2-darwin: 08986d975576b3c836d54d0801ec32ebc0ee5a90
      repos:
        picoruby-foundation-model: 6f09a8e2c0b1d3a4f5e6d7c8b9a0f1e2d3c4b5a6
  YAML
  FW = LOCK["firmware"]
  ROOT_SHA = "a" * 40
  BUNDLED = %w[mrbgems/picoruby-stackchan-robot mrbgems/picoruby-drb-ble].freeze

  class FakeOps
    attr_reader :limits, :calls, :heads, :dirty, :files, :robot, :exists, :trees
    attr_accessor :edited, :mute, :chat, :app_alone_out, :boot_log, :cli_out, :answers, :on_rake, :fail_rake, :tty, :on_now, :app_out, :rake_out

    def initialize
      @calls = []
      @limits = []
      @heads = {}
      @dirty = {}
      @trees = {}
      @exists = {}
      @answers = []
      @cli_out = {}
      @boot_log = {}
      @on_rake = {}
      @fail_rake = {}
      @app_out = {}
      @rake_out = {}
      @files = {}
      @tty = true
      @clock = 0.0
      @robot = { holder: :a, a_link: "held", connects: 1 }
    end

    def exist?(path) = @exists[path] || @heads.key?(path)

    def read(path) = @boot_log[path] || @files[path]

    def write(path, bytes) = @files[path] = bytes

    def tty? = @tty

    def sleep(seconds)
      @calls << [:sleep, seconds]
      @clock += seconds
      return if seconds < 25
      @robot[:a_link] = "released" if @robot[:a_link] == "held"
      @robot[:holder] = nil
    end

    def notice(text) = @calls << [:notice, text]

    def now
      @calls << [:now]
      @clock += @on_now.call(@calls).to_f if @on_now
      @clock
    end

    def status_line
      r = @robot
      "link=#{r[:a_link]} connects=#{r[:connects]} releases=0 last_connect_ms=1200 hold_ms=10000 version=1.2.3 robot_version=1.2.3 robot_commit=#{@app || "aaaaaaa"} ble_connected=#{r[:a_link] == 'held'} last_action=talk\n"
    end

    def git(dir, *args)
      @calls << [:git, dir, *args]
      case args
      in ["rev-parse", "HEAD"] then @heads[dir] ? [true, "#{@heads[dir]}\n", 0] : [false, "not a repo", 0]
      in ["rev-parse", /\A(\w+):(.+)\z/]
        commit = $1 == "HEAD" ? @heads[dir] : $1
        [true, "#{@trees.fetch([commit, $2], "tree of #{$2}")}\n", 0]
      in ["status", "--porcelain", "--untracked-files=no", "--", *paths]
        [true, @dirty[dir].to_s.lines.select { |l| paths.any? { |p| l[3..].start_with?(p) } }.join, 0]
      in ["checkout", *, "--detach", sha] then (@heads[dir] = sha; [true, "", 0])
      in ["init", "--quiet", path] then (@heads[path] = nil; @exists[path] = true; [true, "", 0])
      in ["status", "--porcelain", "--untracked-files=no"] then [true, @dirty[dir].to_s, 0]
      else [true, "", 0]
      end
    end

    def pinned_tree(root, name, dir, *stale)
      @calls << [:pinned_tree, root, name, dir, *stale]
      return [false, "#{dir} has edits", 0] if @edited == dir
      @heads[dir] = { "picoruby" => LOCK["picoruby"], "R2P2-ESP32" => FW["R2P2-ESP32"] }.fetch(name)
      [true, "", 0]
    end

    def rake(dir, *tasks, env: {}, limit: nil)
      @calls << [:rake, dir, *tasks, env]
      @limits << [tasks.first, limit]
      @app = @heads[dir][0, 7] if tasks.first == "r2p2:upload_appmrb"
      hook = @on_rake[tasks.first]
      hook.call(dir, env) if hook
      failing = @fail_rake[tasks.first]
      failing = failing.call if failing.respond_to?(:call)
      return [false, "boom", 0] if failing
      return [true, app_run(tasks.first, env), 0] if tasks.first.end_with?(":device:run")
      mac_rake(tasks.first, env)
      out = @rake_out[tasks.first]
      [true, out ? out.call : "done", 0]
    end

    APP_BUSY = "busy: robot is held by another controller or unreachable"

    def app_run(task, env)
      platform = task.split(":").first
      @clock += 9.5
      lines = env["APP_LAUNCH_ARGS"][/\A-StackchanBatch "(.*)"\z/, 1].split(";")
      custom = @app_out[platform]
      return custom.call(lines) if custom && (lines.first != "feeling" || @app_alone_out)
      own = false
      out = lines.map do |line|
        case line
        when "connect" then app_take(platform) ? "Connected; dRuby pair bound" : APP_BUSY
        when "joy" then app_take(platform) ? "OK face=joy" : APP_BUSY
        when /\Atell ./ then "OK tell"
        when "feeling" then "OK feeling=#{(own = !own) ? 'own' : 'apple'}"
        when "status" then "link=released connects=0"
        when "look" then "reply=だれかおるね"
        when /\Achat ./ then "reply=#{@chat || 'こんにちは'}"
        when "selftest" then "OK selftest detail=\"<YL_actual:50,PU_actual:29>\\n\""
        end
      end
      @robot[:holder] = nil if @robot[:holder] == platform.to_sym
      (out.map { |l| "[batch] #{l}\n" } << "[batch] end\n").join
    end

    def app_take(platform)
      return false if @robot[:holder] && @robot[:holder] != platform.to_sym
      @robot[:holder] = platform.to_sym
      true
    end

    def mac_rake(task, env)
      case [task, env["NS"]]
      in ["pc:up", nil] then @robot.merge!(holder: :a, a_link: "held", connects: 1)
      in ["pc:down", nil] then (@robot[:holder] = nil if @robot[:holder] == :a; @robot[:a_link] = "down")
      else nil
      end
    end

    def cli(root, *args, env: {}, stdin: nil)
      @calls << [:cli, root, args, env, stdin]
      key = args.first == "remote" ? "remote #{args[1]}" : args.first
      out = @cli_out.fetch(key) { mac_cli(key, args) }
      out = out.call(args, env) if out.respond_to?(:call)
      code, text = out.is_a?(Array) ? out : [0, out]
      t = 0.1 + @calls.size * 0.001
      @clock += t
      [code.zero?, text, t, code]
    end

    BUSY = [8, "busy: the robot is held by another central\n"].freeze
    CALIBRATION = "[2/6] Align FORWARD... [3/6] LEFT MAX...  reading yaw_raw=2048 pitch_raw=2050\n" \
                  "\n{\"servo_yaw_zero\":2048,\"servo_pitch_zero\":2050,\"yaw_range_raw\":0,\"pitch_range_raw\":0," \
                  "\"forward_verify\":{\"yaw_delta\":1,\"pitch_delta\":-2}}\n"

    def mac_cli(key, args)
      r = @robot
      case key
      when "status" then status_line
      when "face"
        r[:connects] += 1 unless r[:a_link] == "held"
        r.merge!(holder: :a, a_link: "held")
        "OK face=#{args[1]}\n"
      when "connect" then "Connected; dRuby pair bound\n"
      when "watch" then "OK watch=#{args[1]}\n"
      when "selftest" then "OK selftest detail=\"<YL_actual:50,PU_actual:29>\\n\"\n"
      when "calibrate" then CALIBRATION
      else "OK"
      end
    end

    def wait(text) = @calls << [:wait, text]

    def mac_says(text)
      @calls << [:mac_says, text]
      @mute ? [false, "no voice"] : [true, ""]
    end

    def meanwhile(work)
      work.call
      yield
    end

    def prompt(question, _answers)
      @calls << [:prompt, question]
      @answers.shift
    end

    def ask(question)
      @calls << [:ask, question]
      "首が震えた"
    end
  end

  def r2p2 = File.join(ROOT, "vendor", "R2P2-ESP32")
  def picoruby = File.join(ROOT, "vendor", "picoruby")
  def cache(name) = File.join(picoruby, "build", "repos", "esp32-picoruby", name)
  def darwin = File.join(ROOT, "vendor", "R2P2-darwin")
  def darwin_picoruby = File.join(darwin, "vendor", "picoruby")
  def darwin_cache(name) = File.join(ROOT, "vendor", name)

  def boot(extra = "")
    "segment 1: paddr=001135c0 vaddr=3fc9e600 size\nI (1387) app_init: App version:      0.2.21-30-g#{FW['R2P2-ESP32'][0, 7]}\n" \
      "#{FW['boot_markers'].join("\n")}\n#{extra}"
  end

  def identity(version: "0.2.21-30-g#{FW['R2P2-ESP32'][0, 7]}", storage: "0x910000")
    "[flash_identity] partition nvs 0x9000 0x6000\n[flash_identity] partition factory 0x10000 0x900000\n" \
      "[flash_identity] partition storage #{storage} 0x100000\n[flash_identity] app_version #{version}\n[flash_identity] project R2P2-ESP32\n"
  end

  def setup
    @line = nil
    @asked = 0
    @ops = FakeOps.new
    @ops.heads[ROOT] = ROOT_SHA
    @ops.heads[r2p2] = "0" * 40
    @ops.heads[picoruby] = "1" * 40
    @ops.on_rake["r2p2:setup"] = lambda do |dir, _env|
      FW["aot"].each { |name, sha| @ops.heads[File.join(dir, "build", "aot", name)] = sha }
    end
    @ops.rake_out["r2p2:flash_identity"] = -> { identity }
    @ops.on_rake["r2p2:reset_and_capture"] = ->(_dir, env) { @ops.boot_log[env["SERIAL_LOG"]] = boot }
    @ops.cli_out["servo"] = "servo detail=\"<YL_actual:50,PU_actual:29>\\n\""
    @ops.cli_out["remote command"] = ".\n"
    @ops.cli_out["remote servo_health"] = "<yaw_err:none,yaw_status:0,pitch_err:none,pitch_status:0>\n"
    @ops.cli_out["tell"] = "OK tell"
    @ops.cli_out["remote stack_free"] = "<stack_free:2024>\n"
    @ops.cli_out["play"] = "OK play=melody\n"
    @ops.cli_out["remote stream"] = ->(_args, _env) { last_cli("stop") >= 0 && last_cli("stop") == last_cli("play") - 1 ? STREAM.sub("played_ms:4800", "played_ms:2100") : STREAM }
    @ops.cli_out["remote hear"] = ->(_args, _env) { hear }
    @ops.cli_out["remote say"] = "true\n"
    @ops.cli_out["remote sounding"] = ->(_args, _env) { "#{(@asked += 1) % 4 != 0}\n" }
    @ops.cli_out["remote pace"] = "<pace:rounds:120,slowest_ms:48,over_100_ms:0>\n"
    @ops.cli_out["remote hear_open"] = "true\n"
    @ops.cli_out["remote hear_probe"] = "true\n"
    @frames = 6
    @ops.cli_out["remote camera"] = ->(_args, _env) { camera }
    @ops.cli_out["remote screen"] = SCREEN
    @ops.cli_out["listen"] = ->(_args, _env) { "heard=#{@ops.calls[-2][0] == :mac_says ? 'こんにちは、スタックチャン。' : '(nothing)'}\n" }
    @ops.cli_out["remote voice"] = ->(_args, _env) { (@ops.calls.rindex { |c| c[0] == :mac_says } || -1) > [last_cli("remote", "say"), last_cli("tell")].max ? VOICE.sub("voice:done", "voice:cut") : VOICE }
    @ops.cli_out["photo"] = lambda do |args, _env|
      @ops.files[args[1]] = JPEG
      "OK photo=#{args[1]} bytes=#{JPEG.bytesize}\n"
    end
    @ops.answers = %w[y] * 20
    @ops.files[File.join(ROOT, "apps/robot/app.rb")] = File.read(File.expand_path("../apps/robot/app.rb", __dir__))
  end

  DEFINITION = DeviceCheck.definition
  EVERY = DeviceCheck::Sheet.new(DEFINITION, ["a file nobody lists"])

  def sheet(*paths) = DeviceCheck::Sheet.new(DEFINITION, paths)

  def runner(rounds: 2, lock: LOCK, sheet: EVERY, earlier: [])
    DeviceCheck::Runner.new(lock: lock, root: ROOT, ops: @ops, bundled: BUNDLED, rounds: rounds, stamp: "t", sheet: sheet, earlier: earlier, keep: -> { @kept = @kept.to_i + 1 })
  end

  def deployed(**given) = runner(**given).tap(&:deploy)

  def checked(**given) = deployed(**given).tap(&:run_auto)

  def finished(t)
    t.run_iphone
    t.run_human
    t
  end

  def reloaded(t)
    later = runner
    later.report.merge!(JSON.parse(JSON.generate(t.report)))
    later
  end

  def last_cli(*args) = @ops.calls.rindex { |c| c[0] == :cli && c[2].first(args.size) == args } || -1

  def hear
    opened = last_cli("remote", "hear_open")
    line = @line.respond_to?(:call) ? @line.call : (@line || HEAR)
    return line if opened > last_cli("remote", "hear_stop")
    line.sub("hear:on", "hear:off").sub(/probe:\d+/, "probe:-1")
  end

  def camera
    last = @ops.calls.reverse.find { |c| c[0] == :cli && c[2].first == "watch" }
    return CAMERA if last.nil? || last[2][1] == "off"
    CAMERA.sub("camera:off", "camera:on").sub("frames:6", "frames:#{@frames += 10}")
  end

  def names(part) = part["steps"].map { |s| s["name"] }
  def failed(part) = part["steps"].find { |s| s["ok"] == false }
  def step(report, name) = report["auto"]["steps"].find { |s| s["name"] == name }
  def rakes = @ops.calls.select { |c| c[0] == :rake }
  def rake_tasks = rakes.map { |c| c[2] }
  def index_of(&blk) = @ops.calls.index(&blk)
  def cli_call?(c, *args, env: {}) = c[0] == :cli && c[2] == args && c[3] == env
  def rake_call?(c, task, env) = c[0] == :rake && c[2] == task && c[3] == env

  JPEG = ("\xFF\xD8".b + "picture" * 100 + "\xFF\xD9".b).freeze
  STREAM = "<stream:idle,late:0,gone:0,played_ms:4800,cut:0>\n"
  VOICE = "<voice:done,error:,kana_ms:40,first_ms:300,speech_ms:5000,spent_ms:2700,late:0,stack_free:9000,internal_free:90000,internal_least:80000>\n"
  HEAR = "<hear:on,aec:1,barge:1,delay:37,probe:85,aec_us:9000,aec_us_max:11000,e:20,r:0,n:20,cuts:0,lost:0,isr_core:1,skip:0,resync:0,starved:0,ear_drop:0,ear_stack:3000,internal_least:80000,raised:0,wait_ms_max:51>\n"
  CAMERA = "<camera:off,error:none,init_ms:320,frames:6,dropped:0,frame_ms:40,jpeg_ms:90,jpeg_bytes:704,stack_free:9000,internal_free:90000,internal_least:80000>\n"
  SCREEN = "<screen:reads:900,fails:0,taps:0,x:-1,y:-1,slowest_us:1400>\n"
  DEPLOY_STEPS = ["pin trees", "pins hold before setup", "r2p2:setup", "pins hold after setup", "r2p2:build_flash",
                  "pins hold after build", "app upload", "flash identity", "boot"].freeze
  WRITES = DeviceCheck::Runner::FIRMWARE_WRITES + DeviceCheck::Runner::APP_WRITES
  APP_STEPS = DEPLOY_STEPS.dup.insert(DEPLOY_STEPS.index("app upload"), "pins hold", "qemu gate").freeze
  GATE_ENV = { "QEMU_PROBE_APP" => "apps/robot/app.rb" }.freeze

  def test_a_deploy_alone_is_incomplete
    assert_equal "incomplete", deployed.report["verdict"]
  end

  def test_every_rake_and_cli_runs_in_this_checkout
    t = checked
    finished(t)
    assert_equal [ROOT], @ops.calls.select { |c| %i[rake cli].include?(c[0]) }.map { |c| c[1] }.uniq
  end

  def test_the_deploy_flashes_the_firmware_once_then_sends_the_locked_app
    t = deployed
    assert_equal ["r2p2:build_flash", "r2p2:upload_appmrb"], rake_tasks & WRITES
    assert_equal 1, rake_tasks.count("r2p2:build_flash")
    assert_equal [{ "SRC" => "apps/robot/app.rb" }], rakes.select { |c| c[2] == "r2p2:upload_appmrb" }.map(&:last)
    assert_not_include rake_tasks, "r2p2:build_flash_appmrb"
    assert t.report["deploy"]["steps"].all? { |s| s["ok"] }
  end

  def test_check_app_resends_only_the_app_then_reads_the_identity_and_boots
    t = checked
    before = t.report["deploy"]["steps"].first(6).map(&:dup)
    @ops.calls.clear
    later = reloaded(t)
    later.upload_app
    assert_equal %w[r2p2:qemu_check r2p2:upload_appmrb r2p2:flash_identity r2p2:reset_and_capture r2p2:reset], rake_tasks
    assert_equal GATE_ENV, rakes.first.last
    assert_equal 16, later.report["resets"]
    assert_empty rake_tasks & DeviceCheck::Runner::FIRMWARE_WRITES
    assert_equal APP_STEPS, names(later.report["deploy"])
    assert_equal before, later.report["deploy"]["steps"].first(6)
    assert_equal(nil, later.report["auto"])
    assert_equal "incomplete", later.report["verdict"]
    later.run_auto
    finished(later)
    assert_equal "pass", later.report["verdict"]
  end

  def test_the_deploy_writes_the_app_only_in_its_app_upload_and_check_app_never_writes_firmware
    t = runner
    refused = []
    try = ->(task) { t.rake(task) rescue refused << task }
    @ops.on_rake["r2p2:build_flash"] = ->(_d, _e) { DeviceCheck::Runner::APP_WRITES.each(&try) }
    t.deploy
    assert_equal DeviceCheck::Runner::APP_WRITES, refused
    refused.clear
    @ops.on_rake["r2p2:upload_appmrb"] = ->(_d, _e) { DeviceCheck::Runner::FIRMWARE_WRITES.each(&try) }
    t.upload_app
    assert_equal DeviceCheck::Runner::FIRMWARE_WRITES, refused
  end

  def test_check_app_retries_an_app_upload_that_failed_in_the_deploy
    @ops.fail_rake["r2p2:upload_appmrb"] = true
    t = deployed
    assert_equal "app upload", failed(t.report["deploy"])["name"]
    assert_raise(DeviceCheck::Stop) { reloaded(t).run_auto }
    @ops.fail_rake.delete("r2p2:upload_appmrb")
    later = reloaded(t)
    later.upload_app
    assert_equal APP_STEPS, names(later.report["deploy"])
    assert later.report["deploy"]["steps"].all? { |s| s["ok"] }
  end

  def test_a_pin_moved_since_the_deploy_stops_check_app_before_the_gate_and_the_board
    t = deployed
    @ops.heads[cache("picoruby-ili9342")] = "e" * 40
    @ops.calls.clear
    t.upload_app
    assert_empty rakes
    assert_equal "pins hold", failed(t.report["deploy"])["name"]
    assert_match(/picoruby-ili9342/, failed(t.report["deploy"])["detail"])
    assert_equal "fail", t.report["verdict"]
  end

  def test_check_app_runs_the_qemu_gate_before_any_serial_task
    t = deployed
    @ops.calls.clear
    t.upload_app
    serial = rakes.index { |c| DeviceCheck::Ops::DEVICE_TASKS.include?(c[2]) }
    assert_equal [:rake, ROOT, "r2p2:qemu_check", GATE_ENV], rakes.first
    assert_operator rakes.index(rakes.first), :<, serial
    assert_not_include DeviceCheck::Ops::DEVICE_TASKS, "r2p2:qemu_check"
    assert_not_include WRITES, "r2p2:qemu_check"
  end

  def test_a_failing_qemu_gate_stops_check_app_before_the_board_and_a_later_check_app_retries
    t = deployed
    @ops.fail_rake["r2p2:qemu_check"] = true
    @ops.calls.clear
    t.upload_app
    assert_equal ["r2p2:qemu_check"], rake_tasks
    assert_equal "qemu gate", failed(t.report["deploy"])["name"]
    assert_equal "fail", t.report["verdict"]
    assert_raise(DeviceCheck::Stop) { reloaded(t).run_auto }
    @ops.fail_rake.delete("r2p2:qemu_check")
    later = reloaded(t)
    later.upload_app
    assert_equal APP_STEPS, names(later.report["deploy"])
    later.run_auto
    finished(later)
    assert_equal "pass", later.report["verdict"]
  end

  def test_check_app_without_an_ok_firmware_deploy_stops
    assert_raise(DeviceCheck::Stop) { runner.upload_app }
    @ops.fail_rake["r2p2:build_flash"] = true
    t = deployed
    @ops.calls.clear
    assert_raise(DeviceCheck::Stop) { reloaded(t).upload_app }
    assert_empty rakes
  end

  def test_the_check_never_runs_a_flash_writing_task
    t = deployed
    @ops.calls.clear
    t.run_auto
    finished(t)
    assert_empty rake_tasks & WRITES
    assert_equal "pass", t.report["verdict"]
  end

  def test_the_guard_stops_a_flash_write_outside_the_deploy
    t = deployed
    @ops.calls.clear
    WRITES.each do |task|
      assert_raise(DeviceCheck::Stop) { t.rake(task) }
    end
    assert_empty rakes
  end

  def test_a_second_deploy_into_the_same_report_stops
    t = deployed
    @ops.calls.clear
    assert_raise(DeviceCheck::Stop) { t.deploy }
    assert_raise(DeviceCheck::Stop) { reloaded(t).deploy }
    assert_empty rakes
  end

  def test_a_changed_firmware_pin_stops_check_and_check_app_before_touching_anything
    t = checked
    lock = Marshal.load(Marshal.dump(LOCK))
    lock["firmware"]["repos"]["picoruby-scservo"] = "c" * 40
    later = runner(lock: lock)
    later.report.merge!(JSON.parse(JSON.generate(t.report)))
    @ops.calls.clear
    assert_raise_message(/firmware pins in check\/lock\.yml differ/) { later.run_auto }
    assert_raise_message(/firmware pins in check\/lock\.yml differ/) { later.upload_app }
    assert_empty @ops.calls
  end

  def test_a_changed_darwin_pin_leaves_the_deployed_report_usable_for_check_and_check_app
    t = checked
    lock = Marshal.load(Marshal.dump(LOCK))
    lock["darwin"]["R2P2-darwin"] = "c" * 40
    later = runner(lock: lock)
    later.report.merge!(JSON.parse(JSON.generate(t.report)))
    @ops.calls.clear
    later.run_auto
    assert_nil failed(later.report["auto"])
    later.upload_app
    assert_nil failed(later.report["deploy"])
    assert_empty(rake_tasks & DeviceCheck::Runner::FIRMWARE_WRITES)
  end

  def test_a_checkout_moved_outside_what_the_board_runs_checks_and_resends_the_app
    t = checked
    @ops.heads[ROOT] = "b" * 40
    later = reloaded(t)
    later.run_auto
    assert_equal "b" * 40, later.report["sheet"]["root"]
    later.upload_app
    assert_equal "b" * 40, later.report["deploy"]["app_root"]
    assert_equal ROOT_SHA, later.report["root"]
  end

  def test_a_changed_firmware_input_stops_check_and_check_app_before_touching_anything
    t = checked
    @ops.heads[ROOT] = "b" * 40
    @ops.trees[["b" * 40, "aot/kernels"]] = "another aot"
    @ops.calls.clear
    assert_raise_message(/aot\/kernels differ from aaaaaaa, which the deploy built; that is another firmware/) { reloaded(t).run_auto }
    assert_raise_message(/aot\/kernels differ from aaaaaaa, which the deploy built/) { reloaded(t).upload_app }
    assert_empty @ops.calls.reject { |c| c[0] == :git && %w[rev-parse status].include?(c[2]) }
  end

  def test_a_changed_aot_readme_is_not_a_firmware_input
    t = checked
    @ops.heads[ROOT] = "b" * 40
    @ops.trees[["b" * 40, "aot"]] = "another aot tree"
    later = reloaded(t)
    later.run_auto
    finished(later)
    assert_equal "pass", later.report["verdict"]
  end

  def test_every_firmware_input_is_in_the_repository_and_the_kernels_tests_are_not_one
    FirmwareInputs::PATHS.each { |path| assert_path_exist File.expand_path("../#{path}", __dir__) }
    assert_empty FirmwareInputs::PATHS & %w[aot aot/README.md aot/test]
  end

  def test_the_firmware_digest_follows_a_file_a_commit_and_an_uncommitted_edit
    Dir.mktmpdir do |root|
      FirmwareInputs::PATHS.each { |path| FileUtils.mkdir_p(File.dirname(File.join(root, path))); File.write(File.join(root, path), path) }
      tree = File.join(root, "tree")
      git = ->(*args) { assert system("git", "-C", tree, "-c", "user.name=t", "-c", "user.email=t@example.invalid", *args, out: File::NULL) }
      FileUtils.mkdir_p(tree)
      File.write(File.join(tree, "a"), "1")
      git.("init", "-q"); git.("add", "a"); git.("commit", "-qm", "one")
      seen = [FirmwareInputs.digest(root, trees: [tree])]
      assert_equal seen[0], FirmwareInputs.digest(root, trees: [tree])
      File.write(File.join(tree, "a"), "2")
      seen << FirmwareInputs.digest(root, trees: [tree])
      git.("commit", "-qam", "two")
      seen << FirmwareInputs.digest(root, trees: [tree])
      File.write(File.join(root, "aot/multicore.pin"), "other")
      seen << FirmwareInputs.digest(root, trees: [tree]) << FirmwareInputs.digest(root, trees: [tree], extra: ["idf"])
      assert_equal seen, seen.uniq
    end
  end

  def test_a_changed_app_input_fails_until_check_app_sends_it
    t = checked
    @ops.heads[ROOT] = "b" * 40
    @ops.trees[["b" * 40, "mrbgems/picoruby-stackchan-robot"]] = "new robot engine"
    @ops.calls.clear
    assert_raise_message(/picoruby-stackchan-robot differ from aaaaaaa, which the board runs; run check:app/) { reloaded(t).run_auto }
    assert_empty @ops.calls.reject { |c| c[0] == :git && %w[rev-parse status].include?(c[2]) }
    later = reloaded(t)
    later.upload_app
    assert_equal "b" * 40, later.report["deploy"]["app_root"]
    later.run_auto
    finished(later)
    assert_equal "pass", later.report["verdict"]
  end

  def test_local_changes_in_what_the_board_runs_fails_and_elsewhere_do_not
    t = checked
    @ops.dirty[ROOT] = " M HANDOFF.md\n"
    reloaded(t).run_auto
    @ops.dirty[ROOT] = " M apps/robot/app.rb\n"
    assert_raise_message(/local changes/) { reloaded(t).run_auto }
    @ops.dirty[ROOT] = " M mrbgems/picoruby-stackchan_logic/kernel/ear.rb\n"
    assert_raise_message(/local changes/) { reloaded(t).upload_app }
  end

  def test_a_check_without_a_deploy_stops
    assert_raise(DeviceCheck::Stop) { runner.run_auto }
    assert_empty rakes
  end

  def test_a_check_after_a_failed_deploy_stops
    @ops.fail_rake["r2p2:setup"] = true
    t = deployed
    assert_equal "fail", t.report["verdict"]
    @ops.calls.clear
    assert_raise(DeviceCheck::Stop) { reloaded(t).run_auto }
    assert_empty rakes
  end

  def test_every_tree_is_pinned_before_the_first_build
    deployed
    first_rake = @ops.calls.index { |c| c[0] == :rake }
    pins = @ops.calls[0...first_rake].select { |c| c[0] == :git && c[2] == "checkout" }.map { |c| [c[1], c.last] }
    trees = @ops.calls[0...first_rake].select { |c| c[0] == :pinned_tree }.map { |c| c.drop(1) }
    assert_equal [[ROOT, "R2P2-ESP32", r2p2], [ROOT, "picoruby", picoruby], [ROOT, "picoruby", darwin_picoruby, File.join(darwin, "build")]], trees
    FW["repos"].each { |name, sha| assert_include pins, [cache(name), sha] }
    assert_include pins, [darwin, LOCK["darwin"]["R2P2-darwin"]]
    LOCK["darwin"]["repos"].each { |name, sha| assert_include pins, [darwin_cache(name), sha] }
    assert_equal "r2p2:setup", rakes.first[2]
  end

  def test_a_picoruby_with_edits_stops_the_deploy_before_anything_builds
    @ops.edited = picoruby
    t = deployed
    assert_equal "pin trees", failed(t.report["deploy"])["name"]
    assert_match(/picoruby: .*has edits/, failed(t.report["deploy"])["detail"])
    assert_empty rakes
  end

  def test_a_dirty_checkout_stops_the_deploy_before_anything_builds
    @ops.dirty[ROOT] = " M check/runner.rb\n"
    t = deployed
    assert_equal "pin trees", failed(t.report["deploy"])["name"]
    assert_match(/local changes/, failed(t.report["deploy"])["detail"])
    assert_empty rakes
  end

  def test_a_moved_cache_keeps_its_old_commit_on_a_branch
    @ops.heads[cache("picoruby-ili9342")] = "f" * 40
    deployed
    assert_include @ops.calls, [:git, cache("picoruby-ili9342"), "branch", "keep-#{'f' * 40}", "HEAD"]
    assert_equal FW["repos"]["picoruby-ili9342"], @ops.heads[cache("picoruby-ili9342")]
  end

  def test_a_missing_cache_is_fetched_from_the_minishibakobo_org
    @ops.heads.delete(cache("picoruby-ili9342"))
    deployed
    assert_include @ops.calls, [:git, cache("picoruby-ili9342"), "remote", "add", "origin",
                                "https://github.com/minishibakobo/picoruby-ili9342.git"]
  end

  def test_a_pin_that_moves_during_the_build_stops_the_deploy
    @ops.on_rake["r2p2:build_flash"] = ->(_d, _e) { @ops.heads[cache("picoruby-ili9342")] = "e" * 40 }
    t = deployed
    assert_equal "fail", t.report["verdict"]
    assert_equal "pins hold after build", failed(t.report["deploy"])["name"]
    assert_not_include rake_tasks, "r2p2:flash_identity"
  end

  def test_a_checkout_that_moves_during_the_build_stops_the_deploy
    @ops.on_rake["r2p2:build_flash"] = ->(_d, _e) { @ops.heads[ROOT] = "b" * 40 }
    t = deployed
    assert_equal "pins hold after build", failed(t.report["deploy"])["name"]
  end

  def test_local_changes_in_r2p2_stop_the_deploy
    @ops.dirty[r2p2] = " M components/picoruby-esp32/CMakeLists.txt\n"
    t = deployed
    assert_equal "pins hold before setup", failed(t.report["deploy"])["name"]
    assert_match(/local changes/, failed(t.report["deploy"])["detail"])
  end

  def test_aot_pins_are_checked_after_setup
    @ops.on_rake["r2p2:setup"] = ->(_d, _e) {}
    t = deployed
    assert_equal "pins hold after setup", failed(t.report["deploy"])["name"]
  end

  CAMERA_LOCK = LOCK.merge("firmware" => FW.merge("components" => {
    "espressif/esp32-camera" => { "version" => "2.2.0", "component_hash" => "0f38" }
  }))

  def dependencies_lock(version: "2.2.0", hash: "0f38")
    YAML.dump("dependencies" => { "espressif/esp32-camera" => { "component_hash" => hash, "version" => version },
                                  "idf" => { "version" => "5.5.4" } })
  end

  def deployed_with_components(lock_file)
    @ops.on_rake["r2p2:build_flash"] = ->(_dir, _env) { @ops.files[File.join(r2p2, "dependencies.lock")] = lock_file }
    runner(lock: CAMERA_LOCK).tap(&:deploy)
  end

  def test_the_components_the_build_took_are_compared_with_the_lock
    assert_nil failed(deployed_with_components(dependencies_lock).report["deploy"])
  end

  def test_a_component_of_another_version_or_another_content_stops_the_deploy
    [dependencies_lock(version: "2.2.1"), dependencies_lock(hash: "ffff"), nil].each do |taken|
      setup
      failure = failed(deployed_with_components(taken).report["deploy"])
      assert_equal "pins hold after build", failure["name"]
      assert_match(/esp32-camera/, failure["detail"])
    end
  end

  def test_the_deploy_sends_the_app_after_the_flash_then_reads_the_identity_and_boots
    deployed
    assert_equal %w[r2p2:setup r2p2:build_flash r2p2:upload_appmrb r2p2:flash_identity r2p2:reset_and_capture r2p2:reset], rake_tasks
  end

  def test_a_fault_in_the_boot_log_fails_the_boot
    @ops.on_rake["r2p2:reset_and_capture"] = ->(_d, env) { @ops.boot_log[env["SERIAL_LOG"]] = boot("***ERROR*** A stack overflow in task picoruby_task") }
    t = deployed
    assert_equal "boot", failed(t.report["deploy"])["name"]
  end

  def test_an_app_that_dies_of_an_exception_after_the_markers_fails_the_boot
    @ops.on_rake["r2p2:reset_and_capture"] = ->(_d, env) { @ops.boot_log[env["SERIAL_LOG"]] = boot + "\r\nundefined method 'state' for Module (NoMethodError)\r\n" }
    t = deployed
    assert_equal "boot", failed(t.report["deploy"])["name"]
    assert_match(/NoMethodError/, failed(t.report["deploy"])["detail"])
  end

  def test_a_missing_marker_fails_the_boot
    t = deployed
    @ops.on_rake["r2p2:reset_and_capture"] = ->(_d, env) { @ops.boot_log[env["SERIAL_LOG"]] = boot.sub("[boot] step:led-init-ok", "") }
    t.run_auto
    assert_equal "boot", failed(t.report["auto"])["name"]
    assert_match(/led-init-ok/, failed(t.report["auto"])["detail"])
    assert_not_include rake_tasks, "pc:up"
  end

  def test_an_identity_that_is_not_the_locked_firmware_fails_before_boot_and_pc_up
    t = deployed
    @ops.calls.clear
    @ops.rake_out["r2p2:flash_identity"] = -> { identity(version: "0.2.21-30-g2f18720") }
    t.run_auto
    assert_equal "flash identity", failed(t.report["auto"])["name"]
    assert_match(/App version/, failed(t.report["auto"])["detail"])
    assert_equal ["r2p2:flash_identity"], rake_tasks
  end

  def test_a_dirty_app_version_is_not_the_locked_firmware
    @ops.rake_out["r2p2:flash_identity"] = -> { identity(version: "0.2.21-30-g#{FW['R2P2-ESP32'][0, 7]}-dirty") }
    t = deployed
    assert_equal "flash identity", failed(t.report["deploy"])["name"]
  end

  def test_the_flash_must_put_storage_where_the_tooling_writes
    @ops.rake_out["r2p2:flash_identity"] = -> { identity(storage: "0x310000") }
    t = deployed
    assert_match(/storage at "0x310000"/, failed(t.report["deploy"])["detail"])
  end

  def test_the_check_resets_out_of_the_capture_s_download_mode_right_before_pc_up
    t = deployed
    @ops.calls.clear
    t.run_auto
    seq = @ops.calls.reject { |c| c[0] == :now }
    cap = seq.rindex { |c| c[0] == :rake && c[2] == "r2p2:reset_and_capture" }
    assert_equal({ "SERIAL_LOG" => File.join(ROOT, "build", "check", "boot.log"), "DURATION" => "25" }, seq[cap].last)
    assert_equal [[:rake, ROOT, "r2p2:reset", {}], [:rake, ROOT, "pc:up", {}]], seq[cap + 1, 2]
  end

  def test_pc_up_succeeds_on_a_later_try
    tries = 0
    @ops.fail_rake["pc:up"] = -> { (tries += 1) < 3 }
    t = checked
    assert_match(/\Aup after 3 tries, \d+\.\d s\z/, step(t.report, "pc:up")["detail"])
    first = index_of { |c| rake_call?(c, "pc:up", {}) }
    assert_equal [[:sleep, 5], [:sleep, 5]], @ops.calls[first..].select { |c| c[0] == :sleep }.first(2)
    finished(t)
    assert_equal "pass", t.report["verdict"]
  end

  def test_pc_up_fails_after_the_last_try
    @ops.fail_rake["pc:up"] = true
    t = checked
    assert_equal "pc:up", failed(t.report["auto"])["name"]
    assert_equal DeviceCheck::Runner::PC_UP_TRIES, rakes.count { |c| c[2] == "pc:up" }
    assert_equal [[:sleep, 5]] * (DeviceCheck::Runner::PC_UP_TRIES - 1), @ops.calls.select { |c| c[0] == :sleep }
    assert_equal "fail", t.report["verdict"]
  end

  def test_each_board_reset_is_recorded_across_deploy_and_check
    t = deployed
    assert_equal 4, t.report["resets"]
    t.run_auto
    assert_equal 13, t.report["resets"]
    assert_match(/robotのreset: 13回\n/, t.markdown)
  end

  def test_resets_are_recorded_and_never_stop_a_run_and_app_uploads_are_not_resets
    t = deployed
    t.report["resets"] = 1000
    3.times { t.upload_app }
    assert_equal 1000 + 3 * 3, t.report["resets"]
    t.run_auto
    finished(t)
    assert_equal "pass", t.report["verdict"]
  end

  def test_a_detail_step_with_an_unknown_position_stops_with_the_servo_health_asked_right_after_it
    health = "<yaw_err:none,yaw_status:0,pitch_err:timeout,pitch_status:255>"
    @ops.cli_out["servo"] = "servo detail=\"<YL_actual:50,PU_actual:unknown>\\n\""
    @ops.cli_out["remote servo_health"] = "#{health}\n"
    t = checked
    s = failed(t.report["auto"])
    assert_equal "servo detail", s["name"]
    assert_includes s["detail"], health
    asked = index_of { |c| cli_call?(c, "servo", "--yaw-left", "50", "--pitch-up", "30", "--time", "500") }
    assert cli_call?(@ops.calls[asked + 1], "remote", "servo_health")
  end

  def test_less_than_512_b_of_stack_left_fails_and_856_b_passes
    @ops.cli_out["remote stack_free"] = "<stack_free:511>\n"
    assert_equal "stack high-water", failed(checked.report["auto"])["name"]
    setup
    @ops.cli_out["remote stack_free"] = "<stack_free:856>\n"
    assert_equal "856 B free", step(checked.report, "stack high-water")["detail"]
  end

  def test_a_firmware_without_the_stack_reading_fails
    @ops.cli_out["remote stack_free"] = "<stack_free:unknown>\n"
    assert_equal "stack high-water", failed(checked.report["auto"])["name"]
  end

  def test_a_robot_that_does_not_speak_fails
    @ops.cli_out["tell"] = "NG tell: the robot did not speak"
    assert_equal "tell", failed(checked.report["auto"])["name"]
  end

  def test_timings_hold_every_series_for_the_rounds
    t = checked(rounds: 3)
    tm = t.report["auto"]["timings"]
    assert_equal 3, tm["servo"].size
    assert_equal 3, tm["face"].size
    assert_equal 3, tm["led"].size
    assert_equal 3, tm["text"].size
  end

  def test_measure_series_names_drop_the_old_text_vs_remote_comparison
    tm = checked(rounds: 2).report["auto"]["timings"]
    assert_equal %w[servo face led text], %w[servo face led text] & tm.keys
    assert_empty tm.keys & ["servo text", "servo remote", "face joy", "led (floor)", "subtitle 19 glyphs"]
  end

  def test_connect_ms_is_parsed_from_the_status_line_after_the_first_connect
    @ops.cli_out["status"] = "link=held connects=1 releases=0 last_connect_ms=842 hold_ms=10000 version=1.2.3 robot_version=1.2.3 robot_commit=aaaaaaa ble_connected=true\n"
    t = checked
    assert_equal [842], t.report["auto"]["timings"]["connect ms"]
  end

  def clis = @ops.calls.select { |c| c[0] == :cli }.map { |c| c[2] }

  def assert_fails(name, why)
    s = step(checked.report, name)
    assert_equal false, s && s["ok"], s.inspect
    assert_match why, s["detail"]
    setup
  end

  def test_each_sense_passes_with_its_machine_answer
    r = checked.report
    assert_equal "spoken", step(r, "tell")["detail"]
    assert_equal "4800 ms, none late", step(r, "play")["detail"]
    assert_equal "it hears its own noise: score 85, delay 37", step(r, "microphone")["detail"]
    assert_equal "3 times, none late, cut or dropped", step(r, "voice over the microphone")["detail"]
    assert_equal "704 bytes, init_ms 320; 704 bytes, init_ms 320", step(r, "camera")["detail"]
    assert_equal "4800 ms, none late", step(r, "music over the microphone")["detail"]
    assert_equal "900 reads, none failed", step(r, "screen")["detail"]
    assert_equal "10 frames in 2 s, then off", step(r, "watch")["detail"]
  end

  def test_the_melody_is_a_whole_8_khz_wave_file_of_eight_notes
    checked
    wav = @ops.files[DeviceCheck::Runner::MELODY]
    assert_equal ["RIFF", wav.bytesize - 8, "WAVEfmt ", 16, 1, 1, 8000, 16_000, 2, 16, "data", wav.bytesize - 44], wav.unpack("a4Va8VvvVVvva4V")
    assert_equal 8 * 600 * 8, (wav.bytesize - 44) / 2
  end

  def test_a_sound_that_was_late_cut_or_short_fails
    { "late:0" => "late:1", "gone:0" => "gone:1", "cut:0" => "cut:1", "played_ms:4800" => "played_ms:3000" }.each do |good, bad|
      @ops.cli_out["remote stream"] = STREAM.sub(good, bad)
      assert_fails "play", /want #{good[/\w+/]}/
    end
  end

  def test_the_probe_is_waited_for_and_leaves_the_delay_as_it_was
    answers = [HEAR.sub("delay:37", "delay:5"), HEAR.sub("hear:on", "hear:probing"), HEAR]
    @ops.cli_out["remote hear"] = ->(_args, _env) { answers.size > 1 ? answers.shift : answers.first }
    assert step(checked.report, "microphone")["ok"]
    assert_include clis, %w[remote hear_set delay 5]
    assert_include @ops.calls, [:sleep, 1]
  end

  def test_a_microphone_that_does_not_hear_the_speaker_fails_and_is_closed
    @ops.cli_out["remote hear"] = HEAR.sub("probe:85", "probe:7")
    assert_equal "microphone", failed(checked.report["auto"])["name"]
    assert_operator last_cli("remote", "hear_stop"), :>, last_cli("remote", "hear_open")
    setup
    @ops.cli_out["remote hear_open"] = "false\n"
    assert_fails "microphone", /did not open/
    @ops.cli_out["remote hear_probe"] = "false\n"
    assert_fails "microphone", /did not start its probe/
    @ops.cli_out["remote hear"] = HEAR.sub("hear:on", "hear:probing")
    assert_fails "microphone", /did not end within 20 s/
  end

  def test_an_echo_canceller_that_is_off_falls_behind_or_leaves_too_little_ram_fails
    { "aec:1," => "aec:0,", "aec_us_max:11000" => "aec_us_max:0", "internal_least:80000" => "internal_least:39999", "raised:0" => "raised:1" }.each do |good, bad|
      @line = HEAR.sub(good, bad)
      assert_fails "voice over the microphone", /want #{good[/\w+/]}/
    end
    drops = 0
    @line = -> { HEAR.sub("ear_drop:0", "ear_drop:#{drops += 1}") }
    assert_fails "voice over the microphone", /want ear_drop/
    @ops.cli_out["remote voice"] = VOICE.sub("late:0", "late:2")
    assert_fails "voice over the microphone", /want late:0/
    @ops.cli_out["remote voice"] = VOICE.sub("voice:done", "voice:cut")
    assert_fails "voice over the microphone", /took its own voice/
  end

  def test_the_slowest_canceller_and_the_least_ram_the_robot_showed_pass
    @line = HEAR.sub("aec_us_max:11000", "aec_us_max:33450").sub("internal_least:80000", "internal_least:47263").sub("ear_drop:0", "ear_drop:3")
    assert_nil failed(checked.report["auto"])
  end

  def test_a_probe_cut_short_that_raises_or_never_ends_fails
    seen = 0
    @line = -> { HEAR.sub("raised:0", "raised:#{seen += 1}") }
    assert_fails "probe cut short", /want raised/
  end

  def test_the_canceller_is_timed_ahead_of_the_vm_and_put_back
    r = checked.report
    assert_equal "aec_us 9000, most 11000; the VM's slowest round behind it 48 ms", step(r, "canceller alone")["detail"]
    ahead = clis.select { |c| c.first(3) == %w[remote hear_set ahead] }.map(&:last)
    assert_equal %w[1 0], ahead
  end

  def test_a_word_heard_in_a_quiet_room_fails
    @ops.cli_out["listen"] = "heard=はい\n"
    assert_fails "silence", /nobody was to speak/
  end

  def test_a_link_lost_while_the_photos_are_read_fails
    photo = @ops.cli_out["photo"]
    @ops.cli_out["photo"] = ->(args, env) { @ops.robot[:connects] += 1; photo.call(args, env) }
    assert_fails "camera", /link was lost/
  end

  def test_a_robot_that_keeps_the_mac_fails
    @ops.tty = false
    @ops.cli_out["status"] = ->(_args, _env) { "link=quiet connects=1 releases=0 last_connect_ms=1 hold_ms=10000 version=1.2.3 robot_version=1.2.3 robot_commit=aaaaaaa last_action=talk\n" }
    assert_equal "release and reconnect", failed(checked.report["auto"])["name"]
  end

  def test_the_filters_are_measured_put_back_and_leave_the_verdict_alone
    t = finished(checked)
    @ops.calls.clear
    @line = HEAR.sub("e:20,r:0", "e:30,r:1000")
    t.compare_filters
    assert_equal [4, 3, 2].map { |filter| { "filter" => filter, "aec_us" => 9000, "aec_us_max" => 11_000, "left_percent" => 3, "own_cuts" => 0 } },
                 t.report["filters"]
    assert_equal %w[4 4 3 4 2 4], clis.select { |c| c.first(3) == %w[remote hear_set filter] }.map(&:last)
    assert_equal DeviceCheck::Runner::EAR_AS_BEFORE, clis.reject { |c| c.last == "hear_stop" }.last(5).map { |c| c.last(2) }
    assert_equal "pass", t.report["verdict"]
    assert_match(/\| 3 \| 9000 \| 11000 \| 3 % \| 0 \|/, t.markdown)
  end

  def test_the_filters_need_a_deploy
    assert_raise(DeviceCheck::Stop) { runner.compare_filters }
  end

  def test_a_photo_that_is_not_the_whole_jpeg_or_a_slow_camera_fails
    [JPEG[0..-3], "".b, JPEG + "x"].each do |file|
      @ops.cli_out["photo"] = ->(args, _env) { @ops.files[args[1]] = file; "OK photo=#{args[1]} bytes=#{JPEG.bytesize}\n" }
      assert_fails "camera", /not the whole JPEG/
    end
    @ops.cli_out["remote camera"] = CAMERA.sub("init_ms:320", "init_ms:3039")
    assert_fails "camera", /init_ms under 1000/
  end

  def test_quiet_wait_follows_the_firmware_app_and_the_status_line
    @ops.files[File.join(ROOT, "apps/robot/app.rb")] = "StackChan.robot do |bot|\n  bot.release_after 4_000\nend.run\n"
    @ops.cli_out["status"] = "link=held connects=1 releases=0 last_connect_ms=1 hold_ms=3000\n"
    assert_equal 12, runner.quiet_wait_s
  end

  def test_selftest_without_a_detail_line_fails
    @ops.cli_out["selftest"] = "OK selftest\n"
    assert_equal "selftest detail", failed(checked.report["auto"])["name"]
  end

  def test_calibrate_feeds_five_enters_and_reads_the_json_line
    checked
    c = @ops.calls.find { |x| x[0] == :cli && x[2].first == "calibrate" }
    assert_equal %w[calibrate --no-torque-toggle --format json --samples 3], c[2]
    assert_equal "\n" * 5, c[4]
  end

  def test_calibrate_that_needs_manual_calibration_fails
    @ops.cli_out["calibrate"] = [6, "[FAIL] device returned unknown raw position (manual calibration needed)\n"]
    t = checked
    assert_equal "calibrate", failed(t.report["auto"])["name"]
    assert_match(/exit 6/, failed(t.report["auto"])["detail"])
  end

  def test_calibrate_whose_last_line_is_not_json_fails
    @ops.cli_out["calibrate"] = "[6/6] Re-align FORWARD\n[WARN] verify delta exceeded 3; review before paste.\n"
    assert_equal "calibrate", failed(checked.report["auto"])["name"]
  end

  def test_calibrate_with_a_forward_verify_delta_over_three_fails
    @ops.cli_out["calibrate"] = FakeOps::CALIBRATION.sub('"pitch_delta":-2', '"pitch_delta":-4')
    assert_equal "calibrate", failed(checked.report["auto"])["name"]
  end

  def test_release_is_seen_and_the_next_face_reconnects_once
    checked
        joy = @ops.calls.rindex { |c| cli_call?(c, "face", "joy") }
    assert_equal [:sleep, 30], @ops.calls[joy - 2]
    assert cli_call?(@ops.calls[joy - 1], "status")
  end

  def test_connects_that_do_not_grow_fails
    @ops.cli_out["status"] = ->(_args, _env) { "link=#{@ops.robot[:a_link]} connects=1 releases=0 last_connect_ms=1 hold_ms=10000 version=1.2.3 robot_version=1.2.3 robot_commit=aaaaaaa last_action=talk\n" }
    t = checked
    assert_equal "release and reconnect", failed(t.report["auto"])["name"]
    assert_match(/connects/, failed(t.report["auto"])["detail"])
  end

  APP_ENV = { "APP_CONSOLE" => "1", "APP_LAUNCH_ARGS" => %q(-StackchanBatch "connect;joy;selftest") }.freeze

  def iphone_steps(report) = report["iphone"]["prepare"]["steps"] + report["iphone"]["steps"]
  def darwin_step(report, name) = iphone_steps(report).find { |s| s["name"] == name }
  def darwin_failed(report) = iphone_steps(report).find { |s| s["ok"] == false }

  def run_darwin_only
    t = deployed
    @ops.calls.clear
    t.run_iphone
    t.report
  end

  def test_darwin_builds_both_apps_in_this_checkout_at_the_locked_r2p2_darwin
    run_darwin_only
    builds = rakes.reject { |c| c[2].end_with?(":device:run") }.map { |c| [c[1], c[2]] }
    assert_equal %w[ios:device:lib ios:gen ios:device:build watchos:device:lib watchos:gen watchos:device:build]
                   .map { |t| [ROOT, t] }, builds
    assert_equal LOCK["darwin"]["R2P2-darwin"], @ops.heads[darwin]
    assert_equal LOCK["picoruby"], @ops.heads[darwin_picoruby]
    assert_equal LOCK["darwin"]["repos"]["picoruby-foundation-model"],
                 @ops.heads[darwin_cache("picoruby-foundation-model")]
  end

  def test_a_darwin_cache_that_moves_during_the_build_fails_the_pin_check
    @ops.on_rake["ios:device:lib"] = ->(_d, _e) { @ops.heads[darwin_cache("picoruby-foundation-model")] = "e" * 40 }
    r = run_darwin_only
    assert_equal "pin R2P2-darwin holds", darwin_failed(r)["name"]
  end

  def test_only_the_iphone_runs_a_batch_after_both_builds
    run_darwin_only
    runs = rakes.select { |c| c[2].end_with?(":device:run") }
    assert_equal ["feeling;feeling;status", "connect;joy;selftest", DeviceCheck::Runner::APP_SPEAKS, "connect;chat こんにちは", "connect;look", "joy"],
                 runs.map { |c| c[3]["APP_LAUNCH_ARGS"][/\A-StackchanBatch "(.*)"\z/, 1] }
    assert_equal APP_ENV, runs[1][3]
    last_build = @ops.calls.rindex { |c| c[0] == :rake && c[2] == "watchos:device:build" }
    assert_operator last_build, :<, @ops.calls.index(runs.first)
  end

  def test_darwin_passes_on_the_machine_answers_alone
    r = run_darwin_only
    assert_equal ["pin R2P2-darwin", "ios:device:lib", "ios:gen", "ios:device:build", "watchos:device:lib",
                  "watchos:gen", "watchos:device:build", "pin R2P2-darwin holds", "iPhone alone", "iPhone batch",
                  "iPhone speaks", "iPhone chat", "iPhone look", "hand-off Mac → iPhone → Mac"], iphone_steps(r).map { |s| s["name"] }
    assert iphone_steps(r).all? { |s| s["ok"] }
    assert_equal "<YL_actual:50,PU_actual:29>", darwin_step(r, "iPhone batch")["detail"]
    assert_empty @ops.calls.select { |c| c[0] == :prompt }
  end

  def test_darwin_hand_off_order
    run_darwin_only
    start = @ops.calls.index { |c| c[0] == :rake && c[2] == "ios:device:run" && c[3]["APP_LAUNCH_ARGS"].include?("look") } + 1
    seq = @ops.calls[start..].reject { |c| c[0] == :now }.map do |c|
      case c[0]
      when :cli then c[2]
      when :rake then [c[2], c[3]["APP_LAUNCH_ARGS"]]
      else c
      end
    end
    assert_equal [[:sleep, 30], %w[face neutral], %w[status], [:sleep, 30],
                  ["ios:device:run", %q(-StackchanBatch "joy")], [:sleep, 30],
                  %w[face neutral], %w[status]], seq
  end

  def test_the_hand_off_records_seconds_for_each_device
    r = run_darwin_only
    assert_equal ["hand-off iPhone", "hand-off Mac"], r["iphone"]["timings"].keys
    assert r["iphone"]["timings"].values.all? { |v| v.size == 1 && v[0] > 0 }
    assert_match(/\AiPhone \d+\.\d\d s, Mac \d+\.\d\d s\z/,
                 darwin_step(r, "hand-off Mac → iPhone → Mac")["detail"])
  end

  def test_a_failing_device_build_stops_darwin_before_any_app_runs
    @ops.fail_rake["watchos:device:build"] = true
    r = run_darwin_only
    assert_equal "watchos:device:build", darwin_failed(r)["name"]
    assert_nil rakes.find { |c| c[2].end_with?(":device:run") }
    assert_equal "fail", r["verdict"]
  end

  def test_an_iphone_that_takes_the_robot_to_switch_feeling_fails
    @ops.app_alone_out = true
    { "[batch] busy: robot is held by another controller or unreachable\n[batch] link=busy connects=0\n[batch] end\n" => /OK feeling=own/,
      "[batch] OK feeling=own\n[batch] OK feeling=apple\n[batch] link=held connects=1\n[batch] end\n" => /took the robot/ }.each do |out, why|
      @ops.app_out["ios"] = ->(_lines) { out }
      s = darwin_step(run_darwin_only, "iPhone alone")
      assert_equal false, s["ok"]
      assert_match why, s["detail"]
    end
  end

  def test_an_iphone_that_never_connects_fails_its_batch
    @ops.app_out["ios"] = ->(_lines) { "[batch] busy: robot is held by another controller or unreachable\n[batch] end\n" }
    r = run_darwin_only
    assert_equal "iPhone batch", darwin_failed(r)["name"]
    assert_match(/Connected; dRuby pair bound/, darwin_failed(r)["detail"])
    assert_equal "fail", r["verdict"]
  end

  def test_an_app_without_the_selftest_detail_fails_its_batch
    @ops.app_out["ios"] = lambda do |_lines|
      "[batch] Connected; dRuby pair bound\n[batch] OK face=joy\n[batch] OK selftest detail=nil\n[batch] end\n"
    end
    r = run_darwin_only
    assert_equal "iPhone batch", darwin_failed(r)["name"]
    assert_match(/no selftest detail in/, darwin_failed(r)["detail"])
  end

  def test_the_iphone_batch_is_asked_with_a_limit_of_120_seconds
    run_darwin_only
    assert_include @ops.limits, ["ios:device:run", 120]
    assert_equal [nil], @ops.limits.reject { |t, _| t == "ios:device:run" }.map { |_, l| l }.uniq
  end

  def test_an_iphone_batch_stopped_by_the_limit_fails_the_step
    def @ops.rake(dir, *tasks, env: {}, limit: nil)
      return super unless tasks.first == "ios:device:run" && env["APP_LAUNCH_ARGS"].include?("connect")
      @calls << [:rake, dir, *tasks, env]
      [false, "[batch] Connected; dRuby pair bound\n[check] stopped after 120 s\n", 0]
    end
    r = run_darwin_only
    assert_equal "iPhone batch", darwin_failed(r)["name"]
    assert_match(/did not end within 120 s/, darwin_failed(r)["detail"])
    assert_equal "fail", r["verdict"]
  end

  def test_an_app_that_never_ends_its_batch_fails
    @ops.app_out["ios"] = ->(_lines) { "[batch] Connected; dRuby pair bound\n" }
    r = run_darwin_only
    assert_equal "iPhone batch", darwin_failed(r)["name"]
    assert_match(/no "\[batch\] end" in/, darwin_failed(r)["detail"])
  end

  def test_an_iphone_busy_in_the_hand_off_fails_it
    @ops.app_out["ios"] = lambda do |lines|
      next "[batch] #{FakeOps::APP_BUSY}\n[batch] end\n" if lines == ["joy"]
      "[batch] Connected; dRuby pair bound\n[batch] OK face=joy\n[batch] OK tell\n[batch] OK tell\n" \
        "[batch] OK feeling=own\n[batch] OK feeling=apple\n[batch] reply=やあ\n" \
        "[batch] OK selftest detail=\"<YL_actual:50,PU_actual:29>\\n\"\n[batch] end\n"
    end
    r = run_darwin_only
    assert_equal "hand-off Mac → iPhone → Mac", darwin_failed(r)["name"]
    assert_match(/iPhone: no "\[batch\] OK face=joy"/, darwin_failed(r)["detail"])
  end

  def test_a_mac_whose_connects_do_not_grow_fails_the_hand_off
    @ops.cli_out["status"] = "link=held connects=3 releases=0 last_connect_ms=1 hold_ms=10000 version=1.2.3 robot_version=1.2.3 robot_commit=aaaaaaa last_action=talk\n"
    r = run_darwin_only
    assert_equal "hand-off Mac → iPhone → Mac", darwin_failed(r)["name"]
    assert_match(/Mac connects 3 -> 3/, darwin_failed(r)["detail"])
  end

  def test_a_mac_that_does_not_get_the_robot_back_fails_the_hand_off
    faces = 0
    @ops.cli_out["face"] = lambda do |args, _env|
      faces += 1
      faces == 2 ? [8, FakeOps::BUSY[1]] : @ops.mac_cli("face", args)
    end
    r = run_darwin_only
    assert_equal "hand-off Mac → iPhone → Mac", darwin_failed(r)["name"]
    assert_match(/the Mac does not get the robot back/, darwin_failed(r)["detail"])
  end

  def items(*groups) = DEFINITION["auto"].select { |_, item| groups.include?(item["group"]) }.keys

  def test_a_deploy_the_machine_s_items_the_iphone_s_and_a_person_make_a_pass
    t = finished(checked)
    assert_equal DEPLOY_STEPS, names(t.report["deploy"])
    assert_equal items("start", "quiet", "sound"), names(t.report["auto"])
    assert_equal items("iphone"), names(t.report["iphone"])
    assert_equal DEFINITION["human"].keys.sort, t.report["human"].keys.sort
    assert_equal "pass", t.report["verdict"]
    assert_equal ROOT_SHA, t.report["root"]
  end

  def test_the_runner_has_a_body_for_each_item_of_the_definition_and_for_no_other
    t = runner
    assert_equal DEFINITION["auto"].keys.sort, [*t.auto_plan.keys, *t.iphone_plan.keys].sort
    assert_equal DEFINITION["human"].keys.sort, t.human_plan.keys.sort
  end

  def test_the_machine_s_items_alone_are_no_pass
    t = checked
    t.run_iphone
    assert_empty t.unresolved
    assert_equal "incomplete", t.report["verdict"]
  end

  def test_only_the_items_of_the_sheet_run
    t = checked(sheet: sheet("mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot/head.rb"))
    assert_not_include names(t.report["auto"]), "microphone"
    assert_not_include names(t.report["auto"]), "camera"
    assert_include names(t.report["auto"]), "calibrate"
    t.run_iphone if t.report["sheet"]["auto"].include?("iPhone batch")
    t.run_human
    assert_equal %w[servo voice talk], t.report["human"].keys
    assert_equal "pass", t.report["verdict"]
  end

  def test_a_change_that_reaches_no_robot_is_not_run_on_one
    t = deployed(sheet: sheet("README.md"))
    @ops.calls.clear
    assert_raise_message(/机上検査だけ/) { t.run_auto }
    assert_empty rakes
  end

  def test_an_item_that_fails_leaves_the_others_to_run_and_holds_back_only_what_needs_it
    @ops.cli_out["servo"] = "servo\n"
    @ops.cli_out["listen"] = "heard=はい\n"
    t = checked
    by_result = t.report["auto"]["steps"].group_by { |s| s["ok"] }.transform_values { |steps| steps.map { |s| s["name"] } }
    assert_equal ["servo detail", "silence"], by_result[false]
    assert_equal ["calibrate", "timings", "hears the Mac"], by_result[nil]
    assert_equal items("start", "quiet", "sound").size - 5, by_result[true].size
    assert_equal "fail", t.report["verdict"]
  end

  def test_an_error_of_the_check_itself_fails_its_item_only
    @ops.cli_out["remote hear"] = "<hear:on>\n"
    t = checked
    assert_match(/KeyError/, step(t.report, "microphone")["detail"])
    assert step(t.report, "torque off")["ok"]
  end

  def test_a_boot_that_fails_stops_everything
    t = deployed
    @ops.on_rake["r2p2:reset_and_capture"] = ->(_d, env) { @ops.boot_log[env["SERIAL_LOG"]] = "" }
    t.run_auto
    assert_equal [false], t.report["auto"]["steps"].select { |s| s["name"] == "boot" }.map { |s| s["ok"] }
    assert_equal [nil], t.report["auto"]["steps"].drop(2).map { |s| s["ok"] }.uniq
    assert_equal items("start", "quiet", "sound"), names(t.report["auto"])
  end

  def test_a_robot_that_is_gone_after_a_failure_stops_the_rest_and_one_that_answers_does_not
    @ops.cli_out["led"] = [1, "error: the link was lost\n"]
    @ops.cli_out["connect"] = [8, "busy: robot is held\n"]
    t = checked
    at = names(t.report["auto"]).index("led")
    assert_equal [nil], t.report["auto"]["steps"].drop(at + 1).map { |s| s["ok"] }.uniq
    assert_match(/「led」の後、robotにつながらない/, t.report["auto"]["steps"].last["detail"])
    assert_equal DeviceCheck::Runner::LINK_TRIES, clis.count(%w[connect])
  end

  def test_no_person_is_asked_while_a_failure_of_the_machine_s_items_is_open
    @ops.cli_out["led"] = [1, "error: no\n"]
    t = checked
    t.run_iphone
    @ops.calls.clear
    assert_raise_message(/受け入れ検査を始められない:\n- led: 失敗/) { t.run_human }
    assert_empty @ops.calls.select { |c| %i[prompt wait cli].include?(c[0]) }
  end

  def test_no_person_is_asked_before_every_item_of_the_sheet_has_run
    assert_raise_message(/iPhone batch: 未実施/) { checked.run_human }
    assert_raise_message(/check:autoを先に/) { deployed.run_human }
  end

  def test_a_failure_a_person_accepts_is_kept_with_the_reason_and_lets_the_check_go_on
    @ops.cli_out["servo"] = "servo\n"
    t = checked
    t.run_iphone
    assert_raise_message(/REASON=/) { t.waive("servo detail", " ") }
    assert_raise_message(/失敗: servo detail/) { t.waive("led", "理由") }
    @ops.answers = %w[n] + %w[y] * 30
    assert_raise_message(/認めなかった/) { t.waive("servo detail", "机が狭い") }
    t.waive("servo detail", "机が狭い")
    assert_empty t.unresolved
    @ops.cli_out.delete("servo")
    t.run_human
    assert_equal "pass", t.report["verdict"]
    assert_match(/## 人間が認めた失敗\n.*\| servo detail \| no detail line.*\| 机が狭い \|/m, t.markdown)
  end

  def test_a_failed_start_is_never_accepted
    @ops.fail_rake["pc:up"] = true
    assert_raise_message(/起動と接続の失敗は認められない/) { checked.waive("pc:up", "理由") }
  end

  def test_only_runs_the_named_items_again_and_shows_that_it_did
    @ops.cli_out["led"] = [1, "error: no\n"]
    t = checked
    @ops.cli_out.delete("led")
    @ops.calls.clear
    t.run_auto(only: "led")
    assert_equal [%w[led both green solid]], clis
    assert_equal [{ "ok" => false, "detail" => "stackchan led both green solid failed:\nerror: no\n" }], step(t.report, "led")["before"]
    assert_match(/\| led \| 良（2回目） \|/, t.markdown)
    assert_raise_message(/検査票に無い項目: LED/) { t.run_auto(only: "LED") }
  end

  def test_only_needs_a_start_that_went_well
    @ops.fail_rake["pc:up"] = true
    t = checked
    assert_raise_message(/pc:upが済んでいない/) { t.run_auto(only: "led") }
    @ops.fail_rake.delete("pc:up")
    t.run_auto(only: "pc:up,led")
    assert step(t.report, "led")["ok"]
  end

  def test_a_run_again_takes_back_what_a_person_accepted
    @ops.cli_out["led"] = [1, "error: no\n"]
    t = checked
    t.waive("led", "理由")
    t.run_auto(only: "led")
    assert_empty t.report["waived"]
  end

  def test_a_no_of_a_person_fails_it_with_what_was_wrong_and_r_shows_it_again
    @ops.answers = %w[r n] + %w[y] * 30
    t = checked
    t.run_iphone
    t.run_human
    assert_equal({ "answer" => "n", "seen" => "4 commands", "said" => "首が震えた" }, t.report["human"]["servo"])
    assert_equal 2, clis.count { |c| c.first(3) == %w[servo --yaw-left 40] }
    assert_equal "fail", t.report["verdict"]
    @ops.calls.clear
    t.run_human
    assert_equal "pass", t.report["verdict"]
    assert_equal 1, @ops.calls.count { |c| c[0] == :prompt }
  end

  def test_a_person_is_told_what_to_do_what_is_good_and_what_sounds_before_anything_moves
    t = checked
    t.run_iphone
    @ops.calls.clear
    t.run_human
    seen = @ops.calls.reject { |c| c[0] == :git }
    first = seen.first
    assert_equal :notice, first[0]
    DEFINITION["human"]["servo"].values_at("name", "do", "good", "sound", "end").each { |text| assert_include first[1], text }
    assert_equal [:wait, "準備ができたら"], seen[1]
  end

  def test_a_robot_that_does_not_hear_the_mac_or_goes_on_when_spoken_to_fails
    @ops.cli_out["listen"] = ->(_args, _env) { "heard=#{@ops.calls[-2][0] == :mac_says ? 'はい' : '(nothing)'}\n" }
    assert_fails "hears the Mac", /the Mac said こんにちは, the robot heard "はい"/
    @ops.cli_out["remote voice"] = VOICE
    assert_fails "stops when spoken to", /voice: want cut/
  end

  def test_a_mac_that_cannot_speak_fails_and_does_not_pass_for_a_robot_that_hears
    @ops.mute = true
    assert_fails "hears the Mac", /the Mac did not speak: no voice/
    @ops.mute = true
    assert_fails "stops when spoken to", /the Mac did not speak: no voice/
  end

  def test_a_sound_that_goes_on_after_the_stop_fails
    @ops.cli_out["remote stream"] = STREAM
    assert_fails "stop a sound", /want played_ms under 4800/
  end

  def test_an_iphone_without_a_reply_to_a_text_fails
    @ops.chat = "(none)"
    t = checked
    t.run_iphone
    assert_match(/the iPhone's chat has no reply/, failed(t.report["iphone"])["detail"])
  end

  def test_a_robot_with_another_version_or_another_app_fails
    line = @ops.status_line
    { "robot_version=1.2.3" => "robot_version=1.2.2", "robot_commit=aaaaaaa" => "robot_commit=aaaaaaa-dirty" }.each do |good, bad|
      @ops.cli_out["status"] = line.sub(good, bad)
      assert_fails "versions", /the robot (has version "1\.2\.2"|runs the app of "aaaaaaa-dirty", not of aaaaaaa)/
    end
  end

  def test_a_slow_vm_is_a_reference_and_fails_nothing
    @ops.cli_out["remote pace"] = "<pace:rounds:120,slowest_ms:101,over_100_ms:1>\n"
    t = checked
    assert_nil failed(t.report["auto"])
    assert_match(/\| tell \| 101 ms 目安の外 \| — \| 100以下 \|/, t.markdown)
  end

  def test_the_report_names_what_changed_since_the_item_last_ran
    older = { "stamp" => "20261226-1", "check" => { "steps" => [{ "name" => "led", "ok" => true, "detail" => "" }, { "name" => "play", "ok" => false, "detail" => "" }] } }
    newer = { "stamp" => "20261228-1", "auto" => { "steps" => [{ "name" => "led", "ok" => nil, "detail" => "" }], "values" => { "vm_slowest_ms" => { "tell" => 44 } } } }
    @ops.cli_out["led"] = [1, "error: no\n"]
    md = checked(earlier: [newer, older]).markdown
    assert_match(/\| led \| 良（20261226-1） \| 失敗 \|/, md)
    assert_match(/\| play \| 失敗（20261226-1） \| 良 \|/, md)
    assert_match(/\| camera \| 初めて \| 良 \|/, md)
    assert_match(/\| tell \| 48 ms \| 44 \| 100以下 \|/, md)
  end

  def test_the_report_is_kept_after_each_item
    checked
    assert_operator @kept, :>, items("start", "quiet", "sound").size
  end

  def test_the_report_says_what_was_not_run_and_the_pins
    md = checked.markdown
    assert_match(/## 未実施\n.*\| iPhone batch \| まだ流していない \|.*\| 受け入れ検査の\d+項目 \| まだ人間が見ていない \|/m, md)
    assert_match(/- stackchan-picoruby `aaaaaaa`/, md)
    assert_match(/- firmware: R2P2-ESP32 `#{FW['R2P2-ESP32'][0, 7]}`/, md)
    assert_match(/- darwin: R2P2-darwin `#{LOCK['darwin']['R2P2-darwin'][0, 7]}`/, md)
    assert_match(/\| servo \| \d\.\d{3} \|/, md)
  end

  def test_the_report_names_what_no_person_looked_at_even_when_it_passes
    md = finished(checked).markdown
    assert_match(/verdict: pass/, md)
    assert_match(/## 今回は人が見ない事（合格ではない）\n.*\| 画面の四隅のタッチ（corners） \| screen \|/m, md)
    assert_match(/\| 1\. 首（servo） \| 良い \|/, md)
  end

  def test_median
    assert_equal 2, DeviceCheck::Runner.median([3, 1, 2])
    assert_equal 2.5, DeviceCheck::Runner.median([4, 1, 2, 3])
    assert_nil DeviceCheck::Runner.median([])
  end
end
