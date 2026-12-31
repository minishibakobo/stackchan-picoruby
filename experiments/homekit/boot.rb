require_relative "device"

LEAST_FREE = 10_000
WATCH_SECONDS = 30
device = Device.new(File.expand_path(ARGV.fetch(0)))
at_exit { device.stop }

begin
  device.boot
  deadline = Time.now + 90
  until (ready = device.log[/\[RUBY\] ready .*/])
    raise "the VM did not reach the app in 90 s" if Time.now > deadline
    sleep 0.2
  end
  sleep WATCH_SECONDS
  log = device.log
  raise "it crashed" if log.match?(/Guru Meditation|abort\(\) was called|assert failed|stack overflow|Rebooting|Error\)$/)
  starts = log.scan(/^rst:0x|\[RUBY\] ready/).tally
  raise "it started again: #{starts}" if starts.values.any? { |count| count > 1 }
  heaps = log.scan(/\[HEAP\] free=(\d+) least=(\d+)/).map { |row| row.map(&:to_i) }
  raise "no heap report" if heaps.empty?
  least = heaps.map(&:last).min
  raise "only #{least} bytes were left, want #{LEAST_FREE}" if least < LEAST_FREE
  puts ready, "free=#{heaps.last.first} least=#{least} online=#{device.online?}", "PASS"
rescue => e
  abort "FAIL #{e.message}"
end
