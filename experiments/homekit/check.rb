# Pairs with a build under QEMU and writes its switch: ruby check.rb <build dir> [on pattern] [off pattern]
require_relative "qemu"
require_relative "controller/hap_controller"

CODE = "111-22-333"
BUILD = File.expand_path(ARGV.fetch(0))
ON_LOG = Regexp.new(ARGV.fetch(1, '\[RUBY\] ON'))
OFF_LOG = Regexp.new(ARGV.fetch(2, '\[RUBY\] OFF'))
PORT = Integer(ENV.fetch("HAP_PORT", "18080"))

def log = File.binread("#{BUILD}/qemu.log")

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

def announced?(flag) = File.binread("#{BUILD}/qemu.pcap").match?(/_hap.*\bsf=#{flag}\b/mn)

def started
  wait_for("start") { log.include?("HAP Started") && log.include?("qemu_eth: IP") }
end

def refused(pattern)
  yield
  raise "it was accepted"
rescue HAP::Error => e
  raise unless e.message.match?(pattern)
end

def report = File.binread("#{BUILD}/heap.log")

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

File.write("#{BUILD}/steps.log", "")
File.write("#{BUILD}/heap.log", "")
at_exit { stop(@qemu) if @qemu }
@qemu = boot(BUILD)
controller = HAP::Controller.new("127.0.0.1", PORT)

step("boot to HAP Started with an IP") { started }
step("mDNS announces an unpaired _hap._tcp") { wait_for("sf=1") { announced?(1) } }
step("a wrong code is refused") { refused(/M4: error 2/) { controller.pair("999-88-777") } }
step("a write without a session is refused") do
  status, = HAP::Connection.new("127.0.0.1", PORT).request("PUT", "/characteristics", '{"characteristics":[]}')
  raise "status #{status}" unless status == 470
end
step("pair with #{CODE}") { controller.pair(CODE) }
step("open the encrypted session") { controller.connect }
step("ON and OFF reach their blocks") { writes_reach(controller, [true, false]) }
step("ten writes in a row keep their order") { writes_reach(controller, [true, false] * 5) }
step("mDNS announces it is paired") { wait_for("sf=0") { announced?(0) } }
step("two hundred writes keep their order") { 20.times { writes_reach(controller, [true, false] * 5) } }
step("stacks after all that") { at = report.bytesize; wait_for("report", 30) { report.byteslice(at..).include?("[STACK]") } && sleep(0.5) }
controller.close
stop(@qemu)
@qemu = nil
FileUtils.cp("#{BUILD}/heap.log", "#{BUILD}/heap-paired.log")
@qemu = boot(BUILD, fresh: false)
step("reboot") { started }
step("the pairing survives the reboot") { controller.connect }
step("ON and OFF reach their blocks") { writes_reach(controller, [true, false]) }
puts "PASS"
