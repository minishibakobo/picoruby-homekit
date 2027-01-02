# Example: a light on the M5Stack Chain DualKey

A complete firmware. It turns the two LEDs of an
[M5Stack Chain DualKey](https://docs.m5stack.com/en/chain/Chain_DualKey) on and off from the Home app.

## What you need

- An M5Stack Chain DualKey and a USB cable that carries data.
- An iPhone and 2.4 GHz Wi-Fi.
- A Mac. The scripts that write to the board use macOS commands.
- [picorake](https://github.com/minishibakobo/picorake), rake for PicoRuby. It runs the tasks below.
- CRuby 4 and Bundler, which build PicoRuby and run the scripts behind the tasks.
- [ESP-IDF](https://docs.espressif.com/projects/esp-idf/en/v5.5.4/esp32s3/get-started/) v5.5.4 for the ESP32-S3, in
  `~/esp/esp-idf-v5.5.4`. If yours is somewhere else, set `IDF_EXPORT` to the path of its `export.sh`.

## 1. Build

```sh
git clone https://github.com/minishibakobo/picoruby-homekit
cd picoruby-homekit
picorake setup    # downloads R2P2-ESP32, esp-homekit-sdk and boardless into example/build
picorake build    # builds the firmware with example/app.rb in it
```

Run the tasks below from the same directory. `picorake -T` lists them.

## 2. Write it to the board

Put the board into its [download mode](https://docs.m5stack.com/en/chain/Chain_DualKey), then write the firmware.
**This erases everything on the board, including the program it came with.** M5Stack's
[guide](https://docs.m5stack.com/en/guide/chain_dualkey/usage) shows how to put that program back.

```sh
picorake flash:erase
```

When it says `done`, unplug the board and plug it in again without holding a key.

If you have other USB serial devices connected, find the board with `ls /dev/cu.usbmodem*` and name it in the tasks that
use it: `picorake ESPPORT=/dev/cu.usbmodem1101 flash:erase`.

## 3. Put the board on your Wi-Fi

```sh
picorake wifi
```

It picks a 2.4 GHz network that the board sees and your Mac knows, and prints `joining` and its name. A window then
explains that the password is read from your Keychain and sent only to the board. Click **Continue**, and macOS asks
whether `security` may read it. Allow it, or deny it and type the password in the terminal. `joined` means that the
board is on the network and will remember it.

The iPhone must be on the same network. To choose the network yourself, name it: `picorake "wifi[My network]"`.

## 4. Add it to the Home app

Unplug the board and plug it in again, then follow
[Adding it to the Home app](../README.md#adding-it-to-the-home-app). Its name is **PicoRuby** and its code is
`111-22-333`.

Turn the switch on. The LEDs light.

## Make it yours

[`app.rb`](app.rb) is the whole program. Change it, build it, and write it again in download mode. `flash` keeps the
Wi-Fi and the pairing:

```sh
picorake build
picorake flash
```

[`sensors.rb`](sensors.rb) is another program for the same board, with the light and four sensors that a key plays. To
build it in place of `app.rb`, name it: `picorake "build[example/sensors.rb]"`. [`light.rb`](light.rb) makes a color
light of the LEDs. [Check it on a board](../docs/check-on-a-board.md) tells what you should see with each.

To start over or change the Wi-Fi, remove the device in the Home app and begin again from step 2.

The board keeps the Wi-Fi password unencrypted. Before you give it away, repeat step 2.

### On another ESP32-S3 board

Change these three:

- `app.rb`: the pins. The DualKey's LEDs are on pin 21, and their power on pin 40.
- `firmware/sdkconfig.defaults` and `firmware/partitions.csv`: the size of the flash memory, 8 MB here.
- `board.rb`: `find`, which accepts only an ESP32-S3 with 8 MB of flash and no PSRAM.

The scripts need a board that connects through the chip's own USB port, not through a USB-to-serial chip.

## Test without a board

`setup` from step 1 must have run. There are two tests:

```sh
picorake test:app    # the programs only
picorake test        # the whole firmware
```

`test:app` runs the three programs on your computer with a pretend HomeKit, and checks what the LEDs and the Home app
show. It needs no ESP-IDF. The first run builds PicoRuby for the test, which needs a C compiler and OpenSSL with its
headers; on a Mac, `brew install openssl`. If you change `app.rb`, change its test too:
[`example_app_test.rb`](../test/example_app_test.rb). [Testing your program](../README.md#testing-your-program) shows
how to write one.

`test` builds a firmware with a test program, runs it in Espressif's QEMU with
[boardless](https://github.com/minishibakobo/boardless), and plays the iPhone's part: it pairs, taps the switches,
changes the lights, reads the sensors, restarts and removes the pairing. It downloads QEMU the first time. If QEMU does
not start, the test names the libraries to install.
