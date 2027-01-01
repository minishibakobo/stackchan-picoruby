require_relative "../../tools/device"
require_relative "../../build/home/picoruby-homekit/test/hap_controller"
require "json"
require "openssl"
require "socket"

NAME = ARGV.fetch(0)
OUT = "#{HOME_WORK}/bench"
CRASH = Regexp.union(*QemuGate::FAIL_PATTERNS.reject { |pattern| pattern.source.include?("Rebooting") }, /stack overflow/, /Stack canary/)

def storage_image
  dir = "#{OUT}/#{NAME}.storage"
  rm_rf dir
  mkdir_p "#{dir}/home"
  app = File.join(ROOT, "apps/robot/app.rb")
  parts = [QemuGate.top_level_requires(app).join("\n"), version_source(app), *(DEVICE_GEM_SOURCES + ["#{__dir__}/app.rb", app]).map { |file| File.read(file) }]
  File.write("#{OUT}/#{NAME}.rb", parts.join("\n\n"))
  compile_mrb("#{OUT}/#{NAME}.rb", "#{dir}/home/app.mrb")
  python = Dir["#{HOME_BENCH_DIR}/**/littlefs-python"].find { |path| File.executable?(path) } or abort "no littlefs-python in #{HOME_BENCH_DIR}"
  sh python, "create", "--fs-size=#{Integer(STORAGE_SIZE, 16)}", "--name-max=64", "--block-size=4096", dir, "#{OUT}/#{NAME}.storage.bin"
  File.binread("#{OUT}/#{NAME}.storage.bin")
end

def flash_image(path)
  flash = "\xFF".b * (16 << 20)
  JSON.parse(File.read("#{HOME_BENCH_DIR}/flasher_args.json"))["flash_files"].each do |offset, file|
    image = File.binread(File.expand_path(file, HOME_BENCH_DIR))
    flash[Integer(offset), image.bytesize] = image
  end
  storage = storage_image
  flash[Integer(STORAGE_OFFSET, 16), storage.bytesize] = storage
  File.binwrite(path, flash)
end

def free_port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }

class Bench
  attr_reader :hap_port, :rows

  def initialize
    @hap_port = free_port
    @log = "#{OUT}/#{NAME}.log"
    @rows = []
    socket = File.join(Dir.tmpdir, "home-bench-#{Process.pid}.sock")
    qemu_write_efuse_image("#{OUT}/#{NAME}.efuse.bin")
    flash_image("#{OUT}/#{NAME}.flash.bin")
    keyboard, @terminal = IO.pipe
    argv = QemuGate.argv(qemu: qemu_binary_path, flash: "#{OUT}/#{NAME}.flash.bin", efuse: "#{OUT}/#{NAME}.efuse.bin")
    @pid = Process.spawn(*argv, "-serial", "unix:#{socket},server=on,wait=off", "-nic", "user,model=open_eth,hostfwd=tcp:127.0.0.1:#{@hap_port}-:80",
                         in: keyboard, out: @log, err: "#{@log}.stderr")
    at_exit { stop }
    wait("the bench socket") { File.socket?(socket) }
    @uart = UNIXSocket.new(socket)
  end

  def stop
    return unless @pid
    Process.kill("TERM", @pid)
    Process.wait(@pid)
    @pid = nil
  end

  def log = File.binread(@log)

  def wait(what, seconds = 120)
    deadline = Time.now + seconds
    until (found = yield)
      crash = log[CRASH]
      raise "#{crash} while waiting for #{what}" if crash
      raise "no #{what} in #{seconds} s" if Time.now > deadline
      sleep 0.2
    end
    found
  end

  def tell(line) = @uart.write("#{line}\n")

  def ask(line, seconds = 30)
    tell(line)
    raise "no answer to #{line[0, 20]} in #{seconds} s: #{log[CRASH]}" unless @uart.wait_readable(seconds)
    JSON.parse(@uart.gets)
  end

  def measure(step)
    sleep 1
    @rows << { "step" => step, **ask("?ram") }
    puts format("%-28s free=%6d least=%6d largest=%6d psram=%7d", step, *@rows.last.values_at("free", "least", "largest", "psram"))
  end
end

class TlsServer
  attr_reader :ca, :port

  def initialize
    key = OpenSSL::PKey::RSA.new(2048)
    root = certificate("/CN=bench root", key, nil, nil)
    leaf_key = OpenSSL::PKey::RSA.new(2048)
    leaf = certificate("/CN=muse.test", leaf_key, root, key)
    context = OpenSSL::SSL::SSLContext.new
    context.add_certificate(leaf, leaf_key, [root])
    tcp = TCPServer.new("127.0.0.1", 0)
    @ca = root.to_pem
    @port = tcp.addr[1]
    server = OpenSSL::SSL::SSLServer.new(tcp, context)
    @held = []
    Thread.new do
      loop do
        client = server.accept
        client.gets
        client.write("pong\n")
        @held << client
      rescue OpenSSL::SSL::SSLError => e
        warn "tls server: #{e.message}"
      end
    end
  end

  private

  def certificate(name, key, issuer, issuer_key)
    made = OpenSSL::X509::Certificate.new
    made.version = 2
    made.serial = rand(1 << 32)
    made.subject = OpenSSL::X509::Name.parse(name)
    made.issuer = issuer ? issuer.subject : made.subject
    made.public_key = key
    made.not_before = Time.at(0)
    made.not_after = Time.now + 3650 * 86_400
    factory = OpenSSL::X509::ExtensionFactory.new(issuer || made, made)
    made.add_extension(factory.create_extension("basicConstraints", issuer ? "CA:FALSE" : "CA:TRUE", true))
    made.add_extension(factory.create_extension("subjectAltName", "DNS:muse.test")) if issuer
    made.sign(issuer_key || key, "SHA256")
  end
end

mkdir_p OUT
bench = Bench.new
bench.wait("a mode in the log") { bench.log.include?("mode: iPhone") }
sleep 1
raise "a new flash starts in home mode" if bench.ask("?mode")["home"]
unless ARGV.include?("new")
  raise "the setup was not kept" unless bench.ask(ARGV.include?("reset") ? "half" : "done")["done"]
end
bench.tell("home")
bench.wait("home mode") { bench.log.include?("mode: home") }
if ARGV.include?("reset")
  bench.wait("the SDK to erase the last owner's data and restart") { bench.log.include?("restarting (setup)") }
  bench.wait("home mode after the reset") { bench.log.scan("mode: home").size == 2 }
  bench.wait("the robot's app after the reset", 240) { bench.log.include?("home mode starting") }
  puts "PASS #{NAME}: the app and the mode are still there after a reset of the setup"
  exit
end
bench.wait("the SDK") { bench.log.match?(/HEAP (after wifi_scan|boot scan skipped)/) }
bench.wait("the robot's app") { bench.log.include?("home mode starting") }
bench.measure("the robot and the SDK are up")
bench.ask("done") if ARGV.include?("new")
net = bench.ask("net")
raise "no network" unless net["net"]
puts "the Ethernet, which only QEMU has, took #{net["took"]}"
bench.wait("HomeKit") { bench.log.include?("HomeKit started") }
bench.measure("HomeKit is up")
code = bench.ask("?code").fetch("code")
controller = HAP::Controller.new("127.0.0.1", bench.hap_port)
begin
  controller.pair(code)
rescue HAP::Error => e
  raise unless e.message.include?("M4: error 2")
  controller.pair(code)
end
controller.connect
bench.measure("paired, one session")
aid, iid = controller.switches.first
controller.write(aid, iid, true)
bench.measure("a switch made it speak")
server = TlsServer.new
session = bench.ask("!#{JSON.generate(ca: server.ca, port: server.port)}", 90)
puts "session: #{session}"
fits = session["connected"] && session["buffers"] == session["of"]
bench.measure(fits ? "a session with a TLS server" : "NO SESSION: no memory for TLS")
others = Array.new(fits ? 3 : 0) do
  other = controller.clone
  other.connect
  other
end
others.each { |other| 5.times { |i| other.write(aid, iid, i.odd?) } }
bench.measure("four HomeKit sessions") if fits
bench.measure("the tunnel into the home") if fits && bench.ask("tunnel")["tunnel"]
if fits
  session = bench.ask("!#{JSON.generate(ca: server.ca, port: server.port, voice: true)}", 90)
  puts "voice session: #{session}"
  raise "the voice session did not connect" unless session["connected"] && session["buffers"] == session["of"]
  bench.measure("the voice session's own TLS")
  puts "before the call: #{bench.ask("?call")}"
  raise "no call" unless bench.ask("call")["on"]
  sleep 8
  bench.measure("a call")
  puts "call: #{bench.ask("?call")}"
  raise "the call did not end" if bench.ask("hang up")["on"]
  bench.measure("after the call")
  puts "call: #{bench.ask("?call")}"
end
File.write("#{OUT}/#{NAME}.json", JSON.pretty_generate(bench.rows))
low = bench.ask("?low")
puts "the lowest total of free internal RAM: #{low}" unless low.empty?
stacks = bench.rows.last["stacks"].sort_by { |_, left| left }
puts "stack left: #{stacks.map { |task, left| "#{task}=#{left}" }.join(" ")}"
puts fits ? "PASS #{NAME}" : "DOES NOT FIT #{NAME}"
