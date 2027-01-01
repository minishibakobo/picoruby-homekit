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
  aid, iid = controller.switches.first
  values.each { |value| controller.write(aid, iid, value) }
  BOARD.wait_until("block for every write", timeout: 10) { calls.size >= before + values.size }
  sleep 0.5
  raise "wrote #{values}, called #{calls.drop(before)}" unless calls.drop(before) == values
  raise "the switch reads back wrong" unless [values.last, values.last ? 1 : 0].include?(controller.read(aid, iid))
end

def shows(controller, sensors, expected)
  read = sensors.map { |sensor| controller.read(*sensor) }
  raise "expected #{expected}, read #{read}" unless same?(read, expected)
end

def same?(values, expected)
  values.zip(expected).all? { |value, wanted| wanted.is_a?(Numeric) ? (value - wanted).abs < 0.01 : [wanted, wanted ? 1 : 0].include?(value) }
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
SENSORS = { temperature: "11", humidity: "10", motion: "22" }.freeze
sensors = []
step("the sensors show the values that the program starts with") do
  sensors = SENSORS.values.map { |type| controller.find(type).fetch(0) }
  shows(controller, sensors, [21.5, 46, false])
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
    told = controller.changes
    raise "wrote #{value}, told #{told}" unless told.map { |aid, iid, on| [aid, iid, on == true || on == 1] } == [[*lamp, value]]
    raise "the switch reads back wrong" unless [value, value ? 1 : 0].include?(controller.read(*lamp))
  end
  raise "a block ran" unless calls.size == before
end
step("changes of the sensors reach the controller, below zero too") do
  fan = controller.switches.fetch(1)
  sensors.each { |sensor| controller.subscribe(*sensor) }
  { true => [-12.3, 100, true], false => [3, 0, false] }.each do |on, expected|
    controller.write(*fan, on)
    told = {}
    controller.changes.each { |aid, iid, value| told[[aid, iid]] = value } until sensors.all? { |sensor| told.key?(sensor) }
    raise "expected #{expected}, told #{told}" unless same?(told.values_at(*sensors), expected)
    shows(controller, sensors, expected)
  end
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
