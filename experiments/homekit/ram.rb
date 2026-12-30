# Free internal RAM per step of check.rb: ruby ram.rb <build dir>
build = ARGV.fetch(0)
log = File.binread("#{build}/heap-paired.log")
steps = File.readlines("#{build}/steps.log").map { |line| line.match(/(.*) at=(\d+)/).captures }
steps = steps.take_while { |name, _| name != "reboot" }
steps.each_with_index do |(name, from), i|
  part = log.byteslice(Integer(from)...(steps[i + 1] ? Integer(steps[i + 1][1]) : log.bytesize))
  heaps = part.scan(/\[HEAP\] free=(\d+) least=(\d+) largest=(\d+)/).map { |row| row.map(&:to_i) }
  next puts format("%-45s -", name) if heaps.empty?
  puts format("%-45s free=%d least=%d largest=%d", name, heaps.last[0], heaps.map { |h| h[1] }.min, heaps.last[2])
end
puts File.binread("#{build}/qemu.log").scan(/\[WIFI\].*/)
puts "stack left: " + log.scan(/\[STACK\] (.+)=(\d+)/).to_h.map { |task, left| "#{task}=#{left}" }.join(" ")
