module HomeKit
  # Plays the Home app for a program, without a board or a network.
  class Mock
    MAX_SERVICES = 8
    MAX_TURNS = 10

    # Runs the program in the file until it waits for the Home app.
    def self.run(path)
      new(eval("Proc.new do\n#{File.read(path)}\nend", nil, path, 0))
    end

    attr_reader :name, :setup_code

    def initialize(program = nil, &block)
      @services = []
      @values = []
      @writes = []
      HomeKit.mock = self
      @program = Fiber.new(&(program || block))
      go_on
    end

    # Taps the switch in the Home app. Returns after its block has run.
    def turn_on(name)
      write(name, true)
    end

    def turn_off(name)
      write(name, false)
    end

    # What the Home app shows for a switch.
    def on?(name)
      @values[id_of(name, true)]
    end

    # What the Home app shows for a sensor.
    def value(name)
      @values[id_of(name, false)]
    end

    def switches
      names(true)
    end

    def sensors
      names(false)
    end

    # From here on, what the program calls through HomeKit::Accessory.

    def setup(name, setup_code)
      return false if @name
      @name = name
      @setup_code = setup_code
      true
    end

    def add(kind, name, value)
      return nil if @services.size == MAX_SERVICES
      @services << [kind == Switch::KIND, name]
      @values << value
      @services.size - 1
    end

    # The program gets nil once before it stops here, so that the rest of its loop runs too.
    def take_write
      Fiber.yield if @idle
      write = @writes.shift
      @idle = write.nil?
      write
    end

    def update(id, value)
      @values[id] = value
      true
    end

    private

    def write(name, value)
      id = id_of(name, true)
      @values[id] = value
      @writes << [id, value]
      @idle = false
      turns = 0
      until @idle
        raise Error, "the program does not call process" if turns == MAX_TURNS
        go_on
        turns += 1
      end
      self
    end

    def names(switch)
      @services.select { |service| service[0] == switch }.map { |service| service[1] }
    end

    def id_of(name, switch)
      @services.index([switch, name]) or
        raise ArgumentError, "no #{switch ? "switch" : "sensor"} #{name} in #{names(switch).inspect}"
    end

    def go_on
      @program.resume
      raise Error, "the program ended; HomeKit works only while it runs" unless @program.alive?
    end
  end

  class << self
    attr_accessor :mock

    def _setup(name, setup_code, setup_id, version)
      mock.setup(name, setup_code)
    end

    def _add(kind, name, value)
      mock.add(kind, name, value)
    end

    def _start
      true
    end

    def _take_write
      mock.take_write
    end

    def _update(id, value)
      mock.update(id, value)
    end
  end
end
