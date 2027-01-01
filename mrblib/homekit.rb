module HomeKit
  class Error < StandardError; end

  class Switch
    attr_reader :name

    def initialize(name)
      @name = name
      @value = false
    end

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

    def update(value)
      @value = value ? true : false
      HomeKit._update(@id, @value) if @id
      self
    end

    def _add
      @id = HomeKit._add_switch(@name, @value)
    end
  end

  class Accessory
    POLL_MS = 20

    def initialize(name, *switches, setup_code:, setup_id: "PICO")
      @name = name
      @switches = switches
      @setup_code = setup_code
      @setup_id = setup_id
    end

    def start
      HomeKit._setup(@name, @setup_code, @setup_id, version) or raise Error, "setup of #{@name} failed"
      @by_id = {}
      @switches.each do |switch|
        id = switch._add or raise Error, "no room for the switch #{switch.name}"
        @by_id[id] = switch
      end
      HomeKit._start or raise Error, "start of #{@name} failed"
      self
    end

    def process
      while write = HomeKit._take_write
        @by_id[write[0]].write(write[1])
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
      @switches.each do |switch|
        "#{switch.name}\n".each_byte { |byte| sum = (sum * 31 + byte) % 1_000_003 }
      end
      "1.#{sum / 1000}.#{sum % 1000}"
    end
  end
end
