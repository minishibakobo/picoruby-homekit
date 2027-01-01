class HAPConnectionTest < Picotest::Test
  # Gives the answers piece by piece, and keeps what was written.
  class Transport
    attr_reader :written

    def initialize(pieces)
      @pieces = pieces
      @written = ""
    end

    def write(bytes)
      @written << bytes
    end

    def read
      @pieces.shift
    end
  end

  RESPONSE = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello"
  CHUNKED = "HTTP/1.1 207 Multi\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nhel\r\n2\r\nlo\r\n0\r\n\r\n"
  EVENT = "EVENT/1.0 200 OK\r\nContent-Length: 4\r\n\r\nnews"
  KEY = "k" * 32

  def sealed(plain, count)
    size = [plain.bytesize].pack("v")
    size + HAP::Crypto.seal(KEY, [count, 0].pack("VV"), plain, size)
  end

  def each_byte(bytes)
    (0...bytes.bytesize).map { |at| bytes.byteslice(at, 1) }
  end

  def test_an_answer_may_come_byte_by_byte
    connection = HAP::Connection.new(Transport.new(each_byte(RESPONSE + CHUNKED)))
    assert_equal [200, "hello"], connection.request("GET", "/a")
    assert_equal [207, "hello"], connection.request("GET", "/b")
  end

  def test_an_event_before_the_answer_is_kept
    connection = HAP::Connection.new(Transport.new([EVENT + RESPONSE]))
    assert_equal [200, "hello"], connection.request("GET", "/")
    assert_equal ["news"], connection.take_events
    assert_equal [], connection.take_events
  end

  def test_an_event_may_come_while_nothing_waits
    connection = HAP::Connection.new(Transport.new([]))
    connection.receive(EVENT)
    assert_equal ["news"], connection.take_events
  end

  def test_a_closed_connection_is_an_error
    assert_raise(HAP::Error) { HAP::Connection.new(Transport.new([])).request("GET", "/") }
  end

  def test_encrypted_frames
    transport = Transport.new(each_byte(sealed(RESPONSE.byteslice(0, 20), 0) + sealed(RESPONSE.byteslice(20, 100), 1)))
    connection = HAP::Connection.new(transport)
    connection.encrypt(KEY, KEY)
    assert_equal [200, "hello"], connection.request("PUT", "/", "x" * 2000)
    head = "PUT / HTTP/1.1\r\nHost: accessory\r\nContent-Type: application/hap+json\r\nContent-Length: 2000\r\n\r\n"
    request = head + "x" * 2000
    frames = [0, 1024, 2048].map { |at| request.byteslice(at, 1024) }.reject { |piece| piece.empty? }
    count = -1
    assert_equal frames.map { |piece| sealed(piece, count += 1) }.join, transport.written
  end

  def test_a_forged_frame_is_an_error
    frame = sealed(RESPONSE, 0)
    frame.setbyte(5, frame.getbyte(5) ^ 1)
    connection = HAP::Connection.new(Transport.new([frame]))
    connection.encrypt(KEY, KEY)
    assert_raise(HAP::Error) { connection.request("GET", "/") }
  end

  def test_tlv_splits_a_long_value
    encoded = HAP::TLV.encode(public_key: "k" * 300, state: 3)
    assert_equal 2 + 255 + 2 + 45 + 3, encoded.bytesize
    assert_equal({ public_key: "k" * 300, state: "\x03" }, HAP::TLV.decode(encoded))
    assert_raise(HAP::Error) { HAP::TLV.decode("\x03\x05ab") }
  end
end
