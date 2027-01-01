require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] ON" }
lamp.off { puts "[RUBY] OFF" }

restarted = File.exist?("/home/started")
File.open("/home/started", "w") { |file| file.write("1") }
fan = HomeKit::Switch.new(restarted ? "Big fan" : "Fan")
fan.on do
  puts "[RUBY] FAN ON"
  lamp.update(true)
end
fan.off do
  puts "[RUBY] FAN OFF"
  lamp.update(false)
end

HomeKit::Accessory.new("PicoRuby", lamp, fan, setup_code: "111-22-333").run
