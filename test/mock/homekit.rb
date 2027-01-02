module HomeKit
  # Plays the Home app for a program, without a board or a network.
  class Mock
    MAX_SERVICES = 8
    MAX_TURNS = 10

    # Runs the program in the file until it waits for the Home app.
    def self.run(path)
      # In an object of its own, so that the program can define methods.
      new(Object.new.instance_eval { eval("Proc.new do\n#{File.read(path)}\nend", nil, path, 0) })
    end

    attr_reader :name, :setup_code

    def initialize(program = nil, &block)
      @switches = {}
      @lights = {}
      @sensors = {}
      @values = []
      @writes = []
      HomeKit.mock = self
      @program = Fiber.new(&(program || block))
      go_on
    end

    # Taps the switch or the light in the Home app. Returns after its block has run.
    def turn_on(name)
      write(name, true)
    end

    def turn_off(name)
      write(name, false)
    end

    # Changes the light in the Home app, and leaves the values that are not given.
    def set(name, on: nil, brightness: nil, hue: nil, saturation: nil)
      id = id_of(name, @lights)
      change(id, [on, brightness, hue, saturation])
      @writes << [id] unless @writes.include?([id])
      go_round
    end

    # What the Home app shows for a switch or a light.
    def on?(name)
      @values[id_of(name, @switches.merge(@lights))][0]
    end

    # What the Home app shows for a sensor.
    def value(name)
      @values[id_of(name, @sensors)][0]
    end

    def brightness(name)
      @values[id_of(name, @lights)][1]
    end

    # The hue and the saturation that the Home app shows for a light.
    def color(name)
      @values[id_of(name, @lights)][2, 2]
    end

    def switches
      @switches.keys
    end

    def lights
      @lights.keys
    end

    def sensors
      @sensors.keys
    end

    # From here on, what the program calls through HomeKit::Accessory.

    def setup(name, setup_code)
      return false if @name
      @name = name
      @setup_code = setup_code
      true
    end

    def add(kind, name, values)
      return nil if @values.size == MAX_SERVICES
      among(kind)[name] = @values.size
      @values << values
      @values.size - 1
    end

    # The program gets nil once before it stops here, so that the rest of its loop runs too.
    def take_write
      Fiber.yield if @idle
      write = @writes.shift
      @idle = write.nil?
      write.concat(@values[write[0]]) if write && write.size == 1
      write
    end

    def update(id, values)
      change(id, values)
      true
    end

    private

    def among(kind)
      case kind
      when Switch::KIND then @switches
      when Light::KIND, ColorLight::KIND then @lights
      else @sensors
      end
    end

    def change(id, values)
      values.each_with_index { |value, index| @values[id][index] = value unless value.nil? }
    end

    def write(name, value)
      return set(name, on: value) if @lights[name]
      id = id_of(name, @switches)
      @values[id] = [value]
      @writes << [id, value]
      go_round
    end

    def go_round
      @idle = false
      turns = 0
      until @idle
        raise Error, "the program does not call process" if turns == MAX_TURNS
        go_on
        turns += 1
      end
      self
    end

    def id_of(name, among)
      among[name] or raise ArgumentError, "no #{name} in #{among.keys.inspect}"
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

    def _add(kind, name, *values)
      mock.add(kind, name, values)
    end

    def _start
      true
    end

    def _take_write
      mock.take_write
    end

    def _update(id, *values)
      mock.update(id, values)
    end
  end
end
