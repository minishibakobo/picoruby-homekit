class ExampleSensorsTest < Picotest::Test
  def setup
    GPIO.pins[17] = 1
    @home = HomeKit::Mock.run("example/sensors.rb")
  end

  # A tap makes the program go round its loop, where it looks at the key.
  def key(level)
    GPIO.pins[17] = level
    @home.turn_off("Lamp")
  end

  def shown
    @home.sensors.map { |name| @home.value(name) }
  end

  def test_each_press_of_the_key_changes_the_sensors
    assert_equal ["Room", "Air", "Hall", "Door"], @home.sensors
    assert_equal [21.5, 46.0, false, false], shown
    key(0)
    assert_equal [-12.3, 80.0, true, true], shown
    key(1)
    assert_equal [-12.3, 80.0, false, false], shown
    key(0)
    assert_equal [21.5, 46.0, true, true], shown
  end

  def test_the_switch_still_turns_the_leds_on
    @home.turn_on("Lamp")
    assert_equal [40] * 6, RMT.pins[21]
  end
end
