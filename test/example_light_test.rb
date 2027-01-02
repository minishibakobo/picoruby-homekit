class ExampleLightTest < Picotest::Test
  def setup
    GPIO.pins[17] = 1
    @home = HomeKit::Mock.run("example/light.rb")
  end

  def leds
    RMT.pins[21]
  end

  def test_the_leds_show_the_color_and_the_brightness
    assert_equal [0] * 6, leds
    @home.turn_on("Light")
    assert_equal [80] * 6, leds
    @home.set("Light", hue: 0, saturation: 100)
    assert_equal [0, 80, 0] * 2, leds
    @home.set("Light", hue: 120)
    assert_equal [80, 0, 0] * 2, leds
    @home.set("Light", hue: 240, brightness: 50)
    assert_equal [0, 0, 40] * 2, leds
    @home.set("Light", hue: 60, saturation: 50, brightness: 100)
    assert_equal [80, 80, 40] * 2, leds
    @home.turn_off("Light")
    assert_equal [0] * 6, leds
  end

  def test_the_key_turns_the_light_on_and_changes_the_brightness
    @home.set("Light", hue: 120, saturation: 100)
    GPIO.pins[17] = 0
    @home.set("Light", hue: 0) # makes the program go round its loop
    assert_equal [0, 40, 0] * 2, leds
    assert_equal [true, 50, [0, 100]], [@home.on?("Light"), @home.brightness("Light"), @home.color("Light")]
  end
end
