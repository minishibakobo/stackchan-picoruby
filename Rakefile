require "#{__dir__}/lib/build_paths"

R2P2_ESP32_REPO = ENV["R2P2_ESP32_REPO"] || "https://github.com/picoruby/R2P2-ESP32.git"
R2P2_ESP32_REF  = ENV["R2P2_ESP32_REF"]  || "bdb575aeeb61292dfe5a0b007968599a63700b90"

R2P2_DARWIN_REPO = ENV["R2P2_DARWIN_REPO"] || "https://github.com/minishibakobo/R2P2-darwin.git"
R2P2_DARWIN_REF  = ENV["R2P2_DARWIN_REF"]  || "main"
R2P2_DARWIN_ROOT = File.expand_path("vendor/R2P2-darwin", __dir__)
DARWIN_PICORUBY_REPO = ENV["PICORUBY_REPO"] || "https://github.com/picoruby/picoruby.git"
DARWIN_PICORUBY_REF  = ENV["PICORUBY_REF"]  || "09dbb9d040f47916896aae265a44b62241381e14"

FOUNDATION_MODEL_REPO   = ENV["PICORUBY_FOUNDATION_MODEL_REPO"] || "https://github.com/minishibakobo/picoruby-foundation-model.git"
FOUNDATION_MODEL_REF    = ENV["PICORUBY_FOUNDATION_MODEL_REF"]  || "main"
FOUNDATION_MODEL_GEMDIR = ENV["PICORUBY_FOUNDATION_MODEL_GEMDIR"] || File.expand_path("vendor/picoruby-foundation-model", __dir__)

VISION_REPO   = ENV["PICORUBY_VISION_REPO"]   || "https://github.com/minishibakobo/picoruby-vision.git"
VISION_REF    = ENV["PICORUBY_VISION_REF"]    || "main"
VISION_GEMDIR = ENV["PICORUBY_VISION_GEMDIR"] || File.expand_path("vendor/picoruby-vision", __dir__)

APPLE_VERSION = File.read(File.expand_path("VERSION", __dir__)).strip.delete_suffix("-dev")

namespace :vendor do
  desc "Fetch the vendored build trees (bin/picorake has fetched R2P2-ESP32 to run at all; R2P2-darwin, picoruby-foundation-model, picoruby-vision)"
  task setup: ["vendor:r2p2_darwin:setup", "vendor:foundation_model:setup", "vendor:vision:setup"]

  namespace :foundation_model do
    desc "Clone PICORUBY_FOUNDATION_MODEL_REPO@REF into PICORUBY_FOUNDATION_MODEL_GEMDIR for the iOS VM and app (skip if present)"
    task :setup do
      sh "git", "clone", "--branch", FOUNDATION_MODEL_REF, FOUNDATION_MODEL_REPO, FOUNDATION_MODEL_GEMDIR unless Dir.exist?(FOUNDATION_MODEL_GEMDIR)
    end
  end

  namespace :vision do
    desc "Clone PICORUBY_VISION_REPO@REF into PICORUBY_VISION_GEMDIR for the iOS VM and app (skip if present)"
    task :setup do
      sh "git", "clone", "--branch", VISION_REF, VISION_REPO, VISION_GEMDIR unless Dir.exist?(VISION_GEMDIR)
    end
  end

  namespace :r2p2_darwin do
    desc "Clone R2P2_DARWIN_REPO@R2P2_DARWIN_REF into vendor/R2P2-darwin and fetch its picoruby"
    task :setup do
      sh "git", "clone", "--branch", R2P2_DARWIN_REF, R2P2_DARWIN_REPO, R2P2_DARWIN_ROOT unless Dir.exist?(R2P2_DARWIN_ROOT)
      picoruby = File.join(R2P2_DARWIN_ROOT, "vendor", "picoruby")
      unless Dir.exist?(picoruby)
        sh "git", "clone", "--filter=blob:none", "--no-checkout", DARWIN_PICORUBY_REPO, "#{picoruby}.part"
        sh "git", "-C", "#{picoruby}.part", "checkout", "-q", DARWIN_PICORUBY_REF
        sh "git", "-C", "#{picoruby}.part", "submodule", "update", "--init", "--recursive", "--filter=blob:none", "--jobs", "8"
        sh "mv", "#{picoruby}.part", picoruby
      end
      sh "rake", "-C", R2P2_DARWIN_ROOT, "setup"
    end
  end
end

PICORUBY_BUILD = File.expand_path("tools/picoruby_build.sh", __dir__)
PICORUBY_VM = File.join(PICORUBY_ROOT, "build", "host-picotest", "bin", "picoruby")

def run(*argv)
  $stdout.flush
  pid = fork { exec(*argv) }
  _, status = Process.wait2(pid)
  raise "Command failed with status (#{status.exitstatus}): #{argv.join(' ')}" unless status.success?
end

def tool_argv(script, name)
  ["bundle", "exec", "ruby", File.expand_path("tools/#{script}.rb", __dir__), name]
end

def tool(script, name)
  run(*tool_argv(script, name))
end

namespace :rigor do
  desc "Install rigor at RIGOR_COMMIT into vendor/rigor-tool (skip if it is there for this Ruby)"
  task :setup do
    tool "rigor", "rigor:setup"
  end

  task :assert_signatures do
    tool "rigor", "rigor:assert_signatures"
  end

  desc "Fail on any diagnostic that is not already in rigor.baseline.json"
  task check: [:setup, :assert_signatures] do
    tool "rigor", "rigor:check"
  end

  desc "Print every current diagnostic, snapshot or not"
  task all: :setup do
    tool "rigor", "rigor:all"
  end

  desc "Run rigor's MCP server over stdio (.mcp.json starts it)"
  task :mcp do
    exec(*tool_argv("rigor", "rigor:mcp"))
  end

  desc "Rewrite rigor.baseline.json from the current diagnostics"
  task snapshot: :setup do
    tool "rigor", "rigor:snapshot"
  end
end

desc "Run everything a machine without the robot can: rigor, the PicoRuby suites, the CRuby tests. SUITE= / FILTER= pick PicoRuby test files"
task :test => ["rigor:setup", "picotest:ensure_vm"] do
  tool "test", "test:all"
end

namespace :test do
  desc "While developing: run the checks of `test` that read a file changed since they last passed here (all of them for a file no check is known to read). QEMU=1 adds r2p2:qemu_check. Before a merge, run `test`"
  task :changed => ["rigor:setup", "picotest:ensure_vm"] do
    tool "test", "test:changed"
  end

  desc "Watch every check with strace and fail on a file it reads that lib/test_inputs.rb does not say (Linux)"
  task :inputs => ["rigor:setup", "picotest:ensure_vm"] do
    tool "test", "test:inputs"
  end

  desc "Run the CRuby tests (test-host/*_test.rb)"
  task :host do
    tool "test", "test:host"
  end
end

namespace :theorems do
  desc "Prove theorems/ and compare its models with the real classes (needs Lean: elan, or LEAN_BIN=)"
  task :check do
    tool "theorems", "theorems:check"
  end
end

namespace :face do
  desc "Write spec/golden/face_<NAME>.dump. FACE=neutral|smile|joy|surprised|sad|angry|closed"
  task :register_golden do
    tool "face_golden", "face:register_golden"
  end

  desc "Write goldens for all faces"
  task :register_all_goldens do
    tool "face_golden", "face:register_all_goldens"
  end
end

namespace :picotest do
  desc "Force-build the host picoruby test VM (MRUBY_CONFIG=picoruby-test). Run after a picoruby update or a firmware build."
  task :build do
    raise "picoruby tree not found: #{PICORUBY_ROOT}\n  set PICORUBY_ROOT, or run `bin/picorake vendor:setup`." unless File.directory?(PICORUBY_ROOT)
    config = File.expand_path('build_config/picoruby-test.rb', __dir__)
    sh PICORUBY_BUILD, "env", "MRUBY_CONFIG=#{config}", "rake", "all", chdir: PICORUBY_ROOT
  end

  task :ensure_vm do
    Picorake.application.invoke("picotest:build") unless File.executable?(PICORUBY_VM)
  end

  desc "Run the PicoRuby-native suites (device / pc / gems) on the host VM. SUITE=<name>, FILTER=<file substring>"
  task :run => :ensure_vm do
    tool "test", "picotest:run"
  end
end

MUTATION_BUILD = File.expand_path("build/mutation", __dir__)

namespace :mutation do
  desc "Build the VM that changes sources and runs their tests (build_config/picoruby-mutation.rb), beside the test VM"
  task :build => "picotest:ensure_vm" do
    sh PICORUBY_BUILD, "env", "MRUBY_CONFIG=#{File.expand_path('build_config/picoruby-mutation.rb', __dir__)}",
       "MRUBY_BUILD_DIR=#{MUTATION_BUILD}", "rake", "-C", PICORUBY_ROOT
  end

  desc "Change one place of a gem's source at a time and list the changes no test of the gem notices. GEM=si12t JOBS=4 TIMEOUT=10. Run it in a container"
  task :run do
    prism = `bundle show prism`.strip
    run "env", "REPO=#{__dir__}", "PRISM_LIB=#{prism}/lib", File.join(MUTATION_BUILD, "host-mutation", "bin", "picorake"),
        "-f", File.expand_path("tools/mutation.rake", __dir__), "run"
  end
end

namespace :aot do
  desc "Fetch spinel-mrbgem / spinel / picoruby-multicore at their pins and build spinel (tools/aot/setup.sh)"
  task :setup do
    sh File.expand_path("tools/aot/setup.sh", __dir__)
  end

  desc "Write the AOT kernel file and its VM gem (build/aot); the firmware build compiles both for its own compiler"
  task :esp32 do
    tool "device", "aot:esp32"
  end

  desc "Build a host picoruby VM with the AOT kernels (build/host-aot), for bench/"
  task :host do
    tool "device", "aot:host"
  end
end

namespace :qemu do
  desc 'Download + verify + extract the pinned QEMU build for this host into build/qemu/'
  task :setup do
    tool "device", "qemu:setup"
  end
end

namespace :r2p2 do
  desc 'deep clean + mruby rebuild + idf.py set-target esp32s3 (with CoreS3 sdkconfig)'
  task :setup do
    tool "device", "r2p2:setup"
  end

  desc 'rm picoruby build dir so the next build recompiles every gem object'
  task :clean_picoruby_build do
    tool "device", "r2p2:clean_picoruby_build"
  end

  desc "build with CoreS3 sdkconfig (Quad PSRAM + 16MB flash)"
  task :build do
    tool "device", "r2p2:build"
  end

  desc "flash to CoreS3 via USB CDC (override with ESPPORT=...)"
  task :flash do
    tool "device", "r2p2:flash"
  end

  desc "boot this tree under QEMU and require the probe marker (spec steps 1-5); FAILs abort"
  task :qemu_check do
    tool "device", "r2p2:qemu_check"
  end

  desc 'build + flash in one shot (QEMU gate first; flashes only on a PASS)'
  task :build_flash do
    tool "device", "r2p2:build_flash"
  end

  desc 'idf.py monitor (human use only — needs a TTY)'
  task :monitor do
    tool "device", "r2p2:monitor"
  end

  desc 'capture ESPPORT into SERIAL_LOG, reconnecting across reset blips (DURATION=seconds, default 30)'
  task :capture_resilient do
    tool "device", "r2p2:capture_resilient"
  end

  desc 'reset, then capture_resilient in the same process (SERIAL_LOG=path DURATION=seconds)'
  task :reset_and_capture do
    tool "device", "r2p2:reset_and_capture"
  end

  desc 'pulse RTS to reset CoreS3'
  task :reset do
    tool "device", "r2p2:reset"
  end

  desc "erase the storage partition (#{STORAGE_OFFSET}, 1MB) — removes /home/app.mrb without a full flash"
  task :wipe_storage do
    tool "device", "r2p2:wipe_storage"
  end

  desc 'list the ESP32-S3 boards on USB by serial and port without opening any port, and name the CoreS3'
  task :boards do
    tool "device", "r2p2:boards"
  end

  desc 'read the partition table and app version off the CoreS3 flash (read-only; the board resets)'
  task :flash_identity do
    tool "device", "r2p2:flash_identity"
  end

  desc 'host-compile SRC=path/to/foo.rb and upload to DST=/home/path/foo.mrb'
  task :upload_mrb do
    tool "device", "r2p2:upload_mrb"
  end

  desc 'host-compile SRC=path/to/app.rb and upload as autostart payload /home/app.mrb'
  task :upload_appmrb do
    tool "device", "r2p2:upload_appmrb"
  end

  desc 'host-compile SRC=apps/robot/app.rb → bake into littlefs /home/app.mrb → build+flash firmware+storage in one pass'
  task :build_flash_appmrb do
    tool "device", "r2p2:build_flash_appmrb"
  end

  desc 'build_flash → wipe_storage → upload_appmrb → reset (SRC=apps/robot/app.rb, ~7 min)'
  task :full_rebuild do
    tool "device", "r2p2:full_rebuild"
  end

  desc 'BLE servo E2E smoke (YL=50 PU=0 T=500 AUTOSTART_WAIT=12; torque is enabled first)'
  task :ble_servo_smoke do
    tool "device", "r2p2:ble_servo_smoke"
  end

  desc 'BLE torque on/off E2E smoke (face Closed → Neutral → Closed)'
  task :ble_torque_smoke do
    tool "device", "r2p2:ble_torque_smoke"
  end

  desc 'BLE control E2E smoke (COLOR=red MODE=blink FACE=joy SIDE=both AUTOSTART_WAIT=12)'
  task :ble_control_smoke do
    tool "device", "r2p2:ble_control_smoke"
  end
end

namespace :pc do
  desc "build vendor/R2P2-darwin's picoruby VM with build_config/darwin-stackchan-pc.rb (input to pc:app_bundle)"
  task :vm_build do
    darwin = R2P2_DARWIN_ROOT
    src    = File.join(darwin, "vendor", "picoruby")
    raise "#{src} not found — run `bin/picorake vendor:setup` first" unless Dir.exist?(src)
    sh PICORUBY_BUILD, "env", "MRUBY_BUILD_DIR=#{File.join(darwin, 'build')}",
       "MRUBY_CONFIG=#{File.expand_path('build_config/darwin-stackchan-pc.rb', __dir__)}",
       "rake", "-C", src
  end

  desc "(re)build the app bundle (STACKCHAN_PICORUBY_APP, default ~/Applications/StackchanPico.app) around the built VM so CoreBluetooth passes macOS TCC"
  task app_bundle: :transcriber do
    vm = File.join(R2P2_DARWIN_ROOT, "build", "host", "bin", "picoruby")
    raise "#{vm} not found — run `bin/picorake pc:vm_build` first" unless File.exist?(vm)
    app = PC_APP
    macos_dir = File.join(app, "Contents", "MacOS")
    sh "mkdir", "-p", macos_dir
    sh "cp", vm, File.join(macos_dir, "picoruby")
    sh "cp", File.expand_path("pc/stackchan-pico/StackchanPico-Info.plist", __dir__), File.join(app, "Contents", "Info.plist")
    sh "/usr/bin/plutil", "-replace", "CFBundleShortVersionString", "-string", APPLE_VERSION, File.join(app, "Contents", "Info.plist")
    sh "codesign", "--force", "--deep", "-s", "-", "-r=designated => identifier \"com.bash0c7.stackchanpico\"", app
    puts "[pc:app_bundle] #{app} ready"
  end

  desc "build build/pc/transcribe, the daemon's Japanese speech recogniser (Speech.framework, on this Mac)"
  task :transcriber do
    out = File.expand_path("build/pc/transcribe", __dir__)
    sh "mkdir", "-p", File.dirname(out)
    sh "/usr/bin/swiftc", "-O", "-o", out, File.expand_path("pc/transcribe/main.swift", __dir__),
       File.expand_path("apps/ios/Sources/Transcriber.swift", __dir__)
  end

  desc "(re)start the daemon under launchd. BLE_FAKE=1 / ALLOW_BUSY=1 / PREFIX= / STACKCHAN_PORT= / STACKCHAN_LOGDIR= / NS="
  task :up do
    tool "pc", "pc:up"
  end

  desc "MCP server over stdio for the running daemon: drive the robot, read its state, measurements and log (.mcp.json starts it)"
  task :mcp do
    exec(*tool_argv("pc", "pc:mcp"))
  end

  desc "stop the daemon and remove its launchd definition"
  task :down do
    tool "pc", "pc:down"
  end
end

APPLE_APPS = {
  "ios"     => { scheme: "Stackchan",      bundle: "com.bash0c7.picoruby.Stackchan" },
  "watchos" => { scheme: "WatchStackchan", bundle: "com.bash0c7.picoruby.WatchStackchan" },
}.freeze

def apple_app_env(platform)
  app = APPLE_APPS.fetch(platform)
  { "APP_DIR"             => File.expand_path("apps/#{platform}", __dir__),
    "APP_NAME"            => "stackchan",
    "STACKCHAN_VERSION"   => APPLE_VERSION,
    "APP_SCHEME"          => app[:scheme],
    "APP_BUNDLE"          => app[:bundle],
    "MRUBY_CONFIG"        => File.expand_path("build_config/darwin-stackchan-#{platform}-sim.rb", __dir__),
    "MRUBY_CONFIG_DEVICE" => File.expand_path("build_config/darwin-stackchan-#{platform}-device.rb", __dir__),
    "PICORUBY_FOUNDATION_MODEL_GEMDIR" => FOUNDATION_MODEL_GEMDIR,
    "PICORUBY_VISION_GEMDIR" => VISION_GEMDIR }
end

def apple_app_rake(platform, task, env = {})
  raise "#{R2P2_DARWIN_ROOT} not found — run `bin/picorake vendor:setup` first" unless Dir.exist?(R2P2_DARWIN_ROOT)
  vars = apple_app_env(platform).merge(env).map { |k, v| "#{k}=#{v}" }
  run PICORUBY_BUILD, "env", "-u", "CC", "-u", "CXX", *vars, "rake", "-C", R2P2_DARWIN_ROOT, "#{platform}:app:#{task}"
end

APPLE_APPS.each_key do |platform|
  namespace platform do
    { "lib" => "cross-build libmruby.a for the Simulator and stage it under apps/#{platform}/Vendor",
      "gen" => "generate apps/#{platform}'s Xcode project",
      "build" => "build apps/#{platform} for the Simulator",
      "run" => "install and launch apps/#{platform} on a Simulator",
      "all" => "lib -> gen -> build -> run on the Simulator" }.each do |t, what|
      desc "#{platform}: #{what} (vendor/R2P2-darwin #{platform}:app:#{t})"
      task(t) { apple_app_rake(platform, t) }
    end

    namespace :device do
      { "lib" => "cross-build libmruby.a for the device and stage it under apps/#{platform}/Vendor",
        "build" => "build apps/#{platform}, signed, for the connected device",
        "check" => "link apps/#{platform} for a generic device without signing",
        "run" => "install and launch apps/#{platform} on the connected device (APP_LAUNCH_ARGS=, APP_CONSOLE=1)",
        "all" => "lib -> gen -> build -> run on the device" }.each do |t, what|
        desc "#{platform}: #{what} (vendor/R2P2-darwin #{platform}:app:device:#{t})"
        task(t) { apple_app_rake(platform, "device:#{t}") }
      end
    end
  end
end

namespace :ios do
  desc "ios: launch apps/ios on a frozen Simulator N times and require the VM to open (vendor/R2P2-darwin ios:app:observe)"
  task :observe do
    apple_app_rake("ios", "observe", "APP_GOLDEN" => "[Stackchan] VM opened")
  end
end

namespace :release do
  desc "Say whether robot, apps, documents, skills, rules and the check sheet are in step for the version a person ordered: VERSION=0.0.0. Makes no tag"
  task :check do
    tool "release", "release:check"
  end
end

namespace :check do
  desc "Write the check sheet of this change from check/definition.yml: what to check on the desk, on the robot and by a person, and what is left out and why. BASE= (default: the commit that last passed on the robot) COMMIT= (default: this tree)"
  task :sheet do
    tool "check", "check:sheet"
  end

  desc "Pin every tree in check/lock.yml, build from this checkout and flash the firmware once (the only firmware write of a report), then send the app (~20 min). STAMP= names the report"
  task :deploy do
    tool "check", "check:deploy"
  end

  desc "Boot the app under QEMU, then on a PASS re-send only the app (never the firmware) to the deployed board, read the identity and boot again; empties the checks. STAMP= or the latest report"
  task :app do
    tool "check", "check:app"
  end

  desc "Run the items of the sheet that the machine judges on the deployed robot, without writing flash. ONLY=a,b runs those again. STAMP= or the latest report"
  task :auto do
    tool "check", "check:auto"
  end

  desc "Build apps/ios and apps/watchos for the device at the locked R2P2-darwin and run the iPhone's items of the sheet (a paired, unlocked iPhone, no one tapping). STAMP= or the latest report"
  task :iphone do
    tool "check", "check:iphone"
  end

  desc "Record that a person accepts a failure of a machine's item: ITEM= REASON=. It asks on the terminal. STAMP= or the latest report"
  task :waive do
    tool "check", "check:waive"
  end

  desc "Show a person each item of the sheet, one at a time and without a time limit, and record the answer. Refuses while a machine's item is open. ONLY=a,b. STAMP= or the latest report"
  task :human do
    tool "check", "check:human"
  end

  desc "Measure the echo canceller with its filter at 4, 3 and 2: its time, what it leaves, how often the robot stops itself (~3 min, a quiet room, after check:deploy). STAMP= or the latest report"
  task :filters do
    tool "check", "check:filters"
  end
end
