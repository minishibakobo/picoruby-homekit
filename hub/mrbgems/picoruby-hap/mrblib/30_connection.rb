module HAP
  # HTTP over a transport, encrypted once the keys are set
  class Connection
    FRAME = 1024
    TAG = 16

    def initialize(transport)
      @transport = transport
      @sealed = ""
      @plain = ""
      @responses = []
      @events = []
    end

    def encrypt(read_key, write_key)
      @read_key = read_key
      @write_key = write_key
      @reads = @writes = 0
    end

    # Returns the status and the body. Events that come first are kept for take_events.
    def request(method, path, body = nil, type = "application/hap+json")
      head = "#{method} #{path} HTTP/1.1\r\nHost: accessory\r\n"
      head << "Content-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\n" if body
      write("#{head}\r\n#{body}")
      while @responses.empty?
        bytes = @transport.read
        raise Error, "the accessory closed the connection" unless bytes
        receive(bytes)
      end
      @responses.shift
    end

    # Takes bytes that came while no request waits.
    def receive(bytes)
      if @read_key
        @sealed << bytes
        decrypt
      else
        @plain << bytes
      end
      nil while take_message
    end

    # The bodies of the events since the last call
    def take_events
      events = @events
      @events = []
      events
    end

    private

    def write(bytes)
      return @transport.write(bytes) unless @write_key
      frames = ""
      at = 0
      while at < bytes.bytesize
        piece = bytes.byteslice(at, FRAME)
        size = [piece.bytesize].pack("v")
        frames << size << Crypto.seal(@write_key, nonce(@writes), piece, size)
        @writes += 1
        at += FRAME
      end
      @transport.write(frames)
    end

    def decrypt
      while 2 <= @sealed.bytesize
        head = @sealed.byteslice(0, 2)
        size = head.unpack1("v") + TAG
        break if @sealed.bytesize < 2 + size
        plain = Crypto.open(@read_key, nonce(@reads), @sealed.byteslice(2, size), head)
        raise Error, "a message of the accessory is not authentic" unless plain
        @reads += 1
        @plain << plain
        @sealed = rest(@sealed, 2 + size)
      end
    end

    def nonce(count)
      [count, 0].pack("VV")
    end

    def rest(bytes, from)
      bytes.byteslice(from, bytes.bytesize) || ""
    end

    # Takes one whole message out of @plain. Returns nil when there is none yet.
    def take_message
      head_end = @plain.byteindex("\r\n\r\n")
      return unless head_end
      lines = @plain.byteslice(0, head_end).split("\r\n")
      headers = {}
      lines.drop(1).each do |line|
        name, value = line.split(":", 2)
        headers[name.downcase] = value.to_s.strip
      end
      from = head_end + 4
      if headers["transfer-encoding"] == "chunked"
        body, finish = chunks(from)
      else
        finish = from + headers["content-length"].to_i
        body = @plain.byteslice(from, finish - from) if finish <= @plain.bytesize
      end
      return unless body

      @plain = rest(@plain, finish)
      protocol, status = lines[0].split(" ")
      if protocol.start_with?("EVENT/")
        @events << body
      else
        @responses << [status.to_i, body]
      end
      true
    end

    # Returns the body and the place after it, or nil when a part is still to come.
    def chunks(at)
      body = ""
      loop do
        line_end = @plain.byteindex("\r\n", at)
        return unless line_end
        size = @plain.byteslice(at, line_end - at).to_i(16)
        at = line_end + 2
        return if @plain.bytesize < at + size + 2
        body << @plain.byteslice(at, size)
        at += size + 2
        return [body, at] if size == 0
      end
    end
  end
end
