require "bundler/setup"
require "digest"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "tasks"
require_relative "../lib/build_paths"
require_relative "../lib/deploy/picomodem"
require_relative "../lib/qemu_gate"
require_relative '../lib/version'
require_relative "../lib/firmware_inputs"
require_relative "../lib/esp_port"
require_relative "../lib/device_lock"

include FileUtils::Verbose

ROOT = File.expand_path("..", __dir__)

def newest_esp_python
  Dir[File.expand_path('~/.espressif/python_env/idf*_py*_env/bin/python'),
      '/opt/esp/python_env/idf*_py*_env/bin/python']
    .max_by { |p| File.basename(File.dirname(File.dirname(p))).scan(/\d+/).map(&:to_i) }
end

PICORUBY_BUILD = File.expand_path('tools/picoruby_build.sh', ROOT)
ESP_IDF_EXPORT = ENV['ESP_IDF_EXPORT'] || File.expand_path('~/esp/esp-idf-v5.5.4/export.sh')
ESP_PYTHON = ENV['ESP_PYTHON'] || newest_esp_python ||
             File.expand_path('~/.espressif/python_env/idf5.5_py3.12_env/bin/python')

HOME_MODE = ENV['HOME_MODE'] == '1'
HOME_WORK = File.expand_path('build/home', ROOT)
BOARD_SDKCONFIGS = %w[cores3 nimble camera memory].push(*('home' if HOME_MODE)).map { |name| File.expand_path("build_config/#{name}.sdkconfig", ROOT) }
SDKCONFIG_DEFAULTS_CORES3 = ["sdkconfig.defaults", "sdkconfigs/usb_console", *BOARD_SDKCONFIGS].join(";")
PICORUBY_BUILD_DIR = "#{R2P2_ROOT}/components/picoruby-esp32/picoruby/build/esp32-picoruby"
R2P2_VM_BY_TASK = { 'picoruby' => 'mruby' }.freeze
R2P2_VM_TASK = 'picoruby'
PICORB_VM = R2P2_VM_BY_TASK.fetch(R2P2_VM_TASK)
SERIAL_LOG_DEFAULT = '/tmp/stackchan-picoruby-debug/serial.log'
def resolve_espport
  EspPort.resolve(ioreg_out: EspPort.ioreg, serial: EspPort.serial_from(ENV, ROOT), espport: ENV['ESPPORT'])
rescue EspPort::Error => e
  abort "[espport] #{e.message}"
end

def espport
  @espport ||= begin
    port = resolve_espport
    DeviceLock.hold('esp32')
    ENV['ESPPORT'] = port
  end
end

def in_r2p2(cmd)
  abort "vendor/R2P2-ESP32 not found — run `bin/picorake vendor:setup` first" unless Dir.exist?(R2P2_ROOT)
  sh %Q{#{PICORUBY_BUILD} bash -c '. #{ESP_IDF_EXPORT} && export #{r2p2_build_env} && cd #{R2P2_ROOT} && #{cmd}'}
end

def r2p2_build_cmd(*targets, port: nil)
  env = %Q{SDKCONFIG_DEFAULTS="#{SDKCONFIG_DEFAULTS_CORES3}"}
  env += " ESPPORT=#{port}" if port
  "#{env} rake #{targets.join(' ')}"
end

def src_from_env(task)
  src = ENV.fetch('SRC') { abort "SRC=path/to/app.rb required for #{task}" }
  path = File.expand_path(src, ROOT)
  abort "SRC not found: #{path}" unless File.exist?(path)
  path
end

DEVICE_GEM_DIRS = %w[stackchan-led si12t ft6336 es7210 aw88298 drb-ble stackchan-robot].map { |g| "mrbgems/picoruby-#{g}" }
DEVICE_GEM_SOURCES = DEVICE_GEM_DIRS.flat_map { |d| Dir[File.expand_path("#{d}/mrblib/**/*.rb", ROOT)].sort }

def version_source(src)
  StackchanVersion.source(StackchanVersion.read(ROOT), StackchanVersion.commit(ROOT, "VERSION", src, *DEVICE_GEM_DIRS))
end

def bundle_app_source(src)
  out = File.expand_path("tmp/build/#{File.basename(src, '.rb')}.bundled.rb", ROOT)
  mkdir_p File.dirname(out)
  sections = [QemuGate.top_level_requires(src).join("\n"), version_source(src)] + (DEVICE_GEM_SOURCES + [src]).map { |f| File.read(f) }
  File.write(out, sections.join("\n"))
  out
end

HOST_MRBC = "#{R2P2_ROOT}/components/picoruby-esp32/picoruby/bin/mrbc"

def compile_mrb(src, out)
  picorbc = HOST_MRBC
  abort "mrbc not found at #{picorbc} — run `bin/picorake r2p2:setup` first" unless File.executable?(picorbc)
  mkdir_p File.dirname(out)
  rm_f out
  sh picorbc, '-o', out, src
  abort "mrbc produced no output at #{out}" unless File.exist?(out)
  puts "[mrbc] #{src} -> #{out} (#{File.size(out)} bytes)"
end

def upload_mrb_via_picomodem(src:, dst:, port:, bundle: false)
  mrb = File.expand_path("tmp/build/#{File.basename(src, File.extname(src))}.mrb", ROOT)
  compile_mrb(bundle ? bundle_app_source(src) : src, mrb)
  Deploy::Picomodem.upload(src: mrb, dst: dst, port: port)
end

def ensure_sdkconfig_fresh
  sdkconfig = "#{R2P2_ROOT}/sdkconfig"
  return puts "[r2p2] sdkconfig missing — will be generated from defaults" unless File.exist?(sdkconfig)
  cfg_mtime = File.mtime(sdkconfig)
  stale = SDKCONFIG_DEFAULTS_CORES3.split(';').select do |rel|
    path = File.expand_path(rel, R2P2_ROOT)
    File.exist?(path) && File.mtime(path) > cfg_mtime
  end
  return if stale.empty?
  puts "[r2p2] sdkconfig fragment(s) newer than sdkconfig: #{stale.inspect} — regenerating"
  rm sdkconfig
end

def ensure_no_concurrent_monitor
  hits = `ps -axo pid=,command= 2>/dev/null`.lines.select { |l| l =~ %r{python[^\s]*\s.*idf_monitor\.py} }
  return if hits.empty?
  pids = hits.map { |l| l.strip.split(' ', 2).first }
  abort "[monitor guard] idf_monitor.py is running (pid=#{pids.join(',')}). " \
        "Ctrl+] to detach `bin/picorake r2p2:monitor`, then retry. If stale: kill #{pids.join(' ')}"
end

def stackchan_cli(*args)
  cli = File.expand_path('pc/stackchan-pico/bin/stackchan', ROOT)
  Bundler.with_unbundled_env { system(cli, *args) }
end

def stackchan_cli!(label, *args)
  stackchan_cli(*args) or abort "[#{label}] `stackchan #{args.join(' ')}` FAIL"
end

def deploy_application_and_wait(label)
  wait = ENV.fetch('AUTOSTART_WAIT', '12').to_i
  ENV['SRC'] = 'apps/robot/app.rb'
  invoke 'r2p2:upload_appmrb'
  invoke 'r2p2:reset'
  puts "[#{label}] waiting #{wait}s for autostart + BLE advertise"
  sleep wait
end

ESP32_BUILD_CONFIG = File.expand_path("build_config/esp32-stackchan.rb", ROOT)
ESP32_COMPONENT_DIRS = %w[board camera sound].push(*('home' if HOME_MODE)).map { |part| File.expand_path("mrbgems/picoruby-stackchan-#{part}/idf", ROOT) }.join(";")

def r2p2_build_env
  require_relative "../lib/aot_kernels"
  aot = AotKernels.env(ROOT).map { |k, v| %Q{#{k}="#{v}"} }.join(" ")
  aot += " " + home_build_env.map { |k, v| %Q{#{k}="#{v}"} }.join(" ") if HOME_MODE
  %Q{R2P2_BUILD_CONFIG="#{ESP32_BUILD_CONFIG}" R2P2_EXTRA_COMPONENT_DIRS="#{ESP32_COMPONENT_DIRS}" PICORB_VM="#{PICORB_VM}" #{aot}}
end

def home_build_env
  { "R2P2" => R2P2_ROOT, "HOME_GEMS" => HOME_WORK, "HOMEKIT_SDK" => "#{HOME_WORK}/esp-homekit-sdk", "MUSE_SDK" => "#{HOME_WORK}/muse-gadget-sdk",
    "MUSE_CJSON_DIR" => File.expand_path("firmware/home/managed_components/espressif__cjson/cJSON", ROOT) }
end

task "home:setup" do
  sh File.expand_path("tools/home/setup.sh", ROOT) if HOME_MODE
end

HOME_BENCH_DIR = "#{HOME_WORK}/firmware-bench"

task "home:bench_build", ["qemu:setup", "aot:esp32", "home:setup"] do
  abort "[home] needs HOME_MODE=1" unless HOME_MODE
  ENV["HOME_BENCH"] = "1"
  ENV["STACKCHAN_ROOT"] = ROOT
  clean_picoruby_build! unless ENV["KEEP_VM"]
  rm_f "#{HOME_BENCH_DIR}/sdkconfig"
  defaults = [QEMU_SDKCONFIG_DEFAULTS, "#{ROOT}/bench/home/bench.sdkconfig", *ENV["EXTRA_SDKCONFIG"]].join(";")
  in_r2p2 %Q{SDKCONFIG_DEFAULTS="#{defaults}" idf.py -C #{QEMU_PROJECT_DIR} -B #{HOME_BENCH_DIR} -DSDKCONFIG=#{HOME_BENCH_DIR}/sdkconfig -DIDF_TARGET=esp32s3 -DPICORB_VM=#{PICORB_VM} build}
end

task "aot:setup" do
  sh File.expand_path("tools/aot/setup.sh", ROOT)
end

task "aot:esp32" do
  invoke 'aot:setup'
  require_relative "../lib/aot_kernels"
  puts "[aot:esp32] #{AotKernels.build(ROOT)}"
end

task "aot:host" do
  invoke 'aot:setup'
  require_relative "../lib/aot_kernels"
  puts "[aot:host] #{AotKernels.build(ROOT)}"
  rm_rf File.expand_path("build/host-aot", ROOT)
  sh(AotKernels.env(ROOT).merge(
       "MRUBY_CONFIG"    => File.expand_path("build_config/picoruby-aot-host.rb", ROOT),
       "MRUBY_BUILD_DIR" => File.expand_path("build", ROOT)),
     PICORUBY_BUILD, "rake", "-C", PICORUBY_ROOT, "-j8")
end

QEMU_ROOT = File.expand_path("build/qemu", ROOT)
QEMU_RUN_DIR = File.join(QEMU_ROOT, "run")
QEMU_PROJECT_DIR = HOME_MODE ? File.expand_path('firmware/home', ROOT) : R2P2_ROOT
QEMU_BUILD_DIR = HOME_MODE ? "#{HOME_WORK}/firmware-qemu" : "#{R2P2_ROOT}/build-qemu"
QEMU_CONSOLE_FRAGMENT = File.expand_path("build_config/qemu_console.sdkconfig", ROOT)
QEMU_SDKCONFIG_DEFAULTS = QemuGate.sdkconfig_defaults(SDKCONFIG_DEFAULTS_CORES3, QEMU_CONSOLE_FRAGMENT).sub(/\Asdkconfig\.defaults/, "#{R2P2_ROOT}/sdkconfig.defaults")
QEMU_MISSING_LIB_PACKAGE_CMD = {
  'linux'  => 'sudo apt-get install libsdl2-2.0-0 libslirp0',
  'darwin' => 'brew install libgcrypt glib pixman sdl2 libslirp',
}.freeze

def qemu_platform
  QemuGate.platform(host_os: RbConfig::CONFIG['host_os'], host_cpu: RbConfig::CONFIG['host_cpu'])
end

def qemu_pin
  QemuGate::PINS.fetch(qemu_platform)
end

def qemu_version_dir
  File.join(QEMU_ROOT, QemuGate::QEMU_VERSION)
end

def qemu_binary_path
  File.join(qemu_version_dir, 'qemu', 'bin', 'qemu-system-xtensa')
end

def qemu_tarball_path
  File.join(QEMU_ROOT, File.basename(qemu_pin.fetch(:url)))
end

def qemu_missing_lib_package_cmd
  os = qemu_platform.split('-').last
  QEMU_MISSING_LIB_PACKAGE_CMD.fetch(os, '(no package command known for this platform)')
end

task "qemu:setup" do
  mkdir_p QEMU_ROOT
  pin = qemu_pin
  tarball = qemu_tarball_path

  if File.exist?(tarball)
    actual = Digest::SHA256.file(tarball).hexdigest
    abort "[qemu:setup] #{tarball} exists but sha256 #{actual} does not match pinned #{pin.fetch(:sha256)}" unless actual == pin.fetch(:sha256)
    puts "[qemu:setup] #{tarball} present, sha256 matches — skip download"
  else
    sh 'curl', '-fsSL', '-o', tarball, pin.fetch(:url)
    actual = Digest::SHA256.file(tarball).hexdigest
    abort "[qemu:setup] downloaded #{tarball} sha256 #{actual} does not match pinned #{pin.fetch(:sha256)}" unless actual == pin.fetch(:sha256)
  end

  unless File.executable?(qemu_binary_path)
    mkdir_p qemu_version_dir
    sh 'tar', '-xJf', tarball, '-C', qemu_version_dir
  end

  out, err, status = Open3.capture3(qemu_binary_path, '--version')
  if !status.success?
    lib = err[/error while loading shared libraries: (\S+)/, 1] || err[/Library not loaded: (\S+)/, 1]
    abort "[qemu:setup] missing shared library #{lib} — #{qemu_missing_lib_package_cmd}" if lib
    abort "[qemu:setup] #{qemu_binary_path} --version failed:\n#{err}"
  end
  abort "[qemu:setup] unexpected --version output (want #{QemuGate::QEMU_VERSION}):\n#{out}" unless out.include?(QemuGate::QEMU_VERSION)
  puts "[qemu:setup] #{out.lines.first.strip}"
end

def qemu_littlefs_python
  Dir.glob(File.join(QEMU_BUILD_DIR, '**', 'littlefs-python')).find { |p| File.executable?(p) } or
    abort "[r2p2:qemu_check] littlefs-python not found under #{QEMU_BUILD_DIR} — did the qemu build run?"
end

def qemu_build_storage_image(probe_source, out_bin)
  storage_dir = File.join(QEMU_RUN_DIR, 'storage')
  rm_rf storage_dir
  mkdir_p File.join(storage_dir, 'home')
  probe_rb = File.join(QEMU_RUN_DIR, 'probe.rb')
  File.write(probe_rb, probe_source)
  compile_mrb(probe_rb, File.join(storage_dir, 'home', 'app.mrb'))
  rm_f out_bin
  sh qemu_littlefs_python, 'create', "--fs-size=#{Integer(STORAGE_SIZE, 16)}", '--name-max=64', '--block-size=4096', storage_dir, out_bin
end

def qemu_merged_flash_image(out_bin)
  rm_f out_bin
  sh %Q{bash -c '. #{ESP_IDF_EXPORT} && cd #{QEMU_BUILD_DIR} && esptool.py --chip esp32s3 merge_bin -o #{out_bin} --fill-flash-size 16MB @flash_args'}
end

def qemu_overwrite_storage(flash_bin, storage_bin)
  offset = Integer(STORAGE_OFFSET, 16)
  block = 4096
  abort "[r2p2:qemu_check] STORAGE_OFFSET #{STORAGE_OFFSET} is not #{block}-aligned" unless (offset % block).zero?
  image = File.binread(storage_bin)
  abort "[r2p2:qemu_check] storage image is #{image.bytesize} bytes, partition is #{STORAGE_SIZE}" unless image.bytesize == Integer(STORAGE_SIZE, 16)
  File.open(flash_bin, 'r+b') { |io| io.seek(offset); io.write(image) }
end

def qemu_write_efuse_image(path)
  File.binwrite(path, QemuGate.efuse_image)
end

def qemu_run_and_poll(flash:, efuse:, log:, timeout: 120)
  argv = QemuGate.argv(qemu: qemu_binary_path, flash: flash, efuse: efuse)
  stderr_log = "#{log}.stderr"
  keyboard, terminal = IO.pipe
  pid = Process.spawn(*argv, in: keyboard, out: log, err: stderr_log)
  deadline = Time.now + timeout
  answered = 0
  loop do
    shown = File.binread(log)
    verdict = QemuGate.verdict(shown)
    return verdict if verdict.decided
    _, status = Process.wait2(pid, Process::WNOHANG)
    if status
      pid = nil
      return QemuGate::Verdict.new(false, "qemu exited (#{status}) before a verdict: #{File.read(stderr_log).strip}", true)
    end
    return QemuGate::Verdict.new(false, "#{verdict.message} within #{timeout} s", true) if Time.now >= deadline
    answers = QemuGate.terminal_answers(shown)
    terminal.write(answers.drop(answered).join)
    answered = answers.size
    sleep 0.1
  end
ensure
  qemu_stop(pid) if pid
  [keyboard, terminal].each { |io| io&.close }
end

def qemu_stop(pid)
  Process.kill('TERM', pid)
  20.times do
    return if Process.wait(pid, Process::WNOHANG)
    sleep 0.25
  end
  Process.kill('KILL', pid)
  Process.wait(pid)
rescue Errno::ESRCH, Errno::ECHILD
end

task "r2p2:setup", ["aot:esp32"] do
  in_r2p2 "rm -rf build sdkconfig && #{r2p2_build_cmd('native:setup_esp32s3')}"
end

def clean_picoruby_build!
  rm_rf PICORUBY_BUILD_DIR if Dir.exist?(PICORUBY_BUILD_DIR)
end

def qemu_gate_then_clean!(app: 'apps/robot/app.rb')
  ENV['QEMU_PROBE_APP'] = app
  invoke 'r2p2:qemu_check'
  clean_picoruby_build!
end

def build_then_flash!(port)
  abort "[home] HOME_MODE=1 builds for QEMU only; no task writes that firmware to the robot" if HOME_MODE
  in_r2p2 r2p2_build_cmd("native:#{R2P2_VM_TASK}:build")
  header = "#{R2P2_ROOT}/build/config/sdkconfig.h"
  unless File.exist?(header) && QemuGate.flash_console_ok?(File.read(header))
    abort "[r2p2] #{header} lacks `#{QemuGate::FLASH_CONSOLE_DEFINE}` — refusing to flash a build without the USB console"
  end
  in_r2p2 "idf.py -p #{port} flash"
end

task "r2p2:clean_picoruby_build" do
  clean_picoruby_build!
end

task "r2p2:build", ["r2p2:clean_picoruby_build", "aot:esp32"] do
  ensure_sdkconfig_fresh
  in_r2p2 r2p2_build_cmd("native:#{R2P2_VM_TASK}:build")
end

task "r2p2:flash" do
  qemu_gate_then_clean!
  ensure_no_concurrent_monitor
  ensure_sdkconfig_fresh
  build_then_flash!(espport)
end

def firmware_digest
  trees = [R2P2_ROOT, PICORUBY_ROOT, *Dir[File.join(PICORUBY_ROOT, 'build', 'repos', 'esp32-picoruby', '*')]]
  FirmwareInputs.digest(ROOT, trees: trees, extra: [File.realpath(ESP_IDF_EXPORT), File.read(QEMU_CONSOLE_FRAGMENT), ENV['USE_WIFI'], ENV['PICORB_DEBUG'], *home_inputs])
end

def home_inputs
  return [] unless HOME_MODE
  files = %w[build_config/home.sdkconfig firmware/home mrbgems/picoruby-stackchan-home tools/home].flat_map { |path| FirmwareInputs.files(File.expand_path(path, ROOT)) }
  files.reject { |file| file.include?("/managed_components/") }.map { |file| [file.delete_prefix(ROOT), Digest::SHA256.file(file).hexdigest] }
end

def qemu_build_firmware
  stamp = File.join(QEMU_BUILD_DIR, 'stackchan.inputs')
  if File.exist?(stamp) && File.exist?(File.join(QEMU_BUILD_DIR, 'flash_args')) && File.read(stamp) == firmware_digest
    return puts "[r2p2:qemu_check] nothing the firmware is made of has changed; booting the last build"
  end
  clean_picoruby_build!
  rm_rf QEMU_BUILD_DIR if Dir.exist?(QEMU_BUILD_DIR)
  project_sdkconfig = "#{R2P2_ROOT}/sdkconfig"
  before = File.exist?(project_sdkconfig) ? Digest::SHA256.file(project_sdkconfig).hexdigest : nil
  in_r2p2 %Q{SDKCONFIG_DEFAULTS="#{QEMU_SDKCONFIG_DEFAULTS}" idf.py -C #{QEMU_PROJECT_DIR} -B #{QEMU_BUILD_DIR} -DSDKCONFIG=#{QEMU_BUILD_DIR}/sdkconfig set-target esp32s3}
  in_r2p2 %Q{SDKCONFIG_DEFAULTS="#{QEMU_SDKCONFIG_DEFAULTS}" idf.py -C #{QEMU_PROJECT_DIR} -B #{QEMU_BUILD_DIR} -DSDKCONFIG=#{QEMU_BUILD_DIR}/sdkconfig -DPICORB_VM=#{PICORB_VM} build}
  after = File.exist?(project_sdkconfig) ? Digest::SHA256.file(project_sdkconfig).hexdigest : nil
  abort "[r2p2:qemu_check] the QEMU build changed #{project_sdkconfig}" unless before == after
  abort "[r2p2:qemu_check] #{QEMU_BUILD_DIR}/sdkconfig missing" unless File.exist?("#{QEMU_BUILD_DIR}/sdkconfig")
  File.write(stamp, firmware_digest)
end

task "r2p2:qemu_check", ["qemu:setup", "aot:esp32", "home:setup"] do
  in_r2p2 "rake native:setup" unless File.executable?(HOST_MRBC)
  qemu_build_firmware

  mkdir_p QEMU_RUN_DIR
  probe_app = File.expand_path(ENV.fetch('QEMU_PROBE_APP', 'apps/robot/app.rb'), ROOT)
  probe_source = QemuGate.probe_source(application: probe_app, gem_sources: DEVICE_GEM_SOURCES, version: version_source(probe_app))
  storage_bin = File.join(QEMU_RUN_DIR, 'storage.bin')
  qemu_build_storage_image(probe_source, storage_bin)

  flash_bin = File.join(QEMU_RUN_DIR, 'flash.bin')
  qemu_merged_flash_image(flash_bin)
  qemu_overwrite_storage(flash_bin, storage_bin)

  debug = '/tmp/stackchan-picoruby-debug'
  mkdir_p debug
  log = File.join(debug, "qemu-#{Time.now.strftime('%Y%m%d-%H%M%S')}")
  boots = Array.new(QemuGate::BOOTS) do |i|
    flash = File.join(QEMU_RUN_DIR, "flash-#{i}.bin")
    efuse = File.join(QEMU_RUN_DIR, "efuse-#{i}.bin")
    cp flash_bin, flash
    qemu_write_efuse_image(efuse)
    Thread.new { qemu_run_and_poll(flash: flash, efuse: efuse, log: "#{log}-#{i}.log") }
  end
  verdict = QemuGate.overall(boots.map(&:value))

  puts "[r2p2:qemu_check] #{verdict.pass ? 'PASS' : 'FAIL'} — #{verdict.message} — log: #{log}-*.log"
  abort "[r2p2:qemu_check] FAIL" unless verdict.pass
end

task "r2p2:build_flash" do
  qemu_gate_then_clean!
  ensure_no_concurrent_monitor
  ensure_sdkconfig_fresh
  build_then_flash!(espport)
end

task "r2p2:monitor" do
  ensure_no_concurrent_monitor
  in_r2p2 "idf.py -p #{espport} monitor"
end

task "r2p2:capture_resilient" do
  ensure_no_concurrent_monitor
  port = espport
  log = ENV.fetch('SERIAL_LOG', SERIAL_LOG_DEFAULT)
  duration = (ENV['DURATION'] || 30).to_f
  mkdir_p File.dirname(log)
  sh ESP_PYTHON, '-c', <<~PY
    import serial, time
    port = #{port.inspect}
    deadline = time.time() + #{duration}
    with open(#{log.inspect}, 'wb') as f:
        while time.time() < deadline:
            try:
                s = serial.Serial(port, 115200, timeout=0.2)
            except Exception:
                time.sleep(0.05)
                continue
            try:
                while time.time() < deadline:
                    data = s.read(4096)
                    if data:
                        f.write(data)
                        f.flush()
            except Exception:
                pass
            finally:
                try:
                    s.close()
                except Exception:
                    pass
    print('[r2p2:capture_resilient] done')
  PY
end

task "r2p2:reset_and_capture" do
  invoke 'r2p2:reset'
  invoke 'r2p2:capture_resilient'
end

task "r2p2:reset" do
  ensure_no_concurrent_monitor
  sh ESP_PYTHON, '-c', <<~PY
    import serial, time
    s = serial.Serial('#{espport}', exclusive=False)
    s.dtr = False
    s.rts = True
    time.sleep(0.15)
    s.rts = False
    s.close()
    print('reset sent')
  PY
end

task "r2p2:wipe_storage" do
  ensure_no_concurrent_monitor
  port = espport
  Dir.chdir(R2P2_ROOT) do
    sh "bash -c '. #{ESP_IDF_EXPORT} && #{ESP_PYTHON} -m esptool -p #{port} erase_region #{STORAGE_OFFSET} #{STORAGE_SIZE}'"
  end
end

task "r2p2:boards" do
  serial = EspPort.serial_from(ENV, ROOT)
  EspPort.devices(EspPort.ioreg).each do |s, port|
    puts "#{s}  #{port}#{'  <- CoreS3' if s.casecmp?(serial)}"
  end
  puts "CoreS3 serial: #{serial.empty? ? '(unset: STACKCHAN_USB_SERIAL= or .stackchan-usb-serial)' : serial}"
  lock = File.join(DeviceLock.dir, 'esp32.lock', 'owner')
  puts "esp32 lock: #{File.exist?(lock) ? "held by #{File.read(lock).strip}" : 'free'}"
end

task "r2p2:flash_identity" do
  require_relative '../lib/flash_identity'
  ensure_no_concurrent_monitor
  port = espport
  Dir.mktmpdir do |d|
    out = File.join(d, 'flash.bin')
    addr, size = FlashIdentity::READ
    sh "bash -c '. #{ESP_IDF_EXPORT} && #{ESP_PYTHON} -m esptool -p #{port} read_flash #{format('0x%x', addr)} #{format('0x%x', size)} #{out}'"
    puts FlashIdentity.lines(*FlashIdentity.split(File.binread(out)))
  end
end

task "r2p2:upload_mrb" do
  ensure_no_concurrent_monitor
  dst = ENV.fetch('DST') { abort 'DST=/home/...mrb required for r2p2:upload_mrb' }
  upload_mrb_via_picomodem(src: src_from_env('r2p2:upload_mrb'), dst: dst, port: espport)
end

task "r2p2:upload_appmrb" do
  ensure_no_concurrent_monitor
  invoke 'r2p2:wipe_storage'
  upload_mrb_via_picomodem(src: src_from_env('r2p2:upload_appmrb'), dst: '/home/app.mrb', port: espport, bundle: true)
end

task "r2p2:build_flash_appmrb" do
  src = src_from_env('r2p2:build_flash_appmrb')
  qemu_gate_then_clean!(app: src)
  ensure_no_concurrent_monitor
  ensure_sdkconfig_fresh
  compile_mrb(bundle_app_source(src), "#{R2P2_ROOT}/storage/home/app.mrb")
  build_then_flash!(espport)
  puts "[build_flash_appmrb] PASS — firmware + #{File.basename(src)} flashed"
end

task "r2p2:full_rebuild" do
  src = ENV.fetch('SRC') { abort 'SRC=path/to/app.rb required for r2p2:full_rebuild' }
  ensure_no_concurrent_monitor
  invoke 'r2p2:build_flash'
  sleep 3
  invoke 'r2p2:wipe_storage'
  sleep 12
  ENV['SRC'] = src
  invoke 'r2p2:upload_appmrb'
  invoke 'r2p2:reset'
  puts "[r2p2:full_rebuild] PASS — firmware rebuilt + #{src} deployed as /home/app.mrb + device reset"
end

task "r2p2:ble_servo_smoke" do
  yl = ENV['YL']
  yr = ENV['YR']
  yl = '50' if yl.nil? && yr.nil?
  pu = ENV.fetch('PU', '0')
  t  = ENV.fetch('T', '500')
  deploy_application_and_wait('servo_smoke')
  stackchan_cli!('servo_smoke', 'torque', 'on')
  sleep 1
  args = ['servo', '--time', t, '--pitch-up', pu]
  args += ['--yaw-left',  yl] if yl
  args += ['--yaw-right', yr] if yr
  stackchan_cli(*args) or exit $?.exitstatus
  puts "[servo_smoke] PASS — YL=#{yl} YR=#{yr} PU=#{pu} T=#{t} — visual motion check please"
end

task "r2p2:ble_torque_smoke" do
  deploy_application_and_wait('torque_smoke')
  %w[on off].each do |state|
    stackchan_cli!('torque_smoke', 'torque', state)
    sleep 2
  end
  puts "[torque_smoke] PASS — torque on/off cycle complete"
end

task "r2p2:ble_control_smoke" do
  color = ENV.fetch('COLOR', 'red')
  mode  = ENV.fetch('MODE',  'solid')
  face  = ENV.fetch('FACE',  'neutral')
  side  = ENV.fetch('SIDE',  'both')
  deploy_application_and_wait('smoke')
  stackchan_cli('face', face) or exit $?.exitstatus
  stackchan_cli('led', side, color, mode) or exit $?.exitstatus
  puts "[smoke] PASS — face=#{face} LED=#{color} #{mode} (side=#{side}) — visual check please"
end

run_named_task(["r2p2:", "qemu:", "aot:", "home:"]) if __FILE__ == $0
