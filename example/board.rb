require "io/console"
require "open3"

module Board
  BUILD = File.expand_path("build/dualkey", __dir__)
  SET_LINES = 0x8004746c
  CLEAR_LINES = 0x8004746b
  DTR = [2].pack("i")
  RTS = [4].pack("i")

  module_function

  def python
    root = ENV["IDF_TOOLS_PATH"] || File.expand_path("~/.espressif")
    Dir["#{root}/python_env/idf5.5_*/bin/python"].max or raise "no Python of ESP-IDF v5.5 in #{root}"
  end

  def esptool(port, *arguments)
    output, status = Open3.capture2e(python, "-m", "esptool", "--port", port, *arguments)
    [output, status.success?]
  end

  def port
    ports = ENV["ESPPORT"] ? [ENV["ESPPORT"]] : Dir["/dev/cu.usbmodem*"]
    raise "found #{ports.size} USB serial ports; name the board's with ESPPORT=" unless ports.size == 1
    ports.first
  end

  def find
    found = port
    output, ok = esptool(found, "--after", "no_reset", "flash_id")
    raise "no answer on #{found}; unplug the board, plug it in and try again" unless ok
    fits = output.include?("ESP32-S3") && output.include?("Detected flash size: 8MB") && !output.include?("PSRAM")
    raise "#{found} is not a DualKey (an ESP32-S3 with 8 MB of flash and no PSRAM)" unless fits
    found
  end

  class Serial
    def initialize(port)
      @port = port
      @log = +"".b
      @reader = Thread.new { read_forever }
      @reader.report_on_exception = false
      sleep 0.05 until @serial
    end

    def restart
      @log.clear
      @serial.ioctl(CLEAR_LINES, DTR)
      @serial.ioctl(SET_LINES, RTS)
      sleep 0.1
      @serial.ioctl(CLEAR_LINES, RTS)
    end

    def send_line(line) = @serial.syswrite("#{line}\n")

    def wait_for(pattern, seconds)
      deadline = Time.now + seconds
      until (found = @log.match(pattern))
        raise "no answer from the board in #{seconds} s" if Time.now > deadline
        sleep 0.1
      end
      found[0]
    end

    def scan(pattern) = @log.scan(pattern)

    private

    def read_forever
      loop do
        @serial = File.open(@port, File::RDWR | File::NOCTTY | File::NONBLOCK).tap(&:raw!)
        loop do
          @serial.wait_readable
          @log << @serial.readpartial(4096)
        end
      rescue EOFError, SystemCallError
        sleep 0.1
      end
    end
  end
end
