require "socket"

def step(name)
  yield
  puts "ok   #{name}"
rescue StandardError => e
  puts "FAIL #{name}: #{e.class}: #{e.message}"
  exit 1
end

def wait_until(what, timeout: 30)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
  until (found = yield)
    raise "no #{what} in #{timeout} s" if deadline < Process.clock_gettime(Process::CLOCK_MONOTONIC)
    sleep 0.05
  end
  found
end

def free_port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }

# Starts the relay in PicoRuby, and stops it when the test ends. Returns its port.
def start_relay(picoruby, *accessories, log: File::NULL)
  port = free_port
  pid = Process.spawn(picoruby, File.expand_path("../relay/relay.rb", __dir__), port.to_s, *accessories, out: log, err: log)
  at_exit do
    Process.kill("TERM", pid)
    Process.wait(pid)
  end
  wait_until("relay") do
    raise "the relay ended" if Process.wait(pid, Process::WNOHANG)
    TCPSocket.new("127.0.0.1", port).close || true
  rescue Errno::ECONNREFUSED
    nil
  end
  port
end
