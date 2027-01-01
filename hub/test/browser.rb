# Checks the hub in a headless browser against the firmware of test/app.rb in QEMU.
# ruby test/browser.rb PICORUBY_COMMAND. Set BROWSER_PATH if Chrome is not found.
require "ferrum"
require "json"
require_relative "step"

HUB = File.expand_path("..", __dir__)
$LOAD_PATH << "#{HUB}/../example/build/boardless/lib"
require "boardless"

CODE = "111-22-333"
ACCESSORY_PORT = free_port
ACCESSORY = "#{Boardless::HOST}:#{ACCESSORY_PORT}"
RUBY_ERROR = /\(\w*(Error|Exception)\)$/
BOARD = Boardless.new("#{HUB}/build/qemu", forward: { ACCESSORY_PORT => 80 },
                      crash: Regexp.union(Boardless::CRASH, RUBY_ERROR))
RELAY_LOG = "#{HUB}/build/relay.log"
CONSOLE = []

# Keeps what the page writes to the console, as "level: text".
class Console
  def puts(line)
    message = JSON.parse(line[/\{.*/m])
    parameters = message["params"]
    case message["method"]
    when "Runtime.consoleAPICalled"
      CONSOLE << "#{parameters["type"]}: #{parameters["args"].map { |value| value["value"] || value["description"] }.join(" ")}"
    when "Runtime.exceptionThrown"
      CONSOLE << "error: #{parameters["exceptionDetails"]}"
    when "Log.entryAdded"
      CONSOLE << "#{parameters["entry"]["level"]}: #{parameters["entry"]["text"]}"
    end
  rescue JSON::ParserError, TypeError
    nil
  end
end

at_exit { puts "the console of the page:", CONSOLE.last(10) if $!.is_a?(SystemExit) && !$!.success? }

def start
  yield
  BOARD.wait_for("qemu_eth: IP")
  BOARD.wait_for("HAP Started")
end

def announced(key) = BOARD.packets.scan(/_hap.*?\b#{key}=(\d+)/mn).last&.first

def calls = BOARD.log.scan(/\[RUBY\] (\w+ (?:ON|OFF))/).flatten

def page = PAGE

def text(selector) = page.at_css(selector)&.text.to_s

def open_page
  page.go_to("http://127.0.0.1:#{RELAY}/")
  wait_until("PicoRuby in the page\n#{text("#log")}") { page.evaluate("!document.getElementById('pair').disabled") }
end

def shown
  page.evaluate(<<~JS).to_h
    [...document.querySelectorAll('[role=switch]')].map(e => [e.textContent, e.getAttribute('aria-checked') == 'true'])
  JS
end

def wait_shown(lamp, fan, heater, timeout: 30)
  expected = { "Lamp" => lamp, "Fan" => fan, "Heater" => heater }
  wait_until(expected, timeout:) { shown == expected }
rescue RuntimeError => e
  raise "#{e.message}; it shows #{shown}\n#{text("#log")}"
end

def click(name) = page.at_xpath("//button[text()='#{name}']").click

def pair(code)
  page.evaluate("document.getElementById('code').value = #{code.to_json}")
  before = text("#log").bytesize
  page.at_css("#pair").click
  wait_until("answer to the pairing", timeout: 90) { text("#log").byteslice(before..)[/^(Paired|Not paired).*/] }
end

# The blocks on the board that ran since the block was called, once there are as many as expected
def expect_calls(*expected)
  before = calls.size
  yield
  wait_until("calls #{expected}, but #{calls.drop(before)}\n#{text("#log")}") { calls.size >= before + expected.size }
  sleep 0.5
  BOARD.check
  raise "expected #{expected}, called #{calls.drop(before)}" unless calls.drop(before) == expected
end

# Runs the tests of the mrbgem in the page's PicoRuby. Returns the results.
def run_tests_of_the_gem
  picotest = Dir["#{HUB}/build/picoruby/mrbgems/picoruby-picotest/mrblib/picotest{,/double,/test}.rb"].sort
  files = Dir["#{HUB}/mrbgems/picoruby-hap/test/*_test.rb"].sort
  code = <<~RUBY
    #{[*picotest, *files].map { |file| File.read(file) }.join("\n")}
    results = [HAPCryptoTest, HAPSRPTest, HAPConnectionTest].map do |klass|
      test = klass.new
      test.list_tests.each do |name|
        test.current_test = name
        begin
          test.__send__(name)
        rescue => e
          test.report_exception({ method: name, raise_message: e.message })
        end
      end
      test.result
    end
    JS.global[:testResults] = JSON.generate(results)
  RUBY
  page.evaluate("picorubyModule.ccall('picorb_create_task', 'number', ['string'], [#{code.to_json}])")
  JSON.parse(wait_until("result of the tests") { page.evaluate("globalThis.testResults || null") })
end

step("boot the firmware in QEMU") { start { BOARD.boot } }
RELAY = start_relay(ARGV.fetch(0), ACCESSORY, log: RELAY_LOG)
options = Process.uid.zero? ? { "no-sandbox" => nil } : {}
BROWSER = Ferrum::Browser.new(headless: true, browser_path: ENV["BROWSER_PATH"], browser_options: options, timeout: 30,
                              process_timeout: 30, logger: Console.new)
at_exit { BROWSER.quit }
PAGE = BROWSER.create_page

step("PicoRuby starts in the browser") { open_page }
step("the published test values of the cryptography hold in the browser") do
  results = run_tests_of_the_gem
  failed = results.flat_map { |result| result["failures"] + result["exceptions"] + result["crashes"] }
  raise failed.inspect unless failed.empty?
  raise "no test ran" unless results.all? { |result| result["success_count"].positive? }
end
step("a wrong code is refused") do
  answer = pair("999-88-777")
  raise answer unless answer.include?("M4: error 2")
end
step("pair") do
  answer = pair(CODE)
  answer = pair(CODE) if answer.include?("M4: error 2") # once in 256 times, as README.md of the repository tells
  raise answer unless answer.start_with?("Paired")
  puts "     #{answer}"
  wait_shown(false, false, false)
end
step("a click runs the block on the board, and the rule in the page moves the heater") do
  expect_calls("LAMP ON", "HEATER ON") { click "Lamp" }
  wait_shown(true, false, true)
  expect_calls("LAMP OFF", "HEATER OFF") { click "Lamp" }
  wait_shown(false, false, false)
end
step("a change by the board is shown, and the rule in the page moves the heater") do
  expect_calls("FAN ON", "HEATER ON") { click "Fan" }
  wait_shown(true, true, true)
  expect_calls("FAN OFF", "HEATER OFF") { click "Fan" }
  wait_shown(false, false, false)
end
step("thirty changes arrive in order") do
  15.times do
    expect_calls("HEATER ON") { click "Heater" }
    wait_shown(false, false, true)
    expect_calls("HEATER OFF") { click "Heater" }
    wait_shown(false, false, false)
  end
end
step("the pairing survives a reload of the page") do
  open_page
  wait_shown(false, false, false)
  expect_calls("LAMP ON", "HEATER ON") { click "Lamp" }
end
step("the hub connects again after the board restarts") do
  start { BOARD.restart }
  wait_shown(false, false, false, timeout: 90)
  wait_until("connected", timeout: 60) { text(".status") == "connected" }
  expect_calls("LAMP ON", "HEATER ON") { click "Lamp" }
end
step("the key stays in the storage of the page") do
  kept = JSON.parse(page.evaluate("localStorage.getItem('picoruby-hub')"))
  seed = kept.fetch(0).fetch("pairing").fetch("seed")
  raise "no key" unless seed.match?(/\A\h{64}\z/)
  shown = [page.evaluate("document.documentElement.outerHTML"), *CONSOLE, File.read(RELAY_LOG), BOARD.log]
  raise "it is shown elsewhere" if shown.any? { |text| text.include?(seed) }
end
page.screenshot(path: "#{HUB}/build/page.png")
step("removing the pairing opens the board for the next one") do
  click "Remove"
  wait_until("empty page") { page.css("#accessories section").empty? }
  raise "the key is still there" unless page.evaluate("localStorage.getItem('picoruby-hub')") == "[]"
  BOARD.wait_until("sf=1") { announced("sf") == "1" }
end
step("no error in the page") do
  page.evaluate("console.log('the last line')")
  wait_until("the last line of the console") { CONSOLE.last == "log: the last line" }
  # The browser tells each try to reach the board while it restarted.
  errors = CONSOLE.grep(/\Aerror: /).grep_v(/\Aerror: WebSocket connection to/)
  raise errors.join("\n") unless errors.empty?
end
puts "PASS"
