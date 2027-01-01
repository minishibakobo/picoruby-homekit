class GPIO
  IN = 1
  OUT = 2

  # The last value written to each pin.
  def self.pins
    @pins ||= {}
  end

  def initialize(pin, flags)
    @pin = pin
  end

  def write(value)
    GPIO.pins[@pin] = value
    0
  end
end
