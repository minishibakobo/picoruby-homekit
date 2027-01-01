# Serves the hub's page, and carries bytes between its WebSocket and the accessories that the command line names.
# It does not read what it carries.
#
# picoruby relay/relay.rb PORT [ACCESSORY_HOST:PORT ...]
require "socket"
require "digest"
require "base64"

class Relay
  TYPES = { "html" => "text/html; charset=utf-8", "js" => "text/javascript", "wasm" => "application/wasm",
            "rb" => "text/plain; charset=utf-8" }
  # The page holds keys: it runs only its own scripts, and talks only to this relay.
  POLICY = "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src data:; " \
           "frame-ancestors 'none'; form-action 'none'; base-uri 'none'"
  GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
  LARGEST = 65536

  class Refused < StandardError; end

  def initialize(port, accessories, root)
    @port = port
    @accessories = accessories
    @files = {}
    ["", "wasm/"].each do |directory|
      Dir.entries("#{root}/#{directory}").each do |name|
        file = "#{root}/#{directory}#{name}"
        @files["/#{directory}#{name}"] = file if TYPES[name.split(".").last.to_s] && File.file?(file)
      end
    end
    @files["/"] = @files["/index.html"]
  end

  # Only programs on this computer can connect.
  def run
    server = TCPServer.new("127.0.0.1", @port)
    puts "Open http://localhost:#{@port}/"
    puts @accessories.empty? ? "No accessory is named, so none can be reached" : "It may reach #{@accessories.join(", ")}"
    while true
      client = server.accept
      # A process of its own: an accessory that does not answer holds all tasks of the process that connects to it.
      fork do
        server.close
        visit(client)
      end
      client.close
      reap
    end
  end

  private

  def reap
    nil while Process.waitpid(-1, Process::WNOHANG)
  rescue Errno::ECHILD
    nil # none is left
  end

  def visit(client)
    stream = Stream.new(client)
    method, path, headers = stream.request
    check(method, headers)
    if headers["upgrade"].to_s.downcase == "websocket"
      carry(stream, path, headers)
    elsif path == "/accessories"
      reply(stream, "200 OK", "text/plain", @accessories.join("\n"))
    elsif (file = @files[path])
      send_file(stream, file)
    else
      reply(stream, "404 Not Found", "text/plain", "not found")
    end
  rescue Refused => e
    reply(stream, "403 Forbidden", "text/plain", e.message)
  rescue EOFError, IOError, SystemCallError
    nil # the browser left
  ensure
    stream.close
  end

  # Another web page in the same browser can send requests here too. Its name or its origin is not ours.
  def check(method, headers)
    hosts = ["127.0.0.1:#{@port}", "localhost:#{@port}"]
    raise Refused, "only GET" unless method == "GET"
    raise Refused, "unknown host" unless hosts.include?(headers["host"])
    origin = headers["origin"]
    raise Refused, "another page" if origin && origin != "http://#{headers["host"]}"
    raise Refused, "no origin" if headers["upgrade"] && !origin
  end

  def reply(stream, status, type, body)
    head(stream, status, type, body.bytesize)
    stream.write(body)
  end

  def send_file(stream, path)
    head(stream, "200 OK", TYPES[path.split(".").last], File.size(path))
    File.open(path, "rb") do |file|
      while (bytes = file.read(LARGEST))
        stream.write(bytes)
      end
    end
  end

  def head(stream, status, type, size)
    stream.write("HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{size}\r\n" \
                 "Content-Security-Policy: #{POLICY}\r\nX-Content-Type-Options: nosniff\r\n" \
                 "Cache-Control: no-cache\r\nConnection: close\r\n\r\n")
  end

  def carry(stream, path, headers)
    target = path.split("?to=", 2)[1]
    raise Refused, "this accessory is not named" unless @accessories.include?(target)
    host, port = target.split(":")
    begin
      accessory = Stream.new(TCPSocket.new(host, port.to_i))
    rescue StandardError => e
      return reply(stream, "502 Bad Gateway", "text/plain", "#{target}: #{e.class}")
    end
    accept = Base64.strict_encode64(Digest::SHA1.digest("#{headers["sec-websocket-key"]}#{GUID}"))
    stream.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n" \
                 "Sec-WebSocket-Accept: #{accept}\r\n\r\n")
    Task.new { back(accessory, stream) }
    forth(stream, accessory)
  ensure
    accessory.close if accessory
  end

  def forth(stream, accessory)
    while (bytes = stream.frame)
      accessory.write(bytes)
    end
  end

  def back(accessory, stream)
    while true
      stream.write_frame(2, accessory.some)
    end
  rescue EOFError, IOError, SystemCallError
    stream.close
  end

  # A socket that gives the number of bytes that are asked for, and the frames of a WebSocket
  class Stream
    def initialize(socket)
      @socket = socket
      @buffer = ""
    end

    def write(bytes)
      @socket.write(bytes)
    end

    def close
      @socket.close unless @socket.closed?
    end

    def some
      @socket.readpartial(4096)
    end

    def take(size)
      @buffer << some while @buffer.bytesize < size
      taken = @buffer.byteslice(0, size)
      @buffer = @buffer.byteslice(size, @buffer.bytesize) || ""
      taken
    end

    def request
      until (finish = @buffer.byteindex("\r\n\r\n"))
        raise EOFError, "the request is too long" if LARGEST < @buffer.bytesize
        @buffer << some
      end
      first, *lines = take(finish + 4).split("\r\n")
      headers = {}
      lines.each do |line|
        name, value = line.split(":", 2)
        headers[name.downcase] = value.to_s.strip
      end
      method, path = first.split(" ")
      [method, path, headers]
    end

    # The bytes of the next frame with data, or nil when the browser closes the WebSocket
    def frame
      while true
        head = take(2)
        size = head.getbyte(1) & 127
        size = take(2).unpack1("n") if size == 126
        raise EOFError, "the frame is too long" if size == 127
        mask = take(4)
        bytes = take(size)
        i = 0
        while i < size
          bytes.setbyte(i, bytes.getbyte(i) ^ mask.getbyte(i & 3))
          i += 1
        end
        case head.getbyte(0) & 15
        when 0, 1, 2 then return bytes
        when 8 then return nil
        when 9 then write_frame(10, bytes)
        end
      end
    end

    # Only for what fits in 16 bits of length
    def write_frame(kind, bytes)
      size = bytes.bytesize
      write((size < 126 ? [128 | kind, size].pack("CC") : [128 | kind, 126, size].pack("CCn")) + bytes)
    end
  end
end

port, *accessories = ARGV
root = "#{File.dirname(__FILE__)}/../app"
unless File.exist?("#{root}/wasm/picoruby.wasm")
  $stderr.puts "run picorake build first"
  exit 1
end
begin
  Relay.new(port.to_i, accessories, root).run
rescue Interrupt
  nil
end
