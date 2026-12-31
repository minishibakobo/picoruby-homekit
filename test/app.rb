require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] ON" }
lamp.off { puts "[RUBY] OFF" }

restarted = File.exist?("/home/started")
File.open("/home/started", "w") { |file| file.write("1") }
fan = HomeKit::Switch.new(restarted ? "Big fan" : "Fan")
fan.on  { puts "[RUBY] FAN ON" }
fan.off { puts "[RUBY] FAN OFF" }

HomeKit::Accessory.new("PicoRuby", lamp, fan, setup_code: "111-22-333").run
