require "open3"
require_relative "device"

LOOK_ONLY = ARGV[1] == "--look"
device = Device.new(File.expand_path(ARGV.fetch(0)))
at_exit { device.stop }

def wait_for(device, pattern, seconds)
  deadline = Time.now + seconds
  until device.log.match?(pattern)
    raise "no answer from the board in #{seconds} s" if Time.now > deadline
    sleep 0.1
  end
end

def known_networks
  ports, = Open3.capture2("/usr/sbin/networksetup", "-listallhardwareports")
  card = ports[/Hardware Port: Wi-Fi\nDevice: (\S+)/, 1] or raise "this Mac has no Wi-Fi"
  names, = Open3.capture2("/usr/sbin/networksetup", "-listpreferredwirelessnetworks", card)
  names.b.lines.drop(1).map { |line| line.strip }
end

def password_of(name)
  secret, _, status = Open3.capture3("/usr/bin/security", "find-generic-password", "-D", "AirPort network password", "-a", name, "-w")
  raise "the Keychain gave no password (status #{status.exitstatus})" unless status.success?
  secret.chomp
end

begin
  device.boot
  wait_for(device, /\[WIFI\] (?:waiting for a network|joined)/, 30)
  if device.online?
    puts "PASS already joined"
    exit
  end
  device.send_line("SCAN")
  wait_for(device, /\[SCAN\] end/, 15)
  seen = device.log.scan(/\[SCAN\] ((?:\h\h)+) /).flatten.uniq.map { |hex| [hex].pack("H*") }
  usable = known_networks & seen
  puts "2.4 GHz networks the board sees: #{seen.size}, of them known to this Mac: #{usable.size}"
  raise "no network that both know" if usable.empty?
  if LOOK_ONLY
    puts "PASS"
    exit
  end
  secret = password_of(usable.first)
  device.boot
  wait_for(device, /\[WIFI\] waiting for a network/, 30)
  device.send_line("JOIN #{usable.first.unpack1("H*")} #{secret.unpack1("H*")}")
  secret.clear
  wait_for(device, /\[WIFI\] (?:joined|could not join)/, 45)
  raise "the board could not join" unless device.online?
  puts "PASS joined, and the board keeps the network"
rescue => e
  abort "FAIL #{e.message}"
end
