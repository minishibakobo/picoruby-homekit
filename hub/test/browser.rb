# Checks the hub in a headless browser against the firmware of test/app.rb in QEMU.
# ruby test/browser.rb PICORUBY_COMMAND. Set BROWSER_PATH if Chrome is not found.
require "ferrum"
require "json"
require "openssl"
require_relative "step"

HUB = File.expand_path("..", __dir__)
$LOAD_PATH << "#{HUB}/../example/build/boardless/lib"
require "boardless"

CODE = "111-22-333"
PASSPHRASE = "a horse, a battery, a staple"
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

def tell_page
  return if $!.nil? || ($!.is_a?(SystemExit) && $!.success?)
  puts "the page:", page.evaluate("document.body.innerText"), "the console of the page:", CONSOLE.last(10)
end

def start
  yield
  BOARD.wait_for("qemu_eth: IP")
  BOARD.wait_for("HAP Started")
end

def announced(key) = BOARD.packets.scan(/_hap.*?\b#{key}=(\d+)/mn).last&.first

def calls = BOARD.log.scan(/\[RUBY\] (\w+ (?:ON|OFF))/).flatten

def page = PAGE

def text(selector) = page.at_css(selector)&.text.to_s

def open_page(host = "localhost")
  page.go_to("http://#{host}:#{RELAY}/")
  wait_until("PicoRuby in the page\n#{text("#log")}") { page.evaluate("!document.getElementById('unlock').hidden") }
end

# Presses a button. Returns the next line of the log, or "unlocked" when the hub opens.
def press(button)
  lines = text("#log").lines.size
  locked = page.evaluate("!document.getElementById('unlock').hidden")
  page.at_css(button).click
  wait_until("answer to #{button}") do
    locked && page.evaluate("document.getElementById('unlock').hidden") ? "unlocked" : text("#log").lines[lines]&.chomp
  end
end

def unlock(passphrase, repeated = passphrase)
  { passphrase:, repeated: }.each { |id, value| page.evaluate("document.getElementById('#{id}').value = #{value.to_json}") }
  press("#open")
end

def hidden?(selector) = page.evaluate("document.querySelector(#{selector.to_json}).hidden")

# A pretend Touch ID
def add_sensor(prf: true)
  page.command("WebAuthn.addVirtualAuthenticator", options: {
    protocol: "ctap2", ctap2Version: "ctap2_1", transport: "internal", hasResidentKey: true, hasUserVerification: true,
    isUserVerified: true, hasPrf: prf, automaticPresenceSimulation: true
  }).fetch("authenticatorId")
end

def expect(expected, actual) = expected == actual || raise("expected #{expected}, got #{actual}")

def kept = page.evaluate("localStorage.getItem('picoruby-hub')")

# Runs Ruby in the page. Returns the value of the last line, which must be a String.
def ruby(code)
  page.evaluate("globalThis.answer = null")
  page.evaluate("picorubyModule.ccall('picorb_create_task', 'number', ['string'], [#{"JS.global[:answer] = begin\n#{code}\nend".to_json}])")
  wait_until("answer of the page") { page.evaluate("globalThis.answer") }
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
    JSON.generate(results)
  RUBY
  JSON.parse(ruby(code))
end

step("boot the firmware in QEMU") { start { BOARD.boot } }
RELAY = start_relay(ARGV.fetch(0), ACCESSORY, log: RELAY_LOG)
options = Process.uid.zero? ? { "no-sandbox" => nil } : {}
BROWSER = Ferrum::Browser.new(headless: true, browser_path: ENV["BROWSER_PATH"], browser_options: options, timeout: 30,
                              process_timeout: 30, logger: Console.new)
at_exit { BROWSER.quit }
PAGE = BROWSER.create_page
at_exit { tell_page }

page.command("WebAuthn.enable")
step("PicoRuby starts in the browser") { open_page }
step("the published test values of the cryptography hold in the browser") do
  results = run_tests_of_the_gem
  failed = results.flat_map { |result| result["failures"] + result["exceptions"] + result["crashes"] }
  raise failed.inspect unless failed.empty?
  raise "no test ran" unless results.all? { |result| result["success_count"].positive? }
end
step("a passphrase is chosen first") do
  expect "The two passphrases differ", unlock(PASSPHRASE, "another one of some length")
  expect "Not unlocked: the passphrase needs 12 characters at least", unlock("short")
  expect nil, kept
  expect "unlocked", unlock(PASSPHRASE)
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
  expect "Not unlocked: the passphrase is wrong", unlock("another one of some length")
  expect({}, shown)
  expect "unlocked", unlock(PASSPHRASE)
  wait_shown(false, false, false)
  expect_calls("LAMP ON", "HEATER ON") { click "Lamp" }
end
step("the hub connects again after the board restarts") do
  start { BOARD.restart }
  wait_shown(false, false, false, timeout: 90)
  wait_until("connected", timeout: 60) { text(".status") == "connected" }
  # The board forgot that the lamp was on. The rule answers that too.
  wait_until("calls after the restart, but #{calls}") { calls == ["HEATER OFF"] }
  expect_calls("LAMP ON", "HEATER ON") { click "Lamp" }
end
step("without a sensor, or with one that cannot make a key, there is only the passphrase") do
  expect true, hidden?("#passkey")
  sensor = add_sensor(prf: false)
  open_page
  expect true, hidden?("#touch")
  expect "unlocked", unlock(PASSPHRASE)
  wait_until("button") { !hidden?("#passkey") }
  expect "Touch ID not added: the passkeys of this browser cannot make a key", press("#passkey")
  expect %w[nonce salt sealed], JSON.parse(kept).keys.sort
  page.command("WebAuthn.removeVirtualAuthenticator", authenticatorId: sensor)
end
SENSOR = add_sensor
step("Touch ID is added, and unlocks the hub") do
  open_page
  expect "unlocked", unlock(PASSPHRASE)
  wait_until("button") { !hidden?("#passkey") }
  expect "Touch ID unlocks the hub from now on. The passphrase still works: keep it.", press("#passkey")
  expect %w[nonce passkey salt sealed], JSON.parse(kept).keys.sort
  open_page
  page.keyboard.type(:enter)
  wait_until("unlocked hub") { hidden?("#unlock") }
  wait_until("switches") { shown.size == 3 && text(".status") == "connected" }
  expect_calls("HEATER OFF") { click "Heater" }
end
step("the keys are stored only sealed, and shown nowhere") do
  keys = JSON.parse(ruby(<<~RUBY))
    vault = $home.instance_variable_get(:@vault)
    JSON.generate([vault.instance_variable_get(:@key).unpack1("H*")])
  RUBY
  pairing = JSON.parse(ruby("JSON.generate($home.links[0].pairing.to_h)"))
  expect %w[accessory_id accessory_key id seed], pairing.keys.sort
  expect %w[id input nonce sealed], JSON.parse(kept).fetch("passkey").keys.sort
  expect 1, page.evaluate("localStorage.length")
  expect 0, page.evaluate("sessionStorage.length + document.cookie.length")
  page.evaluate("void indexedDB.databases().then(all => globalThis.databases = all.length)")
  expect 0, wait_until("databases") { page.evaluate("globalThis.databases") }
  expect ["", ""], page.evaluate("[passphrase.value, repeated.value]")
  places = { "the storage" => kept, "the page" => page.evaluate("document.documentElement.outerHTML"),
             "the console" => CONSOLE.join("\n"), "the relay" => File.read(RELAY_LOG), "the board" => BOARD.log }
  # The key of an accessory and the key that seals them all, in every form
  secrets = [PASSPHRASE] + [pairing["seed"], *keys].flat_map { |hex| [hex, [hex].pack("H*"), [[hex].pack("H*")].pack("m0")] }
  # The storage does not even tell who is paired.
  secrets_of_storage = secrets + pairing.values + [ACCESSORY]
  places.each do |place, content|
    found = (place == "the storage" ? secrets_of_storage : secrets).any? { |secret| content.b.include?(secret.b) }
    raise "#{place} has a secret" if found
  end
end
step("the secret of the passkey is stored nowhere") do
  box = JSON.parse(kept).fetch("passkey")
  secret = ruby(<<~RUBY)
    Passkey.ask([#{box["id"].dump}].pack("H*"), [#{box["input"].dump}].pack("H*")).get.secret.unpack1("H*")
  RUBY
  expect 64, secret.size
  raise "the storage has it" if kept.include?(secret)
  # Opened with another implementation: the secret, and nothing that is stored, leads to the key.
  key = OpenSSL::KDF.hkdf([secret].pack("H*"), salt: [box["input"]].pack("H*"), info: "picoruby-hub passkey", length: 32,
                                                                                hash: "SHA512")
  cipher = OpenSSL::Cipher.new("chacha20-poly1305").decrypt
  sealed = [box["sealed"]].pack("H*")
  cipher.key = key
  cipher.iv = [box["nonce"]].pack("H*")
  cipher.auth_tag = sealed.byteslice(-16, 16)
  cipher.auth_data = ""
  expect ruby("$home.instance_variable_get(:@vault).instance_variable_get(:@key).unpack1('H*')"),
         (cipher.update(sealed.byteslice(0, 32)) + cipher.final).unpack1("H*")
end
# The pretend sensor refuses every finger after one that it did not know, so nothing after this needs it.
step("when Touch ID fails, the passphrase unlocks the hub") do
  page.command("WebAuthn.setUserVerified", authenticatorId: SENSOR, isUserVerified: false)
  open_page
  answer = press("#touch")
  raise answer unless answer.start_with?("Not unlocked, but the passphrase works: ")
  expect({}, shown)
  expect "unlocked", unlock(PASSPHRASE)
  wait_until("connected") { text(".status") == "connected" }
end
step("Touch ID can be given up") do
  press("#passkey")
  expect %w[nonce salt sealed], JSON.parse(kept).keys.sort
  open_page
  expect true, hidden?("#touch")
  expect "unlocked", unlock(PASSPHRASE)
  wait_until("connected") { text(".status") == "connected" }
end
step("the address without Touch ID still works, and names the other one") do
  open_page("127.0.0.1")
  expect false, hidden?("#elsewhere")
  expect "http://localhost:#{RELAY}/", page.evaluate("document.querySelector('#elsewhere a').href")
  expect nil, kept
  expect "unlocked", unlock(PASSPHRASE)
  sleep 0.3
  expect true, hidden?("#passkey")
  open_page
  expect "unlocked", unlock(PASSPHRASE)
  wait_until("connected") { text(".status") == "connected" }
end
step("the keys that an earlier version stored in the open are sealed") do
  plain = ruby("JSON.generate([{ 'address' => $home.links[0].address, 'pairing' => $home.links[0].pairing.to_h }])")
  page.evaluate("localStorage.setItem('picoruby-hub', #{plain.to_json})")
  open_page
  expect "unlocked", unlock(PASSPHRASE)
  expect %w[nonce salt sealed], JSON.parse(kept).keys.sort
  wait_until("connected") { text(".status") == "connected" }
end
page.screenshot(path: "#{HUB}/build/page.png")
step("removing the pairing opens the board for the next one") do
  click "Remove"
  wait_until("empty page") { page.css("#accessories section").empty? }
  expect "[]", ruby("vault = Vault.new; JSON.generate(vault.unlock(#{PASSPHRASE.inspect}))")
  BOARD.wait_until("sf=1") { announced("sf") == "1" }
end
step("a forgotten passphrase costs the keys, and only after a question") do
  ask = ->(answer) { page.evaluate("globalThis.confirm = () => #{answer}") }
  open_page
  ask.(false)
  page.at_css("#erase").click
  sleep 0.5
  raise "the keys are gone" unless kept
  ask.(true)
  page.at_css("#erase").click
  wait_until("empty storage") { kept.nil? }
  wait_until("question for a new passphrase") { text("#open") == "Choose this passphrase" }
end
step("no error in the page") do
  page.evaluate("console.log('the last line')")
  wait_until("the last line of the console") { CONSOLE.last == "log: the last line" }
  # The browser tells each try to reach the board while it restarted.
  errors = CONSOLE.grep(/\Aerror: /).grep_v(/\Aerror: WebSocket connection to/)
  raise errors.join("\n") unless errors.empty?
end
puts "PASS"
