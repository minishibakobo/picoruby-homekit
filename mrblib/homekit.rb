module HomeKit
  class Error < StandardError; end

  # What an accessory holds. KIND is homekit_kind_t of include/homekit.h.
  class Service
    attr_reader :name

    def initialize(name)
      @name = name
      update(self.class::FIRST)
    end

    def update(value)
      @value = _value(value)
      HomeKit._update(@id, @value) if @id
      self
    end

    def _add
      @id = HomeKit._add(self.class::KIND, @name, @value)
    end

    # Differs when the Home app has to read the accessory again.
    def _key
      "#{self.class::KIND} #{@name}"
    end

    def _value(value)
      value ? true : false
    end
  end

  class Switch < Service
    KIND = 0
    FIRST = false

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

    def _key
      @name
    end
  end

  class MotionSensor < Service
    KIND = 1
    FIRST = false
  end

  class NumberSensor < Service
    FIRST = 0

    def _value(value)
      min, max, steps = self.class::RANGE
      unless (value.is_a?(Integer) || value.is_a?(Float)) && value >= min && value <= max
        raise ArgumentError, "#{@name}: #{value.inspect} is not a number from #{min} to #{max}"
      end
      (value * steps).round / steps.to_f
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
    FIRST = false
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
        @services[write[0]].write(write[1])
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
