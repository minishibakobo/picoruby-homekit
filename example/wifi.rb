require_relative "board"

def known_networks
  ports, = Open3.capture2("networksetup", "-listallhardwareports")
  card = ports[/Hardware Port: Wi-Fi\nDevice: (\S+)/, 1] or raise "this Mac has no Wi-Fi"
  names, = Open3.capture2("networksetup", "-listpreferredwirelessnetworks", card)
  names.b.lines.drop(1).map(&:strip)
end

NOTICES = {
  japanese: {
    title: "PicoRuby: Wi-Fiの設定", stop: "やめる", go: "続ける",
    text: "ボードを家のWi-Fiにつなぐため、このMacに保存したWi-Fiのパスワードを読みます。" \
          "次にmacOSの『security』の窓が出るので、Macのパスワードを入れて『許可』を押してください。" \
          "パスワードはボードにだけ送ります。"
  },
  english: {
    title: "PicoRuby: Wi-Fi setup", stop: "Stop", go: "Continue",
    text: "To put the board on your Wi-Fi, this reads the Wi-Fi password that is saved on this Mac. " \
          "Next, macOS shows a window from “security”. Enter the password of your Mac there and click Allow. " \
          "The Wi-Fi password is sent only to the board."
  }
}

def notice
  languages, = Open3.capture2("defaults", "read", "-g", "AppleLanguages")
  NOTICES[languages.match?(/\A\(\s*"?ja\b/) ? :japanese : :english]
end

# The window of macOS does not say what the password is for, so this one comes first.
def agreed?
  title, stop, go, text = notice.values_at(:title, :stop, :go, :text)
  script = <<~APPLESCRIPT
    activate
    set answer to display dialog "#{text}" with title "#{title}" buttons {"#{stop}", "#{go}"} default button "#{go}" cancel button "#{stop}" giving up after 600
    if gave up of answer then error number -128
  APPLESCRIPT
  _, _, status = Open3.capture3("osascript", "-e", script)
  status.success?
end

# The name goes through the standard input, because every program on the Mac can see the arguments.
def password_of(name)
  quoted = name.gsub(/["\\]/n) { |char| "\\#{char}" }
  command = "find-generic-password -D \"AirPort network password\" -a \"#{quoted}\" -w\n"
  secret, _, status = Open3.capture3("security", "-i", stdin_data: command, binmode: true)
  return secret.chomp if status.success? && !secret.empty?
  IO.console.getpass("The Keychain gave no password. Password of the network: ")
end

begin
  board = Board::Serial.new(Board.port)
  board.restart
  case board.wait_for(/\[WIFI\] (?:waiting for a network|joined|still trying)/, 40)
  when /joined/
    puts "the board is already on a network"
    exit
  when /still trying/
    raise "the board cannot reach its network; to give it another one, run picorake flash:erase first"
  end
  board.send_line("SCAN")
  board.wait_for(/\[SCAN\] end/, 15)
  seen = board.scan(/\[SCAN\] ((?:\h\h)+) /).flatten.map { |hex| [hex].pack("H*") }
  wanted = ARGV.empty? ? known_networks : [ARGV.first.b]
  name = (wanted & seen).first or raise "the board does not see #{ARGV.first || 'a network that this Mac knows'} on 2.4 GHz"
  puts "joining #{name.dup.force_encoding("UTF-8")}"
  raise "stopped; the password was not read" unless agreed?
  secret = password_of(name)
  board.restart
  board.wait_for(/\[WIFI\] waiting for a network/, 30)
  board.send_line("JOIN #{name.unpack1("H*")} #{secret.unpack1("H*")}")
  joined = board.wait_for(/\[WIFI\] (?:joined|could not join)/, 45).end_with?("] joined")
  raise "the board could not join; is the password right?" unless joined
  puts "joined"
rescue => e
  abort e.message
end
