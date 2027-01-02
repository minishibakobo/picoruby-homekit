# Shows a lamp and four sensors in the Home app. The board has no sensors, so KEY2 plays them.
require "homekit"
require "gpio"
require "rmt"

power = GPIO.new(40, GPIO::OUT)
power.write(1)
sleep_ms 10
leds = RMT.new(21, t0h_ns: 300, t0l_ns: 900, t1h_ns: 600, t1l_ns: 600, reset_ns: 40000)
leds.write([0] * 6)
key = GPIO.new(17, GPIO::IN | GPIO::PULL_UP)

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { leds.write([40] * 6) }
lamp.off { leds.write([0] * 6) }
room = HomeKit::TemperatureSensor.new("Room").update(21.5)
air = HomeKit::HumiditySensor.new("Air").update(46)
hall = HomeKit::MotionSensor.new("Hall")
door = HomeKit::ContactSensor.new("Door")

board = HomeKit::Accessory.new("PicoRuby", lamp, room, air, hall, door, setup_code: "111-22-333").start
held = false
winter = false

while true
  board.process
  if key.low? != held
    held = !held
    hall.update(held)
    door.update(held)
    if held
      winter = !winter
      room.update(winter ? -12.3 : 21.5)
      air.update(winter ? 80 : 46)
    end
  end
  sleep_ms 20
end
