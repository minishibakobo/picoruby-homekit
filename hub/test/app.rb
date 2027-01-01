# The accessory of the test. The fan changes the lamp by itself, and nothing but the hub moves the heater.
require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] LAMP ON" }
lamp.off { puts "[RUBY] LAMP OFF" }

fan = HomeKit::Switch.new("Fan")
fan.on do
  puts "[RUBY] FAN ON"
  lamp.update(true)
end
fan.off do
  puts "[RUBY] FAN OFF"
  lamp.update(false)
end

heater = HomeKit::Switch.new("Heater")
heater.on  { puts "[RUBY] HEATER ON" }
heater.off { puts "[RUBY] HEATER OFF" }

HomeKit::Accessory.new("PicoRuby", lamp, fan, heater, setup_code: "111-22-333").run
