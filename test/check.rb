require_relative "hap_controller"
require_relative "qemu"

CODE = "111-22-333"
QEMU = Qemu.new(File.expand_path("../example/build/qemu", __dir__))

def step(name)
  yield
  puts "ok   #{name}"
rescue => e
  puts "FAIL #{name}: #{e.class}: #{e.message}"
  exit 1
end

def wait_for(what, seconds = 60)
  deadline = Time.now + seconds
  until yield
    raise "no #{what} in #{seconds} s" if Time.now > deadline
    raise "the firmware crashed" if QEMU.log.match?(/Guru Meditation|abort\(\) was called|assert failed|stack overflow|Rebooting|Error\)$/)
    sleep 0.1
  end
end

def started = wait_for("start") { QEMU.log.include?("HAP Started") && QEMU.log.include?("qemu_eth: IP") }

def refused(pattern)
  yield
  raise "it was accepted"
rescue HAP::Error => e
  raise unless e.message.match?(pattern)
end

def calls = QEMU.log.scan(/\[RUBY\] (ON|OFF)/).map { |(name)| name == "ON" }

def writes_reach(controller, values)
  before = calls.size
  aid, iid = controller.switches.first
  values.each { |value| controller.write(aid, iid, value) }
  wait_for("block for every write", 10) { calls.size >= before + values.size }
  sleep 0.5
  raise "wrote #{values}, called #{calls.drop(before)}" unless calls.drop(before) == values
  raise "the switch reads back wrong" unless [values.last, values.last ? 1 : 0].include?(controller.read(aid, iid))
end

at_exit { QEMU.stop }
QEMU.boot
controller = HAP::Controller.new(QEMU.host, QEMU.port)

step("boot to HAP Started with an IP") { started }
step("mDNS announces it is open for pairing") { wait_for("sf=1") { QEMU.announced?(1) } }
step("a wrong code is refused") { refused(/M4: error 2/) { controller.pair("999-88-777") } }
step("a write without a session is refused") do
  status, = HAP::Connection.new(QEMU.host, QEMU.port).request("PUT", "/characteristics", '{"characteristics":[]}')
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
step("a second switch reaches its own block") do
  controller.write(*controller.switches.fetch(1), true)
  wait_for("block of the second switch", 10) { QEMU.log.include?("[RUBY] FAN ON") }
end
step("two hundred writes reach them in order") { 20.times { writes_reach(controller, [true, false] * 5) } }
step("mDNS announces it is paired") { wait_for("sf=0") { QEMU.announced?(0) } }
controller.close
configuration = Integer(QEMU.announced("c#"))
QEMU.boot(fresh: false)
step("restart") { started }
step("a renamed switch is announced as a new configuration") do
  wait_for("c#=#{configuration + 1}", 10) { QEMU.announced("c#") == (configuration + 1).to_s }
end
step("the pairing survives the restart") { controller.connect }
step("ON and OFF reach their blocks again") { writes_reach(controller, [true, false]) }
step("removing the pairing opens it for the next one") do
  controller.unpair
  wait_for("sf=1") { QEMU.announced?(1) }
end
step("the removed controller is refused") { refused(/M[24]: error/) { controller.connect } }
puts "PASS"
