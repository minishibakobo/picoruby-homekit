require_relative "board"

def known_networks
  ports, = Open3.capture2("networksetup", "-listallhardwareports")
  card = ports[/Hardware Port: Wi-Fi\nDevice: (\S+)/, 1] or raise "this Mac has no Wi-Fi"
  names, = Open3.capture2("networksetup", "-listpreferredwirelessnetworks", card)
  names.b.lines.drop(1).map(&:strip)
end

def password_of(name)
  secret, _, status = Open3.capture3("security", "find-generic-password", "-D", "AirPort network password", "-a", name, "-w")
  return secret.chomp if status.success?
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
