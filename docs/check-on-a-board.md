# Check it on a board

This checks a switch, a temperature, a humidity, a motion and a contact sensor in the Home app, with an M5Stack Chain
DualKey. It needs no sensors: [`example/sensors.rb`](../example/sensors.rb) lets KEY2, the key nearer to the hole for
the strap, play them.

## Write the firmware

You need what the [example](../example/README.md#what-you-need) needs. In this repository:

```sh
picorake setup
picorake "build[example/sensors.rb]"
```

Put the board into its download mode, then choose one:

- **The board is already in the Home app with this example.** Leave it there and run `picorake flash`. This also checks
  that the sensors appear on an accessory that had only a switch.
- **The board is new, or has another program.** Follow steps 2 to 4 of the
  [example](../example/README.md#2-write-it-to-the-board). This erases the board.

Unplug the board, and plug it in again without holding a key.

## Look at the Home app

The iPhone must be on the same Wi-Fi as the board. The Home app may show sensors in the climate and security groups at
the top of the screen and not with the other tiles. Look in the settings of the accessory too.

| | Do this | The Home app shows |
| --- | --- | --- |
| 1 | Open the Home app | Lamp off, Room 21.5 °C, Air 46 %, Hall without motion, Door closed |
| 2 | Turn Lamp on, then off | The LEDs of the board light, then go out |
| 3 | Press KEY2 and hold it | Room -12.3 °C, Air 80 %, motion in Hall, Door open. It changes while you look, without opening the app again |
| 4 | Let KEY2 go | No motion, Door closed. Room and Air stay |
| 5 | Press KEY2 again and let it go | Room 21.5 °C, Air 46 % |
| 6 | Unplug the board and plug it in again | The same as in 1, without adding the board again |
| 7 | Leave it on for an hour, then repeat 2 and 3 | The same as before |

The Home app may round a temperature to half or whole degrees, and shows Fahrenheit if the iPhone is set to it.

If the values are wrong or do not change, close the Home app and open it again. Note whether that helps: then the board
has the right value, and the message about the change did not arrive.

## Look at a color light

Write [`example/light.rb`](../example/light.rb) in the same way, with `picorake "build[example/light.rb]"` and
`picorake flash`. Lamp and the sensors disappear from the Home app, and Light appears.

If Light does not appear, remove the device in the Home app, then follow steps 2 to 4 of the
[example](../example/README.md#2-write-it-to-the-board) again: erasing the board also erases its Wi-Fi settings.

| | Do this | You should see |
| --- | --- | --- |
| 1 | Turn Light on | The LEDs are white |
| 2 | Choose red, then green, then blue | The LEDs have the same color. Note it if red and green are exchanged |
| 3 | Move the brightness up and down without lifting the finger | The LEDs follow, and stop at the brightness that the app shows |
| 4 | Turn Light off, then on | The LEDs go out, and come back with the same color |
| 5 | Press KEY2 a few times | The brightness goes to 50, 10 and 100 %, on the LEDs and in the app |

## Go back to the first program

```sh
picorake build
picorake flash
```

Put the board into its download mode before `flash`. The sensors disappear from the Home app, and Lamp stays.
