class RMT
  # The last bytes sent from each pin.
  def self.pins
    @pins ||= {}
  end

  def initialize(pin, t0h_ns: 0, t0l_ns: 0, t1h_ns: 0, t1l_ns: 0, reset_ns: 0)
    @pin = pin
  end

  def write(bytes)
    RMT.pins[@pin] = bytes
  end
end
