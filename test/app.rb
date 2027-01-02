require "homekit"

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "[RUBY] ON" }
lamp.off { puts "[RUBY] OFF" }

restarted = File.exist?("/home/started")
File.open("/home/started", "w") { |file| file.write("1") }
fan = HomeKit::Switch.new(restarted ? "Big fan" : "Fan")
room = HomeKit::TemperatureSensor.new("Room").update(21.46)
air = HomeKit::HumiditySensor.new("Air").update(45.6)
hall = HomeKit::MotionSensor.new("Hall")
door = HomeKit::ContactSensor.new("Door")
strip = HomeKit::ColorLight.new("Strip").update(hue: 30, saturation: 50)
strip.on { |brightness, hue, saturation| puts "[RUBY] STRIP #{brightness} #{hue} #{saturation}" }
strip.off { puts "[RUBY] STRIP OFF" }
desk = HomeKit::Light.new("Desk")
desk.off { puts "[RUBY] DESK OFF" }
desk.on do |brightness|
  puts "[RUBY] DESK #{brightness}"
  if brightness == 1    # keeps the program busy, and then changes the other light
    sleep_ms 2000
    strip.update(brightness: 55)
  end
end
fan.on do
  puts "[RUBY] FAN ON"
  lamp.update(true)
  room.update(-12.34)
  air.update(100)
  hall.update(true)
  door.update(true)    # open
  desk.update(true, brightness: 20)
  strip.update(true, brightness: 30, hue: 120, saturation: 80)
end
fan.off do
  puts "[RUBY] FAN OFF"
  lamp.update(false)
  room.update(3)
  air.update(0)
  hall.update(false)
  door.update(false)    # closed
  desk.update(false, brightness: 90)
  strip.update(false, brightness: 100, hue: 360, saturation: 0)
end

HomeKit::Accessory.new("PicoRuby", lamp, fan, room, air, hall, door, strip, desk, setup_code: "111-22-333").run
