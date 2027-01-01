class GPIO
  IN = 1
  OUT = 2
  PULL_UP = 8
  PULL_DOWN = 16

  # The level of each pin: what the program wrote, or what a test sets for an input.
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

  def read
    GPIO.pins[@pin] || 0
  end

  def high?
    read == 1
  end

  def low?
    read == 0
  end
end
