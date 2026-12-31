require_relative "device"

SECONDS = Integer(ARGV.fetch(1, "540"))
CRASH = /Guru Meditation|abort\(\) was called|assert failed|stack overflow|Rebooting|Error\)$/
$stdout.sync = true
device = Device.new(File.expand_path(ARGV.fetch(0)))
at_exit { device.stop }
device.boot
from = Time.now
say = ->(text) { puts format("%4ds %s", Time.now - from, text) }
sleep 0.2 until device.log.include?("[RUBY] ready") && device.online? || Time.now - from > 60
device.online? or abort "FAIL the board is not on the network"
say.("ready for the iPhone")
paired = false
told = 0
while Time.now - from < SECONDS
  log = device.log
  abort "FAIL the firmware crashed" if log.match?(CRASH)
  calls = log.scan(/\[RUBY\] (ON|OFF)/).flatten
  calls.drop(told).each { |call| say.("the block was called: #{call}") }
  told = calls.size
  unless paired
    paired = device.announced?(0)
    say.("paired") if paired
  end
  if paired && calls.each_cons(2).count(%w[ON OFF]) >= 2
    sleep 3
    least = device.report.scan(/least=(\d+)/).flatten.map(&:to_i).min
    say.("least free RAM: #{least}")
    puts "PASS paired, and ON and OFF reached their blocks twice"
    exit
  end
  sleep 0.5
end
abort "FAIL paired=#{paired} calls=#{told} in #{SECONDS} s"
