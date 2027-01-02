# Makes a color light of the board's LEDs. KEY2 changes the brightness.
require "homekit"
require "gpio"
require "rmt"

FULL = 80 # of 255, which is too bright to look at

# The green, red and blue of one LED, from 0 to FULL
def grb(brightness, hue, saturation)
  [3, 5, 1].map do |offset|
    part = (offset + hue / 60.0) % 6
    gray = [part, 4 - part, 1].min
    gray = 0 if gray < 0
    (FULL * brightness / 100.0 * (1 - gray * saturation / 100.0)).round
  end
end

power = GPIO.new(40, GPIO::OUT)
power.write(1)
sleep_ms 10
leds = RMT.new(21, t0h_ns: 300, t0l_ns: 900, t1h_ns: 600, t1l_ns: 600, reset_ns: 40000)
leds.write([0] * 6)
key = GPIO.new(17, GPIO::IN | GPIO::PULL_UP)

light = HomeKit::ColorLight.new("Light")
show = Proc.new { leds.write(grb(light.brightness, light.hue, light.saturation) * 2) }
light.on { show.call }
light.off { leds.write([0] * 6) }

board = HomeKit::Accessory.new("PicoRuby", light, setup_code: "111-22-333").start
held = false

while true
  board.process
  if key.low? != held
    held = !held
    if held
      light.update(true, brightness: light.brightness > 50 ? 50 : light.brightness > 10 ? 10 : 100)
      show.call
    end
  end
  sleep_ms 20
end
