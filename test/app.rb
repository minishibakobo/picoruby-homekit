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
fan.on do
  puts "[RUBY] FAN ON"
  lamp.update(true)
  room.update(-12.34)
  air.update(100)
  hall.update(true)
  door.update(true)    # open
end
fan.off do
  puts "[RUBY] FAN OFF"
  lamp.update(false)
  room.update(3)
  air.update(0)
  hall.update(false)
  door.update(false)    # closed
end

HomeKit::Accessory.new("PicoRuby", lamp, fan, room, air, hall, door, setup_code: "111-22-333").run
