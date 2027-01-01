module HomeKit
  # Plays the Home app for a program, without a board or a network.
  class Mock
    MAX_SWITCHES = 8
    MAX_TURNS = 10

    # Runs the program in the file until it waits for the Home app.
    def self.run(path)
      new(eval("Proc.new do\n#{File.read(path)}\nend", nil, path, 0))
    end

    attr_reader :name, :setup_code, :switches

    def initialize(program = nil, &block)
      @switches = []
      @states = {}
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

    # What the Home app shows.
    def on?(name)
      @states[id_of(name)]
    end

    # From here on, what the program calls through HomeKit::Accessory.

    def setup(name, setup_code)
      return false if @name
      @name = name
      @setup_code = setup_code
      true
    end

    def add_switch(name, on)
      return nil if @switches.size == MAX_SWITCHES
      @switches << name
      id = @switches.size - 1
      @states[id] = on
      id
    end

    # The program gets nil once before it stops here, so that the rest of its loop runs too.
    def take_write
      Fiber.yield if @idle
      write = @writes.shift
      @idle = write.nil?
      write
    end

    def update(id, on)
      @states[id] = on
      true
    end

    private

    def write(name, value)
      id = id_of(name)
      @states[id] = value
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

    def id_of(name)
      @switches.index(name) or raise ArgumentError, "no switch #{name} in #{@switches.inspect}"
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

    def _add_switch(name, on)
      mock.add_switch(name, on)
    end

    def _start
      true
    end

    def _take_write
      mock.take_write
    end

    def _update(id, on)
      mock.update(id, on)
    end
  end
end
