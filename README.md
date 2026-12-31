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
The iPhone and the board talk directly over your Wi-Fi, so you need no server, no cloud account and no home hub.

picoruby-homekit is an mrbgem, a library that you build into [PicoRuby](https://github.com/picoruby/picoruby), the small
Ruby for microcontrollers. HomeKit has many kinds of accessories; this mrbgem supports switches today.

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

The blocks run one at a time, in the same task as the rest of your Ruby program, so they need no locks. A switch is
changed from the Home app; your program cannot change it.

### The accessory

```ruby
HomeKit::Accessory.new("Desk", lamp, fan, setup_code: "482-15-937").run
```

An accessory is what you add to the Home app. It holds up to 8 switches. Choose your own `setup_code` in the form
`XXX-XX-XXX`, all digits.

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

## License

MIT. `ports/esp32/homekit.c` includes code adapted from Espressif's examples; its notice is in the file.

[esp-homekit-sdk](https://github.com/espressif/esp-homekit-sdk) is a separate project with its own license.
