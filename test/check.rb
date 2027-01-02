require "boardless"
require_relative "hap_controller"

CODE = "111-22-333"
PORT = Integer(ENV.fetch("HAP_PORT", "18080"))
RUBY_ERROR = /\(\w*(Error|Exception)\)$/
BOARD = Boardless.new(File.expand_path("../example/build/qemu", __dir__), forward: { PORT => 80 },
                      crash: Regexp.union(Boardless::CRASH, RUBY_ERROR))

def step(name)
  yield
  puts "ok   #{name}"
rescue => e
  puts "FAIL #{name}: #{e.class}: #{e.message}"
  exit 1
end

def start
  yield
  BOARD.wait_for("qemu_eth: IP")
  BOARD.wait_for("HAP Started")
end

def announced(key) = BOARD.packets.scan(/_hap.*?\b#{key}=(\d+)/mn).last&.first

def refused(pattern)
  yield
  raise "it was accepted"
rescue HAP::Error => e
  raise unless e.message.match?(pattern)
end

def calls = BOARD.log.scan(/\[RUBY\] (ON|OFF)/).map { |(name)| name == "ON" }

def writes_reach(controller, values)
  before = calls.size
  switch = controller.switches.first
  values.each { |value| controller.write(*switch, value) }
  BOARD.wait_until("block for every write", timeout: 10) { calls.size >= before + values.size }
  sleep 0.5
  raise "wrote #{values}, called #{calls.drop(before)}" unless calls.drop(before) == values
  expect([values.last], read_all(controller, [switch]))
end

# A controller may get 1 and 0 for true and false, and a number that is off by the float's precision.
def same?(wanted, value)
  wanted.is_a?(Numeric) ? value.is_a?(Numeric) && (value - wanted).abs < 0.01 : [wanted, wanted ? 1 : 0].include?(value)
end

def expect(expected, values)
  raise "expected #{expected}, got #{values}" unless values.zip(expected).all? { |value, wanted| same?(wanted, value) }
end

def read_all(controller, characteristics) = characteristics.map { |characteristic| controller.read(*characteristic) }

# Waits until the last value that the accessory has told of each one is the expected one.
def expect_told(expected, controller, characteristics)
  told = {}
  until characteristics.zip(expected).all? { |key, wanted| told.key?(key) && same?(wanted, told[key]) }
    controller.changes.each { |aid, iid, value| told[[aid, iid]] = value }
  end
rescue IO::TimeoutError
  raise "expected #{expected}, was told #{told.values_at(*characteristics)}"
end

controller = HAP::Controller.new(Boardless::HOST, PORT)

step("boot to HAP Started with an IP") { start { BOARD.boot } }
step("mDNS announces it is open for pairing") { BOARD.wait_until("sf=1") { announced("sf") == "1" } }
step("a wrong code is refused") { refused(/M4: error 2/) { controller.pair("999-88-777") } }
step("a write without a session is refused") do
  status, = HAP::Connection.new(Boardless::HOST, PORT).request("PUT", "/characteristics", '{"characteristics":[]}')
  raise "status #{status}" unless status == 470
end
step("pair with #{CODE}") do
  controller.pair(CODE)
rescue HAP::Error => e
  raise unless e.message.match?(/M4: error 2/)
  controller.pair(CODE)
end
step("open the encrypted session") { controller.connect }
step("ON and OFF reach their blocks") { writes_reach(controller, [true, false]) }
TEMPERATURE, HUMIDITY, MOTION, CONTACT = "11", "10", "22", "6A"
CLOSED, OPEN = 0, 1
sensors = []
step("the sensors show the values that the program starts with") do
  sensors = [TEMPERATURE, HUMIDITY, MOTION, CONTACT].map { |type| controller.find(type).fetch(0) }
  expect([21.5, 46, false, CLOSED], read_all(controller, sensors))
end
step("a second switch reaches its own block") do
  controller.write(*controller.switches.fetch(1), true)
  BOARD.wait_for("[RUBY] FAN ON", timeout: 10)
end
step("a change by the program reaches the controller and runs no block") do
  lamp, fan = controller.switches
  controller.subscribe(*lamp)
  before = calls.size
  [false, true, false].each do |value|
    controller.write(*fan, value)
    expect_told([value], controller, [lamp])
    expect([value], read_all(controller, [lamp]))
  end
  raise "a block ran" unless calls.size == before
end
step("changes of the sensors reach the controller, below zero too") do
  fan = controller.switches.fetch(1)
  sensors.each { |sensor| controller.subscribe(*sensor) }
  { true => [-12.3, 100, true, OPEN], false => [3, 0, false, CLOSED] }.each do |on, expected|
    controller.write(*fan, on)
    expect_told(expected, controller, sensors)
    expect(expected, read_all(controller, sensors))
  end
end
ON, BRIGHTNESS, HUE, SATURATION = "25", "8", "13", "2F"
def lines(name) = BOARD.log.scan(/\[RUBY\] #{name} ([\w ]+)/).flatten

# Runs the block and returns what the light's blocks printed until the last line.
def ran(name, last)
  before = lines(name).size
  yield
  BOARD.wait_until("#{name} #{last}", timeout: 10) { lines(name).drop(before).last == last }
  sleep 0.3
  lines(name).drop(before)
end

strip = desk = []
step("the lights show the values that the program starts with") do
  ons, brightnesses = [ON, BRIGHTNESS].map { |type| controller.find(type) }
  strip = [ons.fetch(2), brightnesses.fetch(0), controller.find(HUE).fetch(0), controller.find(SATURATION).fetch(0)]
  desk = [ons.fetch(3), brightnesses.fetch(1)]
  raise "a light without color has one" unless controller.find(HUE).size == 1
  controller.write(*controller.switches.fetch(1), false)
  BOARD.wait_until("the program's values") { read_all(controller, desk)[1] == 90 }
  expect([false, 100, 360, 0, false, 90], read_all(controller, strip + desk))
end
step("on, brightness and off reach the blocks of a light") do
  expect_lines = ->(wanted, got) { raise "expected #{wanted}, got #{got}" unless got == wanted }
  expect_lines.(["90"], ran("DESK", "90") { controller.write(*desk[0], true) })
  expect_lines.(["40"], ran("DESK", "40") { controller.write(*desk[1], 40) })
  expect_lines.(["OFF"], ran("DESK", "OFF") { controller.write(*desk[0], false) })
  controller.write(*desk[1], 70)
  expect_lines.(["70"], ran("DESK", "70") { sleep 0.3; controller.write(*desk[0], true) })
end
step("a color reaches the block of a light, in one write or in several") do
  got = ran("STRIP", "100 240 75") { controller.write_all(strip[0] => true, strip[2] => 240, strip[3] => 75) }
  raise "got #{got}" unless got == ["100 240 75"]
  ran("STRIP", "25 11 99") do
    [[1, 25], [2, 10.6], [3, 99]].each { |i, value| controller.write(*strip[i], value) }
  end
  expect([true, 25, 10.6, 99], read_all(controller, strip))
end
step("a brightness of 101 is refused") { refused(/-70410/) { controller.write(*strip[1], 101) } }
step("a change of every service at once reaches the controller, while another one reads") do
  everything = [controller.switches[0]] + sensors + strip + desk
  [["STRIP", strip], ["DESK", desk]].each { |name, light| ran(name, "OFF") { controller.write(*light[0], false) } }
  everything.each { |characteristic| controller.subscribe(*characteristic) }
  before = [lines("STRIP").size, lines("DESK").size]
  on = [true, -12.3, 100, true, OPEN, true, 30, 120, 80, true, 20]
  off = [false, 3, 0, false, CLOSED, false, 100, 360, 0, false, 90]
  other = controller.dup.tap(&:connect)
  reading = Thread.new { loop { other.accessories } }
  reading.report_on_exception = false
  20.times do
    { true => on, false => off }.each do |value, expected|
      controller.write(*controller.switches[1], value)
      expect_told(expected, controller, everything)
      expect(expected, read_all(controller, everything))
    end
  end
  reading.kill.join
  other.close
  raise "a block ran" unless [lines("STRIP").size, lines("DESK").size] == before
end
step("while the program is busy a light takes every write, and then shows only the newest") do
  lamp = controller.switches[0]
  before = calls.size
  accepted = []
  got = ran("STRIP", "55 200 50") do
    ran("DESK", "1") { controller.write_all(desk[0] => true, desk[1] => 1) }
    controller.write_all(strip[0] => true, strip[2] => 10, strip[3] => 50)
    refused(/-70403/) { 40.times { |i| controller.write(*lamp, i.even?); accepted << i.even? } }
    (1..40).each { |value| controller.write(*strip[1], value) }
    controller.write(*strip[2], 200)
    raise "the program was not busy" unless calls.size == before
  end
  raise "the blocks ran with #{got}" unless got == ["55 200 50"]
  raise "the switch took #{accepted.size}, its blocks got #{calls.drop(before)}" unless calls.drop(before) == accepted
  raise "the switch took only #{accepted.size}" if accepted.size < 14
  expect([accepted.last, true, 55, 200, 50], read_all(controller, [lamp] + strip))
end
step("two hundred writes reach them in order") { 20.times { writes_reach(controller, [true, false] * 5) } }
step("mDNS announces it is paired") { BOARD.wait_until("sf=0") { announced("sf") == "0" } }
controller.close
configuration = Integer(announced("c#"))
step("restart") { start { BOARD.restart } }
step("a renamed switch is announced as a new configuration") do
  BOARD.wait_until("c#=#{configuration + 1}", timeout: 10) { announced("c#") == (configuration + 1).to_s }
end
step("the pairing survives the restart") { controller.connect }
step("ON and OFF reach their blocks again") { writes_reach(controller, [true, false]) }
step("removing the pairing opens it for the next one") do
  controller.unpair
  BOARD.wait_until("sf=1") { announced("sf") == "1" }
end
step("the removed controller is refused") { refused(/M[24]: error/) { controller.connect } }
puts "PASS"
