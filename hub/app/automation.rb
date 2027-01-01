# Your rules. A block runs when the switch changes, whoever changed it: this page, the accessory or another controller.
# Save this file and reload the page.

on("Lamp")  { turn_on "Heater" }
off("Lamp") { turn_off "Heater" }
