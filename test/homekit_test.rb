class HomeKitTest < Picotest::Test
  def accessory(*services)
    HomeKit::Accessory.new("Desk", *services, setup_code: "482-15-937")
  end

  def test_each_switch_runs_its_own_block
    ran = []
    home = HomeKit::Mock.new do
      lamp = HomeKit::Switch.new("Lamp").on { ran << "lamp on" }.off { ran << "lamp off" }
      fan = HomeKit::Switch.new("Fan").on { ran << "fan on" }
      accessory(lamp, fan).run
    end
    home.turn_on("Fan").turn_on("Lamp").turn_off("Lamp").turn_off("Fan")
    assert_equal ["fan on", "lamp on", "lamp off"], ran
    assert_equal false, home.on?("Lamp")
  end

  def test_a_program_with_its_own_loop_goes_round_after_each_tap
    level = 0
    shown = nil
    home = HomeKit::Mock.new do
      desk = accessory(HomeKit::Switch.new("Lamp").on { level = 40 }).start
      while true
        desk.process
        shown = level
        sleep_ms 1
      end
    end
    assert_equal 0, shown
    home.turn_on("Lamp")
    assert_equal 40, shown
  end

  def test_a_change_by_the_program_shows_in_the_home_app_and_runs_no_block
    ran = []
    home = HomeKit::Mock.new do
      lamp = HomeKit::Switch.new("Lamp").on { ran << "on" }.off { ran << "off" }
      all = HomeKit::Switch.new("All").on { lamp.update(true) }.off { lamp.update(false) }
      accessory(lamp, all).run
    end
    home.turn_on("All")
    assert_equal true, home.on?("Lamp")
    home.turn_off("All")
    assert_equal false, home.on?("Lamp")
    assert_equal [], ran
  end

  def test_a_switch_can_start_switched_on
    home = HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp").update(true)).run }
    assert_equal true, home.on?("Lamp")
  end

  def test_sensors_show_what_the_program_tells
    room = HomeKit::TemperatureSensor.new("Room").update(21.46)
    air = HomeKit::HumiditySensor.new("Air")
    hall = HomeKit::MotionSensor.new("Hall")
    home = HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp"), room, air, hall).run }
    assert_equal ["Lamp"], home.switches
    assert_equal ["Room", "Air", "Hall"], home.sensors
    assert_equal [21.5, 0.0, false], home.sensors.map { |name| home.value(name) }
    room.update(-12.34)
    air.update(45.6)
    hall.update(true)
    assert_equal [-12.3, 46.0, true], home.sensors.map { |name| home.value(name) }
  end

  def test_a_value_that_a_sensor_cannot_show_is_refused_and_the_last_one_stays
    room = HomeKit::TemperatureSensor.new("Room").update(20)
    air = HomeKit::HumiditySensor.new("Air").update(50)
    home = HomeKit::Mock.new { accessory(room, air).run }
    [nil, "20", -101, 101, 0.0 / 0.0].each { |value| assert_raise(ArgumentError) { room.update(value) } }
    [-1, 101].each { |value| assert_raise(ArgumentError) { air.update(value) } }
    assert_equal 20.0, home.value("Room")
    assert_equal 50.0, home.value("Air")
  end

  def test_a_sensor_cannot_be_tapped
    home = HomeKit::Mock.new { accessory(HomeKit::MotionSensor.new("Hall")).run }
    assert_raise(ArgumentError) { home.turn_on("Hall") }
  end

  def test_a_ninth_switch_or_sensor_is_refused
    services = (1..8).map { |number| HomeKit::Switch.new("Switch #{number}") } << HomeKit::MotionSensor.new("Hall")
    assert_raise(HomeKit::Error) { HomeKit::Mock.new { accessory(*services).run } }
  end

  def test_an_unknown_switch_cannot_be_tapped
    home = HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp")).run }
    assert_raise(ArgumentError) { home.turn_on("Fan") }
  end

  def test_a_program_that_ends_is_an_error
    assert_raise(HomeKit::Error) { HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp")).start } }
  end
end
