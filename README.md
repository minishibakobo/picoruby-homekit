# picoruby-homekit

Make your own HomeKit devices in Ruby.

Write what should happen in a Ruby block, and control it from the Home app on your iPhone.

```ruby
require "homekit"
require "gpio"

relay = GPIO.new(5, GPIO::OUT)

fan = HomeKit::Switch.new("Fan")
fan.on  { relay.write(1) }
fan.off { relay.write(0) }

HomeKit::Accessory.new("Desk", fan, setup_code: "482-15-937").run
```

Run this on an ESP32-S3 board whose firmware has picoruby-homekit, add the board to the Home app, and a switch appears
there. Turn it on, and the block runs on the board.

A lamp, a fan, a pump, a machine you built: if PicoRuby can drive it on your board, the Home app can turn it on and off.
It can set the brightness and the color of a light, and show what your sensors measure: the temperature, the humidity,
whether something moves, and whether a door is open.

The iPhone and the board talk directly over your Wi-Fi, so you need no server, no cloud account and no home hub.

picoruby-homekit is an mrbgem, a library that you build into [PicoRuby](https://github.com/picoruby/picoruby), the small
Ruby for microcontrollers. HomeKit has many kinds of accessories; this mrbgem supports switches, lights, and
sensors for temperature, humidity, motion and contact.

To see it work first, try the [example](example/README.md), a complete firmware for one board.

## Requirements

- An ESP32-S3 board. PSRAM is not needed. Other ESP32 chips are untested.
- [R2P2-ESP32](https://github.com/picoruby/R2P2-ESP32), PicoRuby's firmware for the ESP32, built with the mruby VM.
- [esp-homekit-sdk](https://github.com/espressif/esp-homekit-sdk), Espressif's HomeKit library.
- [ESP-IDF](https://docs.espressif.com/projects/esp-idf/en/v5.5.4/esp32s3/get-started/) v5.5.4. Other versions are untested.

The [`Rakefile`](Rakefile) names the commits of R2P2-ESP32 and esp-homekit-sdk that are tested together.

## Installation

Start from a checkout of R2P2-ESP32 that you can build.

1. Add the mrbgem to `components/picoruby-esp32/build_config/xtensa-esp-picoruby.rb`, inside the `MRuby::CrossBuild` block:

   ```ruby
   conf.gem gemdir: '/path/to/picoruby-homekit'
   ```

2. Add the SDK to `CMakeLists.txt`. This line goes before `include(...)`:

   ```cmake
   set(EXTRA_COMPONENT_DIRS /path/to/esp-homekit-sdk/components/homekit)
   ```

   These lines go after `project(...)`:

   ```cmake
   idf_component_get_property(picoruby_lib picoruby-esp32 COMPONENT_LIB)
   target_link_libraries(${picoruby_lib} PRIVATE idf::esp_hap_core idf::esp_hap_apple_profiles)
   ```

3. Set `CONFIG_LWIP_MAX_SOCKETS` to 11 or more in `sdkconfig.defaults`. On a board without PSRAM, also copy the
   `CONFIG_ESP_WIFI_*` settings from the example's [`sdkconfig.defaults`](example/firmware/sdkconfig.defaults). They leave
   more RAM for HomeKit, and running without them is untested.

4. Check the partition table. It needs an `nvs` partition, where the pairing is kept, and an app partition of at least
   2 MB. The table of R2P2-ESP32 has both. The example's
   [`partitions.csv`](example/firmware/partitions.csv) gives the app more room, on a board with 8 MB of flash.

5. Build on your computer, not in Docker, with the mruby VM. These are tasks of R2P2-ESP32, for CRuby's rake:

   ```sh
   rake native:setup_esp32s3
   rake native:picoruby:build
   ```

## Usage

Connect the board to Wi-Fi before you call `run`; the mrbgem does not do it. The example connects in C before PicoRuby
starts: [`board_wifi.c`](example/components/board_wifi/board_wifi.c). Connecting from Ruby is untested.

R2P2-ESP32 runs `/home/app.rb` on the board when it starts. Its
[README](https://github.com/picoruby/R2P2-ESP32#readme) shows how to write the firmware and send your program.

### Switches

```ruby
lamp = HomeKit::Switch.new("Lamp")
lamp.on  { puts "on" }
lamp.off { puts "off" }
```

The blocks run one at a time, in the same task as the rest of your Ruby program, so they need no locks.

When something other than the Home app turns the lamp on or off, such as a button on your board, call `update` so that the
Home app shows it:

```ruby
lamp.update(true)     # the Home app shows the switch on
lamp.update(false)    # the Home app shows it off
```

`update` runs neither block. Call it before `run` to choose what the switch shows when the board starts; otherwise it is
off.

### Lights

A `Light` has a brightness, and a `ColorLight` has a color too:

```ruby
desk = HomeKit::Light.new("Desk")
desk.on  { |brightness| puts "on, #{brightness} percent" }
desk.off { puts "off" }

strip = HomeKit::ColorLight.new("Strip")
strip.on  { |brightness, hue, saturation| puts "on, #{brightness}, #{hue}, #{saturation}" }
strip.off { puts "off" }

strip.update(true, brightness: 40, hue: 120, saturation: 100)
strip.update(brightness: 80)     # leaves the rest as it is
```

The `on` block runs when the light goes on, and again at each change while it is on. All values are whole numbers:
brightness and saturation from 0 to 100, and hue from 0 to 360, where 0 is red, 120 green and 240 blue. A light starts
off, white and at 100 percent.

When several changes arrive while your program is busy, the block runs once, with the newest values. `on?`,
`brightness`, `hue` and `saturation` tell the values at any time. `update` raises `ArgumentError` for a number outside
the range.

[`light.rb`](example/light.rb) is a whole program that turns the values into the colors of an LED.

### Sensors

Your program reads the sensor, with any library you like, and tells the value with `update`. The Home app shows it.

```ruby
room = HomeKit::TemperatureSensor.new("Room")
air  = HomeKit::HumiditySensor.new("Air")
hall = HomeKit::MotionSensor.new("Hall")
door = HomeKit::ContactSensor.new("Door")

room.update(21.5)     # degrees Celsius, from -100 to 100
air.update(46)        # percent, from 0 to 100
hall.update(true)     # true while something moves
door.update(true)     # true while the door is open
```

Temperatures are rounded to 0.1 degrees, and humidity to 1 percent. A number outside the range, or anything that is not a
number, raises `ArgumentError`, and the Home app keeps the last value.

Call `update` before `run` or `start` too. Until the first one, the Home app shows 0 degrees, 0 percent, no motion and a closed door.

After that, call it whenever you have a new value, in a loop of your own:

```ruby
desk = HomeKit::Accessory.new("Desk", room, hall, setup_code: "482-15-937").start
turns = 0

while true
  desk.process
  hall.update(motion_pin.high?)
  room.update(read_temperature) if turns % 500 == 0    # about every 10 seconds
  turns += 1
  sleep_ms 20
end
```

`motion_pin` and `read_temperature` stand for your own hardware and code. [`sensors.rb`](example/sensors.rb) is a whole
program that you can try without a sensor.

The Home app shows the values without a home hub. Its notifications and automations need one.

### The accessory

```ruby
HomeKit::Accessory.new("Desk", lamp, fan, setup_code: "482-15-937").run
```

An accessory is what you add to the Home app. It holds up to 8 switches, lights and sensors in all. Choose your own
`setup_code` in the form `XXX-XX-XXX`, all digits.

`run` never returns. If your program has other work to do, call `start`, then call `process` often:

```ruby
desk = HomeKit::Accessory.new("Desk", lamp, fan, setup_code: "482-15-937").start

while true
  desk.process
  # your own work
  sleep_ms 20
end
```

### Adding it to the Home app

Within 10 minutes after the board starts, [add an accessory](https://support.apple.com/en-us/104998) without a QR code,
choose the name you gave to `HomeKit::Accessory`, and enter your `setup_code`. The Home app says that the accessory is not
certified; add it anyway.

If the correct code is rejected, enter it again. This happens about once in 256 times.

## Testing your program

You can check your switches, lights and sensors on your computer, without a board and without changing your program. The
tests are for [Picotest](https://github.com/picoruby/picoruby/tree/master/mrbgems/picoruby-picotest), and
[`test/mock/homekit.rb`](test/mock/homekit.rb) plays the Home app:

```ruby
class FanTest < Picotest::Test
  def test_the_fan_runs_when_the_switch_is_on
    home = HomeKit::Mock.run("/path/to/app.rb")
    home.turn_on("Fan")
    assert_equal 1, GPIO.pins[5]
    home.turn_off("Fan")
    assert_equal 0, GPIO.pins[5]
  end
end
```

- `HomeKit::Mock.run` runs your program until it waits for the Home app. The program must call `run`, or call `process`
  in a loop.
- `turn_on` and `turn_off` tap the switch or the light with that name, and return after its block has run.
- `set` changes a light: `home.set("Strip", brightness: 40, hue: 120, saturation: 100)`.
- `on?` tells what the Home app shows for a switch or a light, and `value` what it shows for a sensor:
  `home.value("Room")`. For a light there are also `brightness` and `color`, which gives the hue and the saturation.
- `name`, `setup_code`, `switches`, `lights` and `sensors` tell what your program gave to `HomeKit::Accessory`.

[`gpio.rb`](test/mock/gpio.rb) and [`rmt.rb`](test/mock/rmt.rb) in the same directory keep what a program wrote to each
pin. To play an input, such as a key, set its level in the test: `GPIO.pins[17] = 0`. They have only the methods that
the examples use. If your program uses other hardware, write a small class like them for it.

To run a test, save it in `test` with a name that ends in `_test.rb`. Then, in this repository, with
[picorake](https://github.com/minishibakobo/picorake), CRuby 4 and Bundler:

```sh
picorake setup       # once; downloads PicoRuby
picorake test:app
```

On a Mac, `test:app` also needs OpenSSL from Homebrew: `brew install openssl`.

## License

MIT. `ports/esp32/homekit.c` includes code adapted from Espressif's examples; its notice is in the file.

[esp-homekit-sdk](https://github.com/espressif/esp-homekit-sdk) is a separate project with its own license.
