require "homekit"
require "gpio"
require "rmt"

power = GPIO.new(40, GPIO::OUT)
power.write(1)
sleep_ms 10
leds = RMT.new(21, t0h_ns: 300, t0l_ns: 900, t1h_ns: 600, t1l_ns: 600, reset_ns: 40000)
leds.write([0] * 6)

lamp = HomeKit::Switch.new("Lamp")
lamp.on  { leds.write([40] * 6) }
lamp.off { leds.write([0] * 6) }

HomeKit::Accessory.new("PicoRuby", lamp, setup_code: "111-22-333").run
