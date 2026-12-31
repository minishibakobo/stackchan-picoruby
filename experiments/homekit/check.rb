require "fileutils"
require_relative "controller/hap_controller"

CODE = "111-22-333"
BUILD = File.expand_path(ARGV.fetch(0))
ON_LOG = Regexp.new(ARGV.fetch(1, '\[RUBY\] ON'))
OFF_LOG = Regexp.new(ARGV.fetch(2, '\[RUBY\] OFF'))
LEAST_FREE = 10_000
LOSS = 512
KEPT = "#{BUILD}/controller.bin"

if File.read("#{BUILD}/sdkconfig").include?("CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG=y")
  require_relative "device"
  TARGET = Device.new(BUILD)
else
  require_relative "qemu"
  TARGET = Qemu.new(BUILD)
end

def log = TARGET.log

def report = TARGET.report

def step(name)
  from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  File.write("#{BUILD}/steps.log", "#{name} at=#{report.bytesize}\n", mode: "a")
  yield
  puts format("ok   %-55s %.2fs", name, Process.clock_gettime(Process::CLOCK_MONOTONIC) - from)
rescue => e
  puts "FAIL #{name}: #{e.class}: #{e.message}"
  exit 1
end

def wait_for(what, seconds = 60)
  deadline = Time.now + seconds
  until yield
    raise "no #{what} in #{seconds} s" if Time.now > deadline
    raise "the firmware crashed" if log.match?(/Guru Meditation|abort\(\) was called|assert failed|stack overflow|Rebooting|Error\)$/)
    sleep 0.1
  end
end

def started
  wait_for("start", 90) { log.include?("HAP Started") && TARGET.online? }
end

def refused(pattern)
  yield
  raise "it was accepted"
rescue HAP::Error => e
  raise unless e.message.match?(pattern)
end

def calls = log.scan(Regexp.union(ON_LOG, OFF_LOG)).map { |line| ON_LOG.match?(line) }

def writes_reach(controller, values)
  before = calls.size
  aid, iid = controller.switch
  values.each { |value| controller.write(aid, iid, value) }
  wait_for("block for every write", 10) { calls.size >= before + values.size }
  sleep 0.5
  raise "wrote #{values}, called #{calls.drop(before)}" unless calls.drop(before) == values
  raise "the switch reads back wrong" unless [values.last, values.last ? 1 : 0].include?(controller.read(aid, iid))
end

def heaps(text) = text.scan(/\[HEAP\] free=(\d+) least=(\d+)/).map { |row| row.map(&:to_i) }

def settled_free
  at = report.bytesize
  wait_for("heap reports", 30) { heaps(report.byteslice(at..)).size >= 4 }
  heaps(report.byteslice(at..)).map(&:first).max
end

def enough_ram
  least = heaps(report).map(&:last).min
  raise "only #{least} bytes were left, want #{LEAST_FREE}" if ENV["RAM_FLOOR"] != "off" && least < LEAST_FREE
end

File.write("#{BUILD}/steps.log", "")
at_exit { TARGET.stop }
TARGET.boot
controller = HAP::Controller.new(nil, nil)

step("boot to HAP Started with an IP") { started }
step("mDNS announces it") { wait_for("sf=0 or 1") { TARGET.announced?(1) || (File.exist?(KEPT) && TARGET.announced?(0)) } }
controller.reach(TARGET.host, TARGET.port)
if File.exist?(KEPT) && TARGET.announced?(0)
  step("remove the pairing an earlier check left") do
    controller.restore(File.binread(KEPT))
    controller.connect
    controller.unpair
    wait_for("sf=1") { TARGET.announced?(1) }
  end
end
step("a wrong code is refused") { refused(/M4: error 2/) { controller.pair("999-88-777") } }
step("a write without a session is refused") do
  status, = HAP::Connection.new(TARGET.host, TARGET.port).request("PUT", "/characteristics", '{"characteristics":[]}')
  raise "status #{status}" unless status == 470
end
step("pair with #{CODE}") do
  controller.pair(CODE)
rescue HAP::Error => e
  raise unless e.message.match?(/M4: error 2/)
  puts "     refused once, the SDK's 1 in 256; again"
  controller.pair(CODE)
end
File.binwrite(KEPT, controller.keep)
step("open the encrypted session") { controller.connect }
step("ON and OFF reach their blocks") { writes_reach(controller, [true, false]) }
step("ten writes in a row keep their order") { writes_reach(controller, [true, false] * 5) }
step("mDNS announces it is paired") { wait_for("sf=0") { TARGET.announced?(0) } }
free = nil
step("RAM before many writes") { free = settled_free }
step("two hundred writes keep their order") { 20.times { writes_reach(controller, [true, false] * 5) } }
step("two hundred writes lose no RAM") do
  lost = free - settled_free
  raise "lost #{lost} bytes" if lost > LOSS
end
step("stacks after all that") { at = report.bytesize; wait_for("report", 30) { report.byteslice(at..).include?("[STACK]") } && sleep(0.5) }
step("at least #{LEAST_FREE} bytes were always free") { enough_ram }
controller.close
File.binwrite("#{BUILD}/heap-paired.log", report)
TARGET.boot(fresh: false)
step("reboot") { started }
step("mDNS announces it is still paired") { wait_for("sf=0") { TARGET.announced?(0) } }
step("the pairing survives the reboot") { controller.connect }
step("ON and OFF reach their blocks") { writes_reach(controller, [true, false]) }
step("removing the pairing opens it for the next one") do
  controller.unpair
  wait_for("sf=1") { TARGET.announced?(1) }
end
File.delete(KEPT)
step("the removed controller is refused") { refused(/M4: error|M2: error/) { controller.connect } }
puts "PASS"
