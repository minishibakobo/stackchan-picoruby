# Plays Muse's side of the control session on a BENCH=1 build under QEMU: ruby check.rb <build dir>
# SHORT_OF_RAM=1 is for a build known to lack the RAM for a session: it must run short, and Ruby must survive it.
require "openssl"
require_relative "qemu"

BUILD = File.expand_path(ARGV.fetch(0))
SHORT = ENV["SHORT_OF_RAM"] == "1"
CRASH = /Guru Meditation|abort\(\) was called|assert failed|stack overflow|CORRUPT HEAP|Rebooting/

# The other end of the control session's TLS: a root and an intermediate of RSA 2048, a leaf of P-256, TLS 1.2.
class Server
  attr_reader :port, :ca

  def initialize
    root_key = OpenSSL::PKey::RSA.new(2048)
    root = certificate("muse root", root_key, nil, root_key)
    middle_key = OpenSSL::PKey::RSA.new(2048)
    middle = certificate("muse intermediate", middle_key, root, root_key)
    leaf_key = OpenSSL::PKey::EC.generate("prime256v1")
    leaf = certificate("muse.test", leaf_key, middle, middle_key)
    @ca = root.to_pem
    context = OpenSSL::SSL::SSLContext.new
    context.max_version = OpenSSL::SSL::TLS1_2_VERSION
    context.add_certificate(leaf, leaf_key, [middle])
    tcp = TCPServer.new("127.0.0.1", 0)
    @port = tcp.addr[1]
    server = OpenSSL::SSL::SSLServer.new(tcp, context)
    Thread.new { loop { answer(server) } }
  end

  private

  def answer(server)
    client = server.accept
    client.puts("pong") if client.gets == "ping\n"
    (@clients ||= []) << client
  rescue OpenSSL::SSL::SSLError, SystemCallError => e
    warn "TLS server: #{e.message}"
  end

  def certificate(name, key, issuer, issuer_key)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = rand(1..2**64)
    cert.subject = OpenSSL::X509::Name.new([["CN", name]])
    cert.issuer = issuer ? issuer.subject : cert.subject
    cert.public_key = key
    cert.not_before = Time.at(0)
    cert.not_after = Time.utc(2049)
    extensions = OpenSSL::X509::ExtensionFactory.new(issuer || cert, cert)
    leaf = name.include?(".")
    cert.add_extension(extensions.create_extension("basicConstraints", leaf ? "CA:FALSE" : "CA:TRUE", true))
    cert.add_extension(extensions.create_extension("subjectAltName", "DNS:#{name}")) if leaf
    cert.sign(issuer_key, OpenSSL::Digest.new("SHA256"))
  end
end

class Gadget
  attr_reader :ram

  def initialize(build)
    @build = build
    @buffer = +""
    @lines = []
    @ids = 0
    @pid = boot(build)
    at_exit { stop(@pid) }
    @socket = connect
  end

  def log = File.binread("#{@build}/qemu.log")

  def ask(line, key, seconds = 10)
    @socket.write("#{line}\n")
    take(seconds, line) { |message| message.key?(key) }
  end

  def send_invoke(command, params = {})
    id = "req-#{@ids += 1}"
    message = { "type" => "req", "method" => "link.invoke", "id" => id, "command" => command, "params" => params }
    @socket.write("#{JSON.generate(message)}\n")
    id
  end

  def result(id, seconds = 15) = take(seconds, id) { |message| message["method"] == "link.result" && message["id"] == id }

  def invoke(command, params = {}) = result(send_invoke(command, params))

  def silent?(id, seconds)
    result(id, seconds)
    false
  rescue Timeout
    true
  end

  class Timeout < StandardError; end

  private

  def connect
    100.times do
      return UNIXSocket.new("#{@build}/bench.sock")
    rescue Errno::ENOENT, Errno::ECONNREFUSED
      sleep 0.05
    end
    raise "QEMU did not start: #{File.read("#{@build}/qemu.err")}"
  end

  def take(seconds, what)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    loop do
      found = @lines.index { |message| yield message }
      return @lines.delete_at(found) if found
      raise "the firmware crashed: #{log[CRASH]}" if log.match?(CRASH)
      left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raise Timeout, "no answer to #{what} in #{seconds} s" if left <= 0
      read_lines if @socket.wait_readable([left, 0.2].min)
    end
  end

  def read_lines
    @buffer << @socket.readpartial(65_536)
    while (line = @buffer.slice!(/\A.*\n/))
      @lines << JSON.parse(line)
    end
  end
end

def step(name)
  from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  yield
  puts format("ok   %-62s %6.2fs", name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - from)
rescue => e
  puts "FAIL #{name}: #{e.class}: #{e.message}"
  exit 1
end

def same(got, want)
  raise "got #{got.inspect}, want #{want.inspect}" unless got == want
end

def fails(answer, pattern)
  raise "got #{answer.inspect}, want an error #{pattern.inspect}" unless answer["ok"] == false && answer["error"].to_s.match?(pattern)
end

RUBY = File.foreach("#{BUILD}/sdkconfig").any? { |line| line.start_with?("CONFIG_MUSE_RUBY_HEAP_KB=") }
@gadget = Gadget.new(BUILD)
@rams = {}
at_exit { File.write("#{BUILD}/ram.json", JSON.pretty_generate(@rams)) }
def ram(name) = @rams[name] = @gadget.ask("?ram", "ram")

step("boot until the SDK has its control session's queue") do
  60.times { break if @gadget.ask("?ready", "ready", 30)["ready"] || !sleep(0.25) }
  same(@gadget.ask("?ready", "ready")["ready"], true)
  sleep 3
end
ram("booted")
step("device.health, the SDK's own command, answers") { same(@gadget.invoke("device.health")["ok"], true) }
step("an unknown command is refused by the SDK") { fails(@gadget.invoke("no.such"), /unsupported|unknown/i) }

if RUBY
  step("link.register offers the blocks, within 8 KB") do
    registration = @gadget.ask("?register", "params")
    commands = registration["params"]["commands_v2"]
    same(commands.keys.grep(/\Abench\./).size, 8)
    same(commands["bench.add"]["required"], { "a" => { "type" => "integer" }, "b" => { "type" => "integer" } })
    same(commands["bench.sleep"]["timeout_ms"], 3000)
    same(@gadget.invoke("bench.refused")["payload"]["why"].to_s.include?("bench.ninth"), true)
  end
  step("a block gets the params and its Hash comes back") { same(@gadget.invoke("bench.add", "a" => 40, "b" => 2), { "method" => "link.result", "id" => "req-4", "ok" => true, "payload" => { "sum" => 42 } }) }
  step("every kind of JSON value goes in and out") do
    params = { "s" => "日本語 \"\\\n", "i" => -7, "f" => 0.5, "t" => true, "n" => nil, "a" => [1, "2", [3]], "h" => { "k" => {} } }
    same(@gadget.invoke("bench.echo", params)["payload"], { "params" => params })
  end
  step("no params are an empty Hash") { same(@gadget.invoke("bench.echo", nil)["payload"], { "params" => {} }) }
  step("a block that raises answers with its exception") { fails(@gadget.invoke("bench.raise"), /\AArgumentError: from the block\z/) }
  step("a block that returns no Hash is an error") { fails(@gadget.invoke("bench.not_hash"), /TypeError.*Integer/) }
  step("a result JSON has no form for is an error") { fails(@gadget.invoke("bench.not_json"), /TypeError/) }
  step("eight at once are answered in order") do
    ids = Array.new(8) { @gadget.send_invoke("bench.count") }
    same(ids.map { |id| @gadget.result(id)["payload"]["count"] }, (1..8).to_a)
  end
  step("a block that is too slow: one timeout, no late answer") do
    id = @gadget.send_invoke("bench.sleep", "ms" => 2000)
    from = Time.now
    fails(@gadget.result(id), /did not answer in time/)
    raise "after #{Time.now - from} s" unless (0.8..1.6).cover?(Time.now - from)
    same(@gadget.silent?(id, 2), true)
  end
  step("a call that waited past its time is not run") do
    slow = @gadget.send_invoke("bench.sleep", "ms" => 1800)
    waiting = @gadget.send_invoke("bench.sleep", "ms" => 1)
    fails(@gadget.result(slow), /did not answer in time/)
    fails(@gadget.result(waiting), /did not answer in time/)
    same(@gadget.invoke("bench.count")["payload"]["count"], 9)
  end
  step("more calls than there is room for are refused, the rest answered") do
    ids = [@gadget.send_invoke("bench.sleep", "ms" => 600)] + Array.new(9) { @gadget.send_invoke("bench.count") }
    answers = ids.map { |id| @gadget.result(id) }
    same(answers.count { |answer| answer["error"].to_s.include?("too many Ruby commands") }, 2)
    same(answers.count { |answer| answer["ok"] }, 8)
  end
  step("an answer for a session that ended is dropped") do
    id = @gadget.send_invoke("bench.sleep", "ms" => 500)
    @gadget.ask("?new_session", "session")
    same(@gadget.silent?(id, 1.5), true)
    same(@gadget.invoke("bench.add", "a" => 1, "b" => 1)["payload"]["sum"], 2)
  end
  before = ram("before 500 calls")
  step("500 calls, one after another") do
    500.times { |i| same(@gadget.invoke("bench.add", "a" => i, "b" => i)["payload"]["sum"], i * 2) }
  end
  after = ram("after 500 calls")
  step("they leave no memory behind") do
    lost = before["ram"]["free"] - after["ram"]["free"]
    raise "#{lost} bytes" if lost > 512
  end
end
server = Server.new
session = @gadget.ask("!#{JSON.generate("ca" => server.ca, "port" => server.port)}", "session", 40)["session"]
@rams["session"] = @gadget.ask("?ram", "ram").merge("session" => session)
step("a control session's TLS and buffers #{SHORT ? "do not fit" : "fit"} beside all that") do
  same(session["connected"] && session["buffers"] == session["of"], !SHORT)
end
if RUBY
  step("50 calls during the session") do
    50.times { |i| same(@gadget.invoke("bench.add", "a" => i, "b" => i)["payload"]["sum"], i * 2) }
  end
end
ram("end")
puts "PASS"
