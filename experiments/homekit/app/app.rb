require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] ON" }
lamp.off { puts "[RUBY] OFF" }

HomeKit::Accessory.new("PicoRuby", lamp, setup_code: "111-22-333").run
