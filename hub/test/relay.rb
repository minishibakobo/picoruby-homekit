# Checks the relay on PicoRuby. ruby test/relay.rb PICORUBY_COMMAND
require "open3"
require "openssl"
require "tmpdir"
require_relative "step"

ECHO = TCPServer.new("127.0.0.1", 0)
Thread.new { loop { Thread.new(ECHO.accept) { |client| IO.copy_stream(client, client) rescue nil; client.close } } }
TARGET = "127.0.0.1:#{ECHO.addr[1]}"
ACCEPTING = TCPServer.new("127.0.0.1", 0)
OTHER = "127.0.0.1:#{ACCEPTING.addr[1]}"
# Its queue of connections is full, so the next one waits for an answer.
FULL = Socket.new(:INET, :STREAM)
FULL.bind(Addrinfo.tcp("127.0.0.1", 0))
FULL.listen(1)
WAITING = Array.new(8) { Socket.new(:INET, :STREAM).tap { |socket| socket.connect_nonblock(FULL.local_address, exception: false) } }
SILENT = "127.0.0.1:#{FULL.local_address.ip_port}"
CLOSED = "127.0.0.1:#{free_port}"
PORT = start_relay(ARGV.fetch(0), TARGET, CLOSED, OTHER, SILENT)
HOST = "127.0.0.1:#{PORT}"

def open(path, host: HOST, origin: nil, upgrade: false, method: "GET")
  socket = TCPSocket.new("127.0.0.1", PORT)
  socket.timeout = 10
  head = ["#{method} #{path} HTTP/1.1", "Host: #{host}"]
  head << "Origin: #{origin}" if origin
  head.push("Upgrade: websocket", "Connection: Upgrade", "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==") if upgrade
  socket.write(head.join("\r\n"), "\r\n\r\n")
  answer = socket.gets("\r\n\r\n")
  [socket, Integer(answer.split[1]), answer]
end

def status(...) = open(...).then { |socket, code, _| socket.close; code }

def connect = open("/?to=#{TARGET}", origin: "http://#{HOST}", upgrade: true)

def send_frame(socket, bytes, kind: 2)
  mask = Random.bytes(4)
  size = bytes.bytesize
  head = size < 126 ? [128 | kind, 128 | size].pack("CC") : [128 | kind, 254, size].pack("CCn")
  socket.write(head, mask, bytes.bytes.each_with_index.map { |byte, i| byte ^ mask.getbyte(i % 4) }.pack("C*"))
end

def read_frame(socket)
  kind, size = socket.read(2).unpack("CC")
  size = socket.read(2).unpack1("n") if size == 126
  [kind & 15, socket.read(size)]
end

def expect(expected, actual) = expected == actual || raise("expected #{expected}, got #{actual}")

step("without the build it says what to do") do
  Dir.mktmpdir do |hub|
    FileUtils.cp_r("#{__dir__}/../relay", hub)
    said, status = Open3.capture2e(ARGV.fetch(0), "#{hub}/relay/relay.rb", free_port.to_s)
    raise said unless said == "run picorake build first\n" && status.exitstatus == 1
  end
end
step("the page and its parts are served") do
  expect 200, status("/")
  expect 200, status("/boot.rb")
  socket, = open("/accessories")
  expect "#{TARGET}\n#{CLOSED}\n#{OTHER}\n#{SILENT}", socket.read
end
step("nothing else is served") do
  expect 404, status("/../relay/relay.rb")
  expect 404, status("/%2e%2e/Rakefile")
  expect 404, status("/wasm")
  expect 403, status("/", method: "POST")
end
step("another page cannot use the relay") do
  expect 403, status("/?to=#{TARGET}", origin: "http://example.com", upgrade: true)
  expect 403, status("/?to=#{TARGET}", upgrade: true)
  expect 403, status("/?to=#{TARGET}", origin: "http://example.com:#{PORT}", host: "example.com:#{PORT}", upgrade: true)
  expect 403, status("/", host: "example.com:#{PORT}")
end
step("only the named accessories can be reached") do
  expect 403, status("/?to=127.0.0.1:22", origin: "http://#{HOST}", upgrade: true)
  expect 403, status("/", origin: "http://#{HOST}", upgrade: true)
  expect 502, status("/?to=#{CLOSED}", origin: "http://#{HOST}", upgrade: true)
end
step("it listens on this computer only") do
  Socket.ip_address_list.select { |address| address.ipv4? && !address.ipv4_loopback? }.each do |address|
    TCPSocket.new(address.ip_address, PORT, connect_timeout: 2).close
    raise "it answers on #{address.ip_address}"
  rescue Errno::ECONNREFUSED, Errno::ETIMEDOUT, IO::TimeoutError
    nil
  end
end
step("the handshake is that of RFC 6455") do
  socket, code, answer = connect
  expect 101, code
  raise answer unless answer.include?("Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n")
  socket.close
end
step("bytes pass unchanged, whatever their number") do
  socket, = connect
  [1, 125, 126, 1042, 5000, 60_000].each do |size|
    bytes = Random.bytes(size)
    send_frame(socket, bytes)
    back = "".b
    back << read_frame(socket)[1] while back.bytesize < size
    raise "#{size} bytes changed" unless back == bytes
  end
  send_frame(socket, "hello", kind: 9)
  expect [10, "hello"], read_frame(socket)
  socket.close
end
step("two connections do not wait for each other") do
  first, second = connect[0], connect[0]
  send_frame(second, "two")
  expect [2, "two"], read_frame(second)
  send_frame(first, "one")
  expect [2, "one"], read_frame(first)
  [first, second].each(&:close)
end
step("an accessory that does not answer holds up no other") do
  silent = TCPSocket.new("127.0.0.1", PORT)
  silent.write("GET /?to=#{SILENT} HTTP/1.1\r\nHost: #{HOST}\r\nOrigin: http://#{HOST}\r\nUpgrade: websocket\r\n\r\n")
  sleep 0.3
  socket, = connect
  send_frame(socket, "one")
  expect [2, "one"], read_frame(socket)
  raise "the silent one answered" if silent.wait_readable(0)
  [silent, socket].each(&:close)
end
step("closing one side closes the other") do
  socket, = open("/?to=#{OTHER}", origin: "http://#{HOST}", upgrade: true)
  accessory = ACCEPTING.accept
  accessory.timeout = 10
  send_frame(socket, "", kind: 8)
  expect nil, accessory.read(1)
  expect nil, socket.read(1)

  socket, = open("/?to=#{OTHER}", origin: "http://#{HOST}", upgrade: true)
  ACCEPTING.accept.close
  expect nil, socket.read(1)
end
puts "PASS"
