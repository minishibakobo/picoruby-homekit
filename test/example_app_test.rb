class ExampleAppTest < Picotest::Test
  OFF = [0] * 6
  ON = [40] * 6

  def setup
    @home = HomeKit::Mock.run("example/app.rb")
  end

  def test_the_home_app_finds_the_lamp_switched_off
    assert_equal "PicoRuby", @home.name
    assert_equal ["Lamp"], @home.switches
    assert_equal 1, GPIO.pins[40]
    assert_equal OFF, RMT.pins[21]
  end

  def test_the_switch_turns_the_leds_on_and_off
    @home.turn_on("Lamp")
    assert_equal ON, RMT.pins[21]
    @home.turn_off("Lamp")
    assert_equal OFF, RMT.pins[21]
  end
end
