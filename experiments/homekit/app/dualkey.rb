require "homekit"
require "gpio"
require "adafruit_sk6812"

power = GPIO.new(40, GPIO::OUT)
power.write(1)
sleep_ms 10
led = RMT.new(21, t0h_ns: 300, t0l_ns: 900, t1h_ns: 600, t1l_ns: 600, reset_ns: 40000)
led.write([0] * 6)

lamp = HomeKit::Switch.new("Lamp")
lamp.on do
  led.write([40] * 6)
  puts "[RUBY] ON"
end
lamp.off do
  led.write([0] * 6)
  puts "[RUBY] OFF"
end

accessory = HomeKit::Accessory.new("PicoRuby", lamp, setup_code: "111-22-333").start
GC.start
puts "[RUBY] ready #{PicoRubyVM.memory_statistics}"
while true
  accessory.process
  sleep_ms 20
end
