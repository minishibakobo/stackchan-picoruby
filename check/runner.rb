require "json"
require "digest"
require "yaml"
require_relative "../lib/build_paths"
require_relative "../lib/firmware_inputs"
require_relative "../lib/flash_identity"
require_relative "sheet"
require_relative "report"
require_relative "stop"

module DeviceCheck
  class Runner
    include Report

    FAULTS = /Guru Meditation|stack overflow|LoadError|cannot load|NameError|\(\w*(?:Error|Exception)\)\s*$|task_wdt|abort\(\) was called/
    FACES = %w[neutral smile joy surprised sad angry].freeze
    SUBTITLE = "スタックチャン字幕の描画時間を測ります"
    TELL_TEXT = "こんにちは。顔が検知されて、うれしいな。"
    BOOT_CAPTURE_S = 25
    WORK_DIR = "/tmp/stackchan-picoruby-debug/check"
    MELODY = "#{WORK_DIR}/melody.wav"
    MELODY_HZ = [523, 587, 659, 698, 784, 880, 988, 1047].freeze
    NOTE_MS = 600
    PHOTO = "#{WORK_DIR}/photo.jpg"
    PROBE_SCORE = 20
    PROBE_TRIES = 20
    INTERNAL_FLOOR = 40_000
    CAMERA_INIT_MS = 1000
    BOOTS_AGAIN = 3
    TELLS = 3
    CLOSE_WAIT_S = 1
    LONG_TEXT = "ぼくはスタックチャンだよ。いまから、すこし長いお話をするね。とちゅうで話しかけてくれたら、ちゃんと止まって聞くからね。"
    CORNERS = { "左上" => [0..60, 0..60], "右上" => [259..319, 0..60],
                "右下" => [259..319, 179..239], "左下" => [0..60, 179..239] }.freeze
    TAP_FORGOTTEN_S = 5
    SHOW_S = 2
    WATCH_S = 60
    LINK_TRIES = 3
    FILTERS = [4, 3, 2].freeze
    FILTER_TELLS = 5
    EAR_AS_BEFORE = [%w[aec 0], %w[filter 4], %w[aec 1], %w[ahead 0], %w[barge 1]].freeze
    DETAIL = /<Y[LR]_actual:\d+,PU_actual:\d+>/
    STACK_FLOOR = 512
    VERIFY_TOLERANCE = 3
    PC_UP_TRIES = 6
    PC_UP_WAIT_S = 5
    RESETS = %w[r2p2:build_flash r2p2:flash_identity r2p2:reset_and_capture r2p2:reset].freeze
    FIRMWARE_WRITES = %w[r2p2:build_flash r2p2:build_flash_appmrb r2p2:flash r2p2:full_rebuild].freeze
    APP_WRITES = %w[r2p2:upload_appmrb r2p2:upload_mrb r2p2:wipe_storage].freeze

    attr_reader :report

    def initialize(lock:, root:, ops:, bundled:, sheet:, definition: DeviceCheck.definition, earlier: [], rounds: 8, stamp: "now", keep: -> {})
      @bundled = bundled
      @lock   = lock
      @root   = root
      @ops    = ops
      @sheet  = sheet
      @definition = definition
      @earlier = earlier
      @rounds = rounds
      @keep   = keep
      @may_write = []
      @report = { "stamp" => stamp, "lock" => lock, "root" => nil, "deploy" => nil, "sheet" => nil, "auto" => nil,
                  "iphone" => nil, "waived" => {}, "human" => {}, "resets" => 0, "verdict" => "incomplete" }
    end

    def firmware = @lock.fetch("firmware")
    def r2p2    = File.join(@root, "vendor", "R2P2-ESP32")
    def picoruby = File.join(r2p2, "components", "picoruby-esp32", "picoruby")
    def repos_dir = File.join(picoruby, "build", "repos", "esp32-picoruby")
    def boot_log = File.join(@root, "build", "check", "boot.log")
    def darwin_dir = File.join(@root, "vendor", "R2P2-darwin")
    def darwin_picoruby = File.join(darwin_dir, "vendor", "picoruby")
    def darwin_repos_dir = File.join(darwin_dir, "build", "repos", "host")

    def deploy_plan
      [["pin trees", -> { pin_trees }],
       ["pins hold before setup", -> { verify(aot: false) }],
       ["r2p2:setup", -> { rake("r2p2:setup") }],
       ["pins hold after setup", -> { verify(aot: true) }],
       ["r2p2:build_flash", -> { rake("r2p2:build_flash") }],
       ["pins hold after build", -> { verify(aot: true, components: true) }],
       ["app upload", -> { app_upload }],
       ["flash identity", -> { flash_identity }],
       ["boot", -> { boot }]]
    end

    def auto_plan
      { "flash identity" => -> { flash_identity },
        "boot" => -> { boot },
        "boot again" => -> { boot_again },
        "pc:up" => -> { pc_up },
        "torque on" => -> { cli!("torque", "on").tap { record_connect_ms } },
        "servo detail" => -> { detail!(cli!("servo", "--yaw-left", "50", "--pitch-up", "30", "--time", "500")) },
        "servo health" => -> { servo_health },
        "selftest detail" => -> { detail!(cli!("selftest")) },
        "calibrate" => -> { calibrate },
        "face" => -> { faces },
        "led" => -> { cli!("led", "both", "green", "solid") },
        "screen" => -> { screen },
        "camera" => -> { camera },
        "watch" => -> { watch },
        "silence" => -> { silence },
        "timings" => -> { measure },
        "chat" => -> { chat },
        "release and reconnect" => -> { release_and_reconnect },
        "tell" => -> { tell_and_time },
        "play" => -> { play },
        "look" => -> { look },
        "microphone" => -> { microphone },
        "probe cut short" => -> { probe_cut_short },
        "voice over the microphone" => -> { voice_over_microphone },
        "canceller alone" => -> { canceller_alone },
        "music over the microphone" => -> { with_ear { play } },
        "stack high-water" => -> { stack_high_water },
        "torque off" => -> { cli!("torque", "off") } }
    end

    def iphone_plan
      { "iPhone alone" => -> { app_alone },
        "iPhone batch" => -> { app_answers },
        "iPhone speaks" => -> { app_speaks },
        "iPhone look" => -> { app_looks },
        "hand-off Mac → iPhone → Mac" => -> { apple_hand_off } }
    end

    def human_plan
      { "servo" => -> { show_servo },
        "voice" => -> { tell; counts("voice").to_s },
        "talk" => -> { cli!("face", "neutral"); by_hand("始めて良い。会話が終わって静かになったら"); "last_action=#{status['last_action']}" },
        "power_on" => -> { by_hand("電源を入れ直して顔が出たら", linked: false); linked? ? "つながった" : raise(Stop, "robotにつながらない") },
        "faces" => -> { show(FACES.map { |face| ["face", face] }) },
        "led" => -> { show([%w[led left red solid], %w[led right blue solid], %w[led both green blink], %w[led both green off]]) },
        "music" => -> { play },
        "listen" => -> { listen },
        "interruption" => -> { with_ear { cli!("tell", LONG_TEXT); "voice=#{counts('voice')['state']}" } },
        "photo" => -> { camera.tap { @ops.notice("写真: #{PHOTO}") } },
        "follow" => -> { follow },
        "head" => -> { by_hand("始めて良い。3か所なでて、声が終わったら", linked: false); "人が見る" },
        "corners" => -> { corners },
        "old_tap" => -> { old_tap },
        "iphone_talk" => -> { on_the_app },
        "iphone_camera" => -> { on_the_app },
        "iphone_face" => -> { on_the_app },
        "iphone_music" => -> { on_the_app },
        "watch_app" => -> { on_the_app } }
    end

    def forget_checks
      @report.merge!("sheet" => nil, "auto" => nil, "iphone" => nil, "waived" => {}, "human" => {})
    end

    def run_auto(only: nil)
      ready_to_check!
      all = @sheet.auto.reject { |name| @sheet.group(name) == "iphone" }
      names = picked(all, only)
      @report["auto"] = { "steps" => [], "timings" => {}, "values" => {} } unless only
      raise Stop, "ONLY=はcheck:autoを一度流した後で使う" unless @report["auto"]
      starts = all.select { |name| @sheet.group(name) == "start" } - names
      bad = starts.reject { |name| step_of(name)&.fetch("ok") }
      raise Stop, "起動と接続の#{bad.join('、')}が済んでいないので、ONLY=では流せない" if bad.any?
      settled { run_items(@report["auto"], names, auto_plan) }
    end

    def run_iphone
      ready_to_check!
      names = @sheet.auto.select { |name| @sheet.group(name) == "iphone" }
      raise Stop, "この検査票にiPhoneの項目は無い" if names.empty?
      part = @report["iphone"] = { "prepare" => { "steps" => [] }, "steps" => [], "timings" => {}, "values" => {} }
      settled do
        d = part["prepare"]
        step!(d, "pin R2P2-darwin") { pin_darwin }
        BUILT_APPS.each do |platform|
          %W[#{platform}:device:lib #{platform}:gen #{platform}:device:build].each { |t| step!(d, t) { rake(t) } }
        end
        step!(d, "pin R2P2-darwin holds") { darwin_pins_hold! }
        run_items(part, names, iphone_plan)
      end
    end

    def ready_to_check!
      raise Stop, "report #{@report['stamp']} has no deploy that finished ok; run check:deploy" unless deployed?
      same_tree!
      raise Stop, "この変更はrobotにもappにも載らない。机上検査だけで良い" unless @sheet.robot?
      @report["sheet"] = @sheet.to_h.merge("root" => head(@root))
    end

    def picked(all, only)
      return all unless only
      names = only.split(",").map(&:strip)
      unknown = names - all
      raise Stop, "検査票に無い項目: #{unknown.join(', ')}。検査票の項目: #{all.join(', ')}" if unknown.any?
      all & names
    end

    def run_items(part, names, plan)
      stopped = nil
      names.each do |name|
        need = @definition["auto"][name]["needs"].to_a.find { |other| step_of(other) && !step_of(other)["ok"] }
        if stopped || need
          put(part, name, nil, stopped || "「#{need}」が通っていない", need)
          next
        end
        next if step(part, name, &plan.fetch(name))
        stopped = "「#{name}」が失敗して止まった" if @sheet.group(name) == "start"
        stopped ||= "「#{name}」の後、robotにつながらない" unless linked?
      end
    end

    def linked?
      LINK_TRIES.times do |i|
        @ops.sleep(PC_UP_WAIT_S) if i > 0
        ok, = @ops.cli(@root, "connect")
        return true if ok
      end
      false
    end

    def steps = @report.values_at("auto", "iphone").compact.flat_map { |part| part["steps"] }
    def step_of(name) = steps.find { |s| s["name"] == name }

    def put(part, name, ok, detail, because = nil)
      @report["waived"].delete(name)
      old = part["steps"].find { |s| s["name"] == name }
      fresh = { "name" => name, "ok" => ok, "detail" => detail.to_s }
      fresh["because"] = because if because
      before = [*old&.dig("before"), *(old && [old.slice("ok", "detail")])]
      fresh["before"] = before unless before.empty?
      old ? part["steps"][part["steps"].index(old)] = fresh : part["steps"] << fresh
      @keep.call
      ok
    end

    def step(part, name)
      @item = name
      put(part, name, true, yield)
    rescue Stop => e
      put(part, name, false, e.message)
    rescue StandardError => e
      put(part, name, false, "#{e.class}: #{e.message}")
    end

    def step!(part, name)
      detail = yield
      part["steps"] << { "name" => name, "ok" => true, "detail" => detail.to_s }
    rescue Stop => e
      part["steps"] << { "name" => name, "ok" => false, "detail" => e.message }
      raise
    end

    def refer(key, value)
      (@report["auto"]["values"][key] ||= {})[@item] = value.to_i if @report["auto"] && @item
    end

    def settled
      yield
    rescue Stop
      nil
    ensure
      @report["verdict"] = verdict
      @keep.call
    end

    def deployed?
      d = @report["deploy"]
      d && d["steps"].map { |s| s["name"] } - ["pins hold", "qemu gate"] == deploy_plan.map(&:first) && d["steps"].all? { |s| s["ok"] }
    end

    def wanted(kind) = @report["sheet"] ? @report["sheet"][kind] : []

    def unresolved
      wanted("auto").filter_map do |name|
        s = step_of(name)
        next "#{name}: 未実施#{"（#{s['detail']}）" if s}" if (s.nil? || s["ok"].nil?) && !excused?(s)
        "#{name}: 失敗（#{s['detail'].lines.first.to_s.strip}）" if s && s["ok"] == false && !@report["waived"].key?(name)
      end
    end

    def excused?(step)
      return false unless step && step["because"]
      @report["waived"].key?(step["because"]) || excused?(step_of(step["because"]))
    end

    def waive(name, reason)
      s = step_of(name)
      raise Stop, "失敗した項目に#{name.inspect}は無い。失敗: #{steps.select { |x| x['ok'] == false }.map { |x| x['name'] }.join(', ')}" unless s && s["ok"] == false
      raise Stop, "起動と接続の失敗は認められない。後の項目が流れていない" if @sheet.group(name) == "start"
      raise Stop, "REASON=に、認める理由を書く" if reason.to_s.strip.empty?
      raise Stop, "人間が答える端末が無い" unless @ops.tty?
      raise Stop, "人間が認めなかった" unless @ops.prompt("「#{name}」の失敗（#{s['detail'].lines.first.to_s.strip}）を認めて先へ進める", %w[y n]) == "y"
      @report["waived"][name] = { "reason" => reason.strip, "detail" => s["detail"] }
      settled {}
    end

    def verdict
      deploy_steps = @report.dig("deploy", "steps").to_a
      prepare = @report.dig("iphone", "prepare", "steps").to_a
      return "fail" if [*deploy_steps, *prepare].any? { |s| s["ok"] == false }
      return "fail" if steps.any? { |s| s["ok"] == false && !@report["waived"].key?(s["name"]) }
      answers = wanted("human").map { |key| @report["human"].dig(key, "answer") }
      return "fail" if answers.include?("n")
      deployed? && @report["sheet"] && unresolved.empty? && answers.all?("y") ? "pass" : "incomplete"
    end

    def run_human(only: nil)
      raise Stop, "report #{@report['stamp']}に自動検査の結果が無い。check:autoを先に流す" unless @report["sheet"]
      same_tree!
      left = unresolved
      raise Stop, "自動検査に解決していない項目があるので、受け入れ検査を始められない:\n#{left.map { |line| "- #{line}" }.join("\n")}" if left.any?
      raise Stop, "人間が答える端末が無い" unless @ops.tty?
      open = wanted("human").reject { |key| @report["human"].dig(key, "answer") == "y" }
      keys = only ? picked(wanted("human"), only) : open
      @item = nil
      settled do
        keys.each do |key|
          @report["human"][key] = asked(key)
          @keep.call
        end
        cli!("torque", "off")
      end
    end

    def asked(key)
      item = @definition["human"].fetch(key)
      loop do
        @ops.notice("#{@sheet.number(key)}. #{key}\n  する事: #{item['do']}\n  こうなれば良い: #{item['good']}\n  鳴る音: #{item['sound']}")
        @ops.wait("準備ができたら")
        seen = begin
          human_plan.fetch(key).call
        rescue Stop => e
          "機械の側の失敗: #{e.message.lines.first.to_s.strip}"
        end
        @ops.notice("機械が読んだ値: #{seen}")
        answer = @ops.prompt("「#{item['good']}」", %w[y n r])
        next if answer == "r"
        return { "answer" => answer, "seen" => seen, "said" => (@ops.ask("だめだった事") if answer == "n") }.compact
      end
    end

    def by_hand(text, linked: true)
      @ops.wait(text) { cli!("remote", "screen") if linked }
    end

    def show(commands)
      commands.each do |command|
        cli!(*command)
        @ops.sleep(SHOW_S)
      end
      "#{commands.size} commands"
    end

    def show_servo
      cli!("torque", "on")
      show([%w[--yaw-left 40], %w[--yaw-right 40], %w[--yaw-right 0 --pitch-up 30], %w[--yaw-right 0 --pitch-up 0]].map { |to| ["servo", *to, "--time", "800"] })
    end

    def listen
      heard = cli!("listen")[/^heard=(.*)$/, 1].to_s.strip
      @ops.notice("聞き取った文: #{heard}")
      "heard=#{heard}"
    end

    def follow
      cli!("torque", "on")
      cli!("watch", WATCH_S.to_s)
      by_hand("始めて良い。見終わったら")
      counts("camera").to_s
    ensure
      @ops.cli(@root, "watch", "off")
    end

    def corners
      cli!("face", "neutral")
      CORNERS.map do |name, (across, down)|
        before = counts("screen")["taps"].to_i
        by_hand("画面の#{name}の隅を1回押したら")
        got = counts("screen")
        x, y = got.values_at("x", "y").map(&:to_i)
        said = if got["taps"].to_i == before then "押された事が分からなかった"
               else across.cover?(x) && down.cover?(y) ? "合っている" : "違う場所（#{x},#{y}）と読んだ"
               end
        @ops.notice("#{name}: #{said}")
        "#{name}=#{said}"
      end.join(" ")
    end

    def old_tap
      let_go!
      by_hand("画面を1回タップしたら", linked: false)
      @ops.sleep(TAP_FORGOTTEN_S)
      cli!("face", "joy")
      @ops.sleep(SHOW_S)
      "microphone=#{counts('hear')['state']}"
    end

    def on_the_app
      let_go!
      by_hand("始めて良い。終わってappを閉じたら", linked: false)
      "人が見る"
    end

    def let_go!
      @ops.sleep(quiet)
      raise Stop, "the robot did not let go of the Mac within #{quiet} s" if status["ble_connected"] == "true"
    end

    def deploy
      raise Stop, "report #{@report['stamp']} already has a deploy; one report is one firmware" if @report["deploy"]
      d = @report["deploy"] = { "lock_digest" => lock_digest, "steps" => [] }
      forget_checks
      settled do
        @may_write = FIRMWARE_WRITES
        deploy_plan.each { |name, body| step!(d, name, &body) }
      ensure
        @may_write = []
      end
    end

    def upload_app
      names = deploy_plan.map(&:first)
      at = names.index("app upload")
      d = @report["deploy"]
      firmware_ok = d && d["steps"].first(at).map { |s| s["name"] } == names.first(at) && d["steps"].first(at).all? { |s| s["ok"] }
      raise Stop, "report #{@report['stamp']} has no firmware deploy that finished ok; run check:deploy" unless firmware_ok
      same_tree!(app: false)
      d["steps"].slice!(at..)
      forget_checks
      settled do
        step!(d, "pins hold") { verify(aot: true, root: false, components: true) }
        step!(d, "qemu gate") { rake("r2p2:qemu_check", env: { "QEMU_PROBE_APP" => firmware.fetch("app") }) }
        deploy_plan.drop(at).each { |name, body| step!(d, name, &body) }
      end
    end

    def app_upload
      allowed = @may_write
      @may_write = allowed + APP_WRITES
      clean!(@root, *app_inputs)
      @report["deploy"]["app_root"] = head(@root)
      rake("r2p2:upload_appmrb", env: { "SRC" => firmware.fetch("app") })
    ensure
      @may_write = allowed
    end

    def lock_digest = Digest::SHA256.hexdigest(JSON.generate(@lock.fetch("firmware")))

    def app_inputs = [firmware.fetch("app"), *@bundled]

    def same_tree!(app: true)
      raise Stop, "the firmware pins in check/lock.yml differ from the ones report #{@report['stamp']} deployed" unless @report["deploy"]["lock_digest"] == lock_digest
      built = @report["root"]
      moved = moved_since(built, FirmwareInputs::PATHS)
      raise Stop, "#{moved.join(', ')} differ from #{built[0, 7]}, which the deploy built; that is another firmware and another report" unless moved.empty?
      return unless app
      sent = @report["deploy"]["app_root"] || built
      moved = moved_since(sent, app_inputs)
      raise Stop, "#{moved.join(', ')} differ from #{sent[0, 7]}, which the board runs; run check:app" unless moved.empty?
    end

    def moved_since(commit, paths)
      clean!(@root, *paths)
      paths.reject { |path| tree(commit, path) == tree("HEAD", path) }
    end

    def tree(commit, path)
      ok, out, = @ops.git(@root, "rev-parse", "#{commit}:#{path}")
      ok ? out.strip : nil
    end

    def pin_darwin
      lock = @lock.fetch("darwin")
      checkout(darwin_dir, lock.fetch("R2P2-darwin"))
      checkout(darwin_picoruby, lock.fetch("picoruby"))
      git!(darwin_picoruby, "submodule", "update", "--init", "--recursive")
      lock.fetch("repos", {}).each { |name, want| pin_cache(name, want, darwin_repos_dir) }
      "R2P2-darwin #{lock['R2P2-darwin'][0, 7]}, picoruby #{lock['picoruby'][0, 7]}"
    end

    def darwin_pins_hold!
      lock = @lock.fetch("darwin")
      head_is!(darwin_dir, lock.fetch("R2P2-darwin"))
      head_is!(darwin_picoruby, lock.fetch("picoruby"))
      lock.fetch("repos", {}).each { |name, want| head_is!(File.join(darwin_repos_dir, name), want) }
    end

    BUILT_APPS = %w[ios watchos].freeze
    APP_CONNECTED = "[batch] Connected; dRuby pair bound"
    APP_END = "[batch] end"
    APP_BATCH_LIMIT_S = 120
    STOPPED_MARK = "[check] stopped after"
    APP_WANTS = [APP_CONNECTED, "[batch] OK face=joy"].freeze
    APP_SPEAKS = "connect;tell こんにちは。;tell いい天気だね。;feeling;feeling"
    APP_SPEAKS_WANTS = [APP_CONNECTED, "[batch] OK tell", "[batch] OK feeling=own", "[batch] OK feeling=apple"].freeze

    def app_answers
      @ops.sleep(quiet)
      out, = app_batch!("connect;joy;selftest")
      APP_WANTS.each { |line| want!(out, line) }
      detail = out.lines.find { |l| l.start_with?("[batch] OK selftest detail=") }.to_s[DETAIL]
      raise Stop, "iPhone: no selftest detail in #{out.inspect}" unless detail
      detail
    end

    def app_alone
      out, = app_batch!("feeling;feeling;status")
      ["[batch] OK feeling=own", "[batch] OK feeling=apple"].each { |line| want!(out, line) }
      raise Stop, "iPhone: the app took the robot: #{out.inspect}" unless out.include?("[batch] link=released")
      "switched twice, link=released"
    end

    def app_speaks
      @ops.sleep(quiet)
      out, t = app_batch!(APP_SPEAKS)
      APP_SPEAKS_WANTS.each { |line| want!(out, line) }
      told = out.lines.count { |l| l.strip == "[batch] OK tell" }
      raise Stop, "iPhone: #{told} of 2 sentences were spoken: #{out.inspect}" unless told == 2
      format("2 sentences, Feeling on and off, %.1f s", t)
    end

    def app_looks
      @ops.sleep(quiet)
      out, t = app_batch!("connect;look")
      reply = out[/^\[batch\] reply=(.*)$/, 1].to_s.strip
      raise Stop, "the iPhone's look has no reply: #{out.inspect}" if reply.empty? || reply == "(none)"
      format("reply=%s, %.1f s", reply, t)
    end

    def app_batch!(lines)
      t0 = @ops.now
      ok, out, = run_rake(["ios:device:run"],
                          { "APP_CONSOLE" => "1", "APP_LAUNCH_ARGS" => "-StackchanBatch \"#{lines}\"" },
                          APP_BATCH_LIMIT_S)
      t = @ops.now - t0
      raise Stop, "iPhone: the batch did not end within #{APP_BATCH_LIMIT_S} s:\n#{out.to_s.lines.last(20).join}" if !ok && out.to_s.include?(STOPPED_MARK)
      raise Stop, "iPhone: ios:device:run failed:\n#{out.to_s.lines.last(20).join}" unless ok
      want!(out, APP_END)
      [out, t]
    end

    def want!(out, line)
      return if out.to_s.lines.map(&:strip).include?(line)
      raise Stop, "iPhone: no #{line.inspect} in #{out.inspect}"
    end

    def apple_hand_off
      @ops.sleep(quiet)
      cli!("face", "neutral")
      c0 = status["connects"].to_i
      @ops.sleep(quiet)
      out, ti = app_batch!("joy")
      want!(out, "[batch] OK face=joy")
      @ops.sleep(quiet)
      tm = face!("neutral", {}, "the Mac does not get the robot back")
      c1 = status["connects"].to_i
      raise Stop, "Mac connects #{c0} -> #{c1}; want more than #{c0}" unless c1 > c0
      { "hand-off iPhone" => ti, "hand-off Mac" => tm }.each { |k, v| (@report["iphone"]["timings"][k] ||= []) << v }
      format("iPhone %.2f s, Mac %.2f s", ti, tm)
    end

    def pin_trees
      root = head(@root)
      raise Stop, "#{@root} has no HEAD" unless root
      @report["root"] = root
      clean!(@root)
      checkout(r2p2, firmware.fetch("R2P2-ESP32"))
      git!(r2p2, "submodule", "update", "--init", "--recursive")
      firmware.fetch("repos").each { |name, want| pin_cache(name, want) }
      darwin = pin_darwin
      "stackchan-picoruby #{root[0, 7]}, R2P2-ESP32 #{firmware['R2P2-ESP32'][0, 7]}, " \
        "#{firmware['repos'].size} cached gems, #{darwin}"
    end

    def pin_cache(name, want, under = repos_dir)
      dir = File.join(under, name)
      if @ops.exist?(dir)
        have = head(dir)
        return if have == want
        @ops.git(dir, "branch", "keep-#{have}", "HEAD") if have
      else
        git!(@root, "init", "--quiet", dir)
        git!(dir, "remote", "add", "origin", "https://github.com/minishibakobo/#{name}.git")
      end
      git!(dir, "fetch", "--quiet", "--depth", "1", "origin", want)
      git!(dir, "checkout", "--quiet", "--detach", want)
    end

    def verify(aot:, root: true, components: false)
      if root
        head_is!(@root, @report["root"])
        clean!(@root)
      end
      head_is!(r2p2, firmware.fetch("R2P2-ESP32"))
      clean!(r2p2)
      head_is!(picoruby, firmware.fetch("picoruby"))
      firmware.fetch("repos").each { |name, want| head_is!(File.join(repos_dir, name), want) }
      firmware.fetch("aot", {}).each { |name, want| head_is!(File.join(@root, "build", "aot", name), want) } if aot
      components_are_locked! if components
      "all pins hold"
    end

    def components_are_locked!
      taken = YAML.safe_load(@ops.read(File.join(r2p2, "dependencies.lock")).to_s) || {}
      firmware.fetch("components", {}).each do |name, want|
        have = taken.dig("dependencies", name).to_h.slice("version", "component_hash")
        raise Stop, "the build took #{name} #{have.inspect}, lock says #{want.inspect}" unless have == want
      end
    end

    def checkout(dir, sha)
      git!(dir, "fetch", "--quiet", "origin", sha)
      git!(dir, "checkout", "--quiet", "--detach", sha)
      head_is!(dir, sha)
    end

    def head(dir)
      ok, out, = @ops.git(dir, "rev-parse", "HEAD")
      ok ? out.strip : nil
    end

    def head_is!(dir, want)
      have = head(dir)
      raise Stop, "#{dir} is at #{have.inspect}, lock says #{want}" unless have == want
      want[0, 7]
    end

    def clean!(dir, *paths)
      out = git!(dir, "status", "--porcelain", "--untracked-files=no", *(["--", *paths] unless paths.empty?))
      raise Stop, "#{dir} has local changes:\n#{out}" unless out.strip.empty?
    end

    def flash_identity
      id = FlashIdentity.parse(rake_out("r2p2:flash_identity"))
      storage = id["partitions"].dig("storage", "offset")
      raise Stop, "flash has storage at #{storage.inspect}, not #{STORAGE_OFFSET}" unless storage == STORAGE_OFFSET
      version = id["app_version"]
      sha = FlashIdentity.sha_of(version)
      unless sha && firmware.fetch("R2P2-ESP32").start_with?(sha)
        raise Stop, "flash App version #{version.inspect} is not R2P2-ESP32 #{firmware['R2P2-ESP32'][0, 7]}"
      end
      "App version #{version}, storage #{storage}"
    end

    def boot
      rake("r2p2:reset_and_capture", env: { "SERIAL_LOG" => boot_log, "DURATION" => BOOT_CAPTURE_S.to_s })
      text = @ops.read(boot_log).to_s.encode("UTF-8", invalid: :replace, undef: :replace)
      fault = text[FAULTS]
      raise Stop, "boot log shows #{fault.inspect} (#{boot_log})" if fault
      missing = firmware.fetch("boot_markers").reject { |m| text.include?(m) }
      raise Stop, "boot log lacks #{missing.inspect} (#{boot_log})" unless missing.empty?
      rake("r2p2:reset")
      "#{firmware['boot_markers'].size} markers, no fault"
    end

    def boot_again
      BOOTS_AGAIN.times { boot }
      "#{BOOTS_AGAIN} boots, no fault"
    end

    def pc_up
      t0 = @ops.now
      PC_UP_TRIES.times do |i|
        ok, out, = run_rake(["pc:up"], {})
        return format("up after %d tries, %.1f s", i + 1, @ops.now - t0) if ok
        raise Stop, "pc:up failed #{PC_UP_TRIES} times:\n#{out.to_s.lines.last(20).join}" if i + 1 == PC_UP_TRIES
        @ops.sleep(PC_UP_WAIT_S)
      end
    end

    def detail!(out)
      raise Stop, "no detail line in #{out.inspect}; servo health: #{servo_health}" unless out =~ DETAIL
      out[DETAIL]
    end

    def tell
      out = cli!("tell", TELL_TEXT)
      raise Stop, "no `OK tell` in #{out.inspect}" unless out.include?("OK tell")
    end

    def tell_and_time
      counts("pace")
      tell
      refer("vm_slowest_ms", counts("pace")["slowest_ms"])
      "spoken"
    end

    def faces
      FACES.each { |face| face!(face, {}, "face #{face} failed") }
      "#{FACES.size} faces"
    end

    def screen
      got = counts("screen")
      holds!("screen", got, "reads" => got["reads"].to_i > 0, "fails:0" => got["fails"] == "0")
      "#{got['reads']} reads, none failed"
    end

    def watch
      raise Stop, "the camera did not start" unless cli!("watch", WATCH_S.to_s).include?("OK watch=")
      @ops.sleep(SHOW_S)
      first = counts("camera")
      @ops.sleep(SHOW_S)
      later = counts("camera")
      holds!("camera", later, "on" => later["state"] == "on", "error:none" => later["error"] == "none", "more frames than #{first['frames']}" => later["frames"].to_i > first["frames"].to_i)
      cli!("watch", "off")
      @ops.sleep(SHOW_S)
      ended = counts("camera")
      holds!("camera", ended, "off" => ended["state"] == "off")
      "#{later['frames'].to_i - first['frames'].to_i} frames in #{SHOW_S} s, then off"
    ensure
      @ops.cli(@root, "watch", "off")
    end

    def chat
      _, out, _, code = @ops.cli(@root, "chat", "こんにちは", "--no-speak")
      reply = out.to_s[/^reply=(.*)$/, 1].to_s.strip
      if code != 0 || reply.empty? || reply == "(none)" || reply.start_with?("stub返答:")
        raise Stop, "chat exit #{code}; want a reply from the real model:\n#{out}"
      end
      "reply=#{reply}"
    end

    def voice_over_microphone
      with_ear do
        before = counts("hear")
        counts("pace")
        TELLS.times do
          tell
          voice = counts("voice")
          raise Stop, "someone spoke, or the robot took its own voice for one: #{voice}" if voice["state"] == "cut"
          holds!("voice", voice, "done" => voice["state"] == "done", "late:0" => voice["late"] == "0")
        end
        refer("vm_slowest_ms", counts("pace")["slowest_ms"])
        hear = counts("hear")
        %w[wait_ms_max internal_least].each { |key| refer(key, hear[key]) }
        holds!("hear", hear, "aec:1" => hear["aec"] == "1", "aec_us_max over 0" => hear["aec_us_max"].to_i > 0,
                             "ear_drop of #{before['ear_drop']}" => hear["ear_drop"] == before["ear_drop"],
                             "internal_least of #{INTERNAL_FLOOR}" => hear["internal_least"].to_i >= INTERNAL_FLOOR,
                             "raised:0" => hear["raised"] == "0")
        "#{TELLS} times, none late, cut or dropped"
      end
    end

    def counts(name)
      out = cli!("remote", name)
      body = out[/<#{name}:(.*)>/, 1]
      raise Stop, "no `<#{name}:` line in #{out.inspect}" unless body
      body.split(",").to_h { |pair| k, v = pair.split(":", 2); v ? [k, v] : ["state", k] }
    end

    def holds!(name, got, wants)
      wrong = wants.reject { |_, ok| ok }.keys
      raise Stop, "#{name}: want #{wrong.join(', ')}; got #{got}" unless wrong.empty?
    end

    def melody
      rate = 8000
      samples = MELODY_HZ.flat_map do |hz|
        Array.new(rate * NOTE_MS / 1000) { |i| (20_000 * Math.sin(2 * Math::PI * hz * i / rate)).round }
      end
      pcm = samples.pack("s<*")
      "RIFF".b + [36 + pcm.bytesize].pack("V") + "WAVEfmt " + [16, 1, 1, rate, rate * 2, 2, 16].pack("VvvVVvv") +
        "data" + [pcm.bytesize].pack("V") + pcm
    end

    def play
      @ops.write(MELODY, melody)
      out = cli!("play", MELODY, "melody")
      raise Stop, "no `OK play` in #{out.inspect}" unless out.include?("OK play=")
      got = counts("stream")
      length = MELODY_HZ.size * NOTE_MS
      holds!("stream", got, "idle" => got["state"] == "idle", "late:0" => got["late"] == "0", "gone:0" => got["gone"] == "0",
                            "cut:0" => got["cut"] == "0", "played_ms of #{length}" => got["played_ms"].to_i >= length)
      "#{got['played_ms']} ms, none late"
    end

    def with_ear
      raise Stop, "the robot did not open its microphone" unless cli!("remote", "hear_open").strip == "true"
      yield
    ensure
      @ops.cli(@root, "remote", "hear_stop")
    end

    def microphone
      with_ear do
        delay = counts("hear").fetch("delay")
        raise Stop, "the robot did not start its probe" unless cli!("remote", "hear_probe").strip == "true"
        got = probed
        cli!("remote", "hear_set", "delay", delay)
        holds!("hear", got, "probe of #{PROBE_SCORE}" => got["probe"].to_i >= PROBE_SCORE, "isr_core:1" => got["isr_core"] == "1",
                            "starved:0" => got["starved"] == "0")
        "it hears its own noise: score #{got['probe']}, delay #{got['delay']}"
      end
    end

    def probe_cut_short
      raised = counts("hear")["raised"]
      with_ear { cli!("remote", "hear_probe") }
      got = counts("hear")
      PROBE_TRIES.times do
        break unless got["state"] == "probing"
        @ops.sleep(CLOSE_WAIT_S)
        got = counts("hear")
      end
      holds!("hear", got, "off" => got["state"] == "off", "probe:-1" => got["probe"] == "-1", "raised of #{raised}" => got["raised"] == raised)
      "the microphone shut in the middle of its probe, nothing raised"
    end

    def probed
      PROBE_TRIES.times do
        got = counts("hear")
        return got unless got["state"] == "probing"
        @ops.sleep(1)
      end
      raise Stop, "the probe did not end within #{PROBE_TRIES} s"
    end

    def overheard(text)
      raise Stop, "the robot did not start to speak" unless cli!("remote", "say", text).strip == "true"
      readings = []
      readings << counts("hear") while cli!("remote", "sounding").strip == "true"
      readings
    end

    def canceller_alone
      with_ear do
        cli!("remote", "hear_set", "ahead", "1")
        counts("pace")
        readings = overheard(LONG_TEXT)
        pace = counts("pace")
        refer("vm_slowest_ms", pace["slowest_ms"])
        refer("canceller_us_max", readings.map { |r| r["aec_us_max"].to_i }.max)
        "aec_us #{self.class.median(readings.map { |r| r['aec_us'].to_i })}, most #{readings.map { |r| r['aec_us_max'].to_i }.max}; " \
          "the VM's slowest round behind it #{pace['slowest_ms']} ms"
      ensure
        @ops.cli(@root, "remote", "hear_set", "ahead", "0")
      end
    end

    def compare_filters
      raise Stop, "report #{@report['stamp']} has no deploy that finished ok; run check:deploy" unless deployed?
      @report["filters"] = FILTERS.map { |filter| with_filter(filter) }
      @report
    end

    def with_filter(filter)
      with_ear do
        [%w[aec 0], ["filter", filter.to_s], %w[aec 1], %w[ahead 1], %w[barge 0]].each { |pair| cli!("remote", "hear_set", *pair) }
        overheard(LONG_TEXT)
        readings = overheard(LONG_TEXT)
        [%w[ahead 0], %w[barge 1]].each { |pair| cli!("remote", "hear_set", *pair) }
        cuts = Array.new(FILTER_TELLS) do
          tell
          counts("voice")["state"]
        end.count("cut")
        left = readings.select { |r| r["r"].to_i > 0 }.map { |r| r["e"].to_i * 100 / r["r"].to_i }
        { "filter" => filter, "aec_us" => self.class.median(readings.map { |r| r["aec_us"].to_i }),
          "aec_us_max" => readings.map { |r| r["aec_us_max"].to_i }.max, "left_percent" => self.class.median(left), "own_cuts" => cuts }
      ensure
        EAR_AS_BEFORE.each { |pair| @ops.cli(@root, "remote", "hear_set", *pair) }
      end
    end

    def silence
      heard = cli!("listen")[/^heard=(.*)$/, 1].to_s.strip
      raise Stop, "nobody was to speak, the robot heard #{heard.inspect}" unless heard == "(nothing)"
      "nothing heard in a quiet room"
    end

    def look
      connects = status["connects"]
      replies = ["look first", "look again"].map do |name|
        ok, out, seconds = @ops.cli(@root, "look")
        raise Stop, "#{name}: stackchan look failed:\n#{out}" unless ok
        reply = out[/^reply=(.*)$/, 1].to_s.strip
        raise Stop, "#{name} has no reply: #{reply.inspect}" if reply.empty? || reply == "(none)"
        (@report["auto"]["timings"][name] ||= []) << seconds
        reply
      end
      after = status["connects"]
      raise Stop, "the link was lost while the photos were read: connects #{connects} -> #{after}" unless connects == after
      "reply=#{replies.first}"
    end

    def camera
      out = cli!("photo", PHOTO)
      bytes = out[/^OK photo=.* bytes=(\d+)$/, 1].to_i
      jpeg = @ops.read(PHOTO).to_s.b
      whole = bytes > 0 && jpeg.bytesize == bytes && jpeg.start_with?("\xFF\xD8".b) && jpeg.end_with?("\xFF\xD9".b)
      raise Stop, "#{PHOTO} is not the whole JPEG of #{out.inspect}: #{jpeg.bytesize} bytes" unless whole
      got = counts("camera")
      holds!("camera", got, "error:none" => got["error"] == "none", "init_ms under #{CAMERA_INIT_MS}" => got["init_ms"].to_i.between?(1, CAMERA_INIT_MS - 1))
      refer("camera_init_ms", got["init_ms"])
      "#{bytes} bytes, init_ms #{got['init_ms']}"
    end

    def servo_health
      _, out, = @ops.cli(@root, "remote", "servo_health")
      out.to_s.strip
    end

    def record_connect_ms
      ms = status["last_connect_ms"]
      (@report["auto"]["timings"]["connect ms"] ||= []) << ms.to_i if ms
    end

    def stack_high_water
      out = cli!("remote", "stack_free")
      free = out[/<stack_free:(\d+)>/, 1]
      raise Stop, "no stack reading in #{out.inspect}" unless free
      refer("stack_free", free)
      raise Stop, "#{free} B free, below #{STACK_FLOOR} B" if free.to_i < STACK_FLOOR
      "#{free} B free"
    end

    def measure
      t = @report["auto"]["timings"]
      @rounds.times { (t["servo"] ||= []) << timed!("servo", "--yaw-left", "30", "--pitch-up", "10", "--time", "300") }
      @rounds.times { |i| (t["face"] ||= []) << timed!("face", FACES[i % FACES.size]) }
      @rounds.times { (t["led"] ||= []) << timed!("led", "both", "red", "solid") }
      @rounds.times { (t["text"] ||= []) << timed!("remote", "text", SUBTITLE) }
      "#{t.size} series"
    end

    def quiet = @quiet ||= quiet_wait_s

    def quiet_wait_s
      app = File.join(@root, firmware.fetch("app"))
      release_after = @ops.read(app).to_s[/release_after\s+([\d_]+)/, 1]
      raise Stop, "no `release_after` in #{app}" unless release_after
      hold = status["hold_ms"].to_s
      raise Stop, "`stackchan status` has no hold_ms" unless hold.match?(/\A\d+\z/)
      (hold.to_i + release_after.delete("_").to_i) / 1000 + 5
    end

    def status
      out = cli!("status")
      line = out.lines.find { |l| l.start_with?("link=") }
      raise Stop, "no `link=` line in #{out.inspect}" unless line
      line.split.to_h { |kv| k, v = kv.split("=", 2); [k, v.to_s] }
    end

    def calibrate
      _, out, _, code = @ops.cli(@root, "calibrate", "--no-torque-toggle", "--format", "json", "--samples", "3", stdin: "\n" * 5)
      raise Stop, "calibrate exit #{code}:\n#{out}" unless code == 0
      last = out.lines.map(&:strip).reject(&:empty?).last.to_s
      json = begin
        JSON.parse(last)
      rescue JSON::ParserError
        nil
      end
      raise Stop, "the last line is not a JSON object: #{last.inspect}" unless json.is_a?(Hash)
      yz = json["servo_yaw_zero"]
      pz = json["servo_pitch_zero"]
      raise Stop, "zeros are not Integers: #{last}" unless yz.is_a?(Integer) && pz.is_a?(Integer)
      fv = json["forward_verify"].is_a?(Hash) ? json["forward_verify"] : {}
      deltas = [fv["yaw_delta"], fv["pitch_delta"]]
      unless deltas.all? { |d| d.is_a?(Integer) && d.abs <= VERIFY_TOLERANCE }
        raise Stop, "forward_verify #{fv.inspect} is not within #{VERIFY_TOLERANCE}"
      end
      "yaw_zero #{yz}, pitch_zero #{pz}, verify delta #{deltas.join('/')}"
    end

    def release_and_reconnect
      cli!("face", "neutral")
      c0 = status["connects"].to_i
      @ops.sleep(quiet)
      raise Stop, "the robot did not let go of the Mac within #{quiet} s" unless status["link"] == "released"
      t = face!("joy", {}, "face joy after the release failed")
      c1 = status["connects"].to_i
      raise Stop, "connects #{c0} -> #{c1}, want #{c0 + 1}" unless c1 == c0 + 1
      (@report["auto"]["timings"]["release and reconnect"] ||= []) << t
      format("the robot let go, reconnect + face %.2f s", t)
    end

    def face!(face, env, why)
      ok, out, t, code = @ops.cli(@root, "face", face, env: env)
      raise Stop, "#{why}: exit #{code}\n#{out}" unless ok && out.include?("OK face=")
      t
    end

    def git!(dir, *args)
      ok, out, = @ops.git(dir, *args)
      raise Stop, "git -C #{dir} #{args.join(' ')} failed:\n#{out}" unless ok
      out
    end

    def run_rake(tasks, env, limit = nil)
      task = tasks.first
      if (FIRMWARE_WRITES + APP_WRITES).include?(task) && !@may_write.include?(task)
        raise Stop, "#{task} writes flash; the firmware only in check:deploy, the app only in its app upload or check:app"
      end
      @report["resets"] += 1 if RESETS.include?(task)
      return @ops.rake(@root, *tasks, env: env) unless limit
      @ops.rake(@root, *tasks, env: env, limit: limit)
    end

    def rake(*tasks, env: {})
      rake_out(*tasks, env: env)
      "ok"
    end

    def rake_out(*tasks, env: {})
      ok, out, = run_rake(tasks, env)
      raise Stop, "picorake #{tasks.join(' ')} failed in #{@root}:\n#{out.to_s.lines.last(20).join}" unless ok
      out.to_s
    end

    def cli!(*args)
      ok, out, = @ops.cli(@root, *args)
      raise Stop, "stackchan #{args.join(' ')} failed:\n#{out}" unless ok
      out
    end

    def timed!(*args)
      ok, out, seconds = @ops.cli(@root, *args)
      raise Stop, "stackchan #{args.join(' ')} failed while timing:\n#{out}" unless ok
      seconds
    end

    def self.median(xs)
      s = xs.sort
      n = s.size
      return nil if n.zero?
      n.odd? ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2.0
    end

  end
end
