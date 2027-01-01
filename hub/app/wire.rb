# The transport of HAP in the browser: a WebSocket to the relay, which has a TCP connection to the accessory.
# One task owns it. What comes from the accessory and what others want done with it wait in the same queue.
class Wire
  TIMEOUT = 15_000

  def initialize(address)
    @address = address
    @queue = Task::Queue.new
    @jobs = []
    @socket = JS::WebSocket.new("ws://#{JS.global[:location][:host]}/?to=#{address}")
    @socket.binaryType = "arraybuffer"
    @socket.onopen { put(:open) }
    @listener = @socket.onmessage { |bytes| put(bytes) }
    @socket.onclose { @queue.close }
    raise HAP::Error, "cannot reach #{address}" unless @queue.pop(timeout_ms: TIMEOUT) == :open
  rescue HAP::Error
    close
    raise
  end

  def write(bytes)
    @socket.send_binary(bytes)
  end

  def read
    while true
      item = @queue.pop(timeout_ms: TIMEOUT)
      return item unless item.is_a?(Proc) || item.nil?
      @jobs << item if item
      next if item
      return nil if @queue.closed?
      raise HAP::Error, "#{@address} does not answer"
    end
  end

  # Runs the block in the task that owns the wire. Returns false when the wire is closed.
  def post(&job)
    put(job)
  end

  # Waits for the next thing to do: bytes, or a block. nil when the wire is closed
  def wait
    @jobs.shift || @queue.pop
  end

  def close
    return unless @socket
    @socket.close
    # Ends the task behind onmessage; those of onopen and onclose end by themselves.
    JS::Object._close_event_queue(@listener)
  end

  private

  def put(item)
    return false if @queue.closed?
    @queue << item
    true
  end
end
