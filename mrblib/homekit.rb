module HomeKit
  class Error < StandardError; end

  # What an accessory holds. KIND is homekit_kind_t of include/homekit.h.
  class Service
    attr_reader :name

    def initialize(name)
      @name = name
      @values = self.class::FIRST.dup
    end

    def update(value)
      _tell(value ? true : false)
    end

    def _add
      @id = HomeKit._add(self.class::KIND, @name, *@values)
    end

    # Differs when the Home app has to read the accessory again.
    def _key
      self.class::KIND == Switch::KIND ? @name : "#{self.class::KIND} #{@name}"
    end

    # A value that is nil stays as it is.
    def _tell(*values)
      values.each_with_index { |value, index| @values[index] = value unless value.nil? }
      HomeKit._update(@id, *values) if @id
      self
    end

    def _number(value, min, max, steps = 1)
      unless (value.is_a?(Integer) || value.is_a?(Float)) && value >= min && value <= max
        raise ArgumentError, "#{@name}: #{value.inspect} is not a number from #{min} to #{max}"
      end
      (value * steps).round / steps.to_f
    end
  end

  class Switch < Service
    KIND = 0
    FIRST = [false]

    def on(&block)
      @on = block
      self
    end

    def off(&block)
      @off = block
      self
    end

    def write(value)
      block = value ? @on : @off
      block.call if block
    end
  end

  # Its values are on or off, and the brightness.
  class Light < Switch
    KIND = 5
    FIRST = [false, 100]

    def on?
      @values[0]
    end

    def brightness
      @values[1]
    end

    def update(on = :same, brightness: nil)
      _tell(_on(on), _whole(brightness, 100))
    end

    # The Home app may change a light that is off. There is nothing to do then.
    def write(*values)
      was_on = @values[0]
      @values = values
      if values[0]
        @on.call(*values[1, 3]) if @on
      elsif was_on
        @off.call if @off
      end
    end

    def _on(on)
      on == :same ? nil : (on ? true : false)
    end

    def _whole(value, max)
      value && _number(value, 0, max).to_i
    end
  end

  # Has the hue and the saturation after those.
  class ColorLight < Light
    KIND = 6
    FIRST = [false, 100, 0, 0]

    def hue
      @values[2]
    end

    def saturation
      @values[3]
    end

    def update(on = :same, brightness: nil, hue: nil, saturation: nil)
      _tell(_on(on), _whole(brightness, 100), _whole(hue, 360), _whole(saturation, 100))
    end
  end

  class MotionSensor < Service
    KIND = 1
    FIRST = [false]
  end

  class NumberSensor < Service
    FIRST = [0.0]

    def update(value)
      _tell(_number(value, *self.class::RANGE))
    end
  end

  class TemperatureSensor < NumberSensor
    KIND = 2
    RANGE = [-100, 100, 10]
  end

  class HumiditySensor < NumberSensor
    KIND = 3
    RANGE = [0, 100, 1]
  end

  class ContactSensor < Service
    KIND = 4
    FIRST = [false]
  end

  class Accessory
    POLL_MS = 20

    def initialize(name, *services, setup_code:, setup_id: "PICO")
      @name = name
      @services = services
      @setup_code = setup_code
      @setup_id = setup_id
    end

    def start
      HomeKit._setup(@name, @setup_code, @setup_id, version) or raise Error, "setup of #{@name} failed"
      @services.each do |service|
        service._add or raise Error, "no room for #{service.name}"
      end
      HomeKit._start or raise Error, "start of #{@name} failed"
      self
    end

    def process
      while write = HomeKit._take_write
        @services[write.shift].write(*write)
      end
    end

    def run
      start
      while true
        process
        sleep_ms POLL_MS
      end
    end

    private

    def version
      sum = 0
      @services.each do |service|
        "#{service._key}\n".each_byte { |byte| sum = (sum * 31 + byte) % 1_000_003 }
      end
      "1.#{sum / 1000}.#{sum % 1000}"
    end
  end
end
