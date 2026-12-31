require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] ON" }
lamp.off { puts "[RUBY] OFF" }

accessory = HomeKit::Accessory.new("PicoRuby", lamp, setup_code: "111-22-333").start
GC.start
puts "[RUBY] ready #{PicoRubyVM.memory_statistics}"
while true
  accessory.process
  sleep_ms 20
end
