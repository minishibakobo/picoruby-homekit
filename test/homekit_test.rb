class HomeKitTest < Picotest::Test
  def accessory(*switches)
    HomeKit::Accessory.new("Desk", *switches, setup_code: "482-15-937")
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

  def test_a_ninth_switch_is_refused
    switches = (1..9).map { |number| HomeKit::Switch.new("Switch #{number}") }
    assert_raise(HomeKit::Error) { HomeKit::Mock.new { accessory(*switches).run } }
  end

  def test_an_unknown_switch_cannot_be_tapped
    home = HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp")).run }
    assert_raise(ArgumentError) { home.turn_on("Fan") }
  end

  def test_a_program_that_ends_is_an_error
    assert_raise(HomeKit::Error) { HomeKit::Mock.new { accessory(HomeKit::Switch.new("Lamp")).start } }
  end
end
