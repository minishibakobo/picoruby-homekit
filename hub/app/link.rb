# A switch of an accessory as the hub last saw it
class Switch
  attr_reader :link, :aid, :iid, :name
  attr_accessor :on

  def initialize(link, aid, iid, name, on)
    @link = link
    @aid = aid
    @iid = iid
    @name = name
    @on = on
  end
end

# Keeps the connection to one paired accessory. Its task connects again when the connection is lost.
class Link
  RETRY = [1, 2, 5, 10, 30]

  attr_reader :address, :pairing, :switches, :status

  def initialize(home, address, pairing)
    @home = home
    @address = address
    @pairing = pairing
    @switches = []
    @status = "connecting"
  end

  def start
    Task.new(name: "link #{@address}") do
      tries = 0
      until @removed
        begin
          connect
          tries = 0
          work
          self.status = "disconnected"
        rescue StandardError => e
          self.status = "disconnected: #{e.message}"
          @home.log("#{@address}: #{e.message}") if @removed
        end
        @wire.close if @wire
        @wire = nil
        next if @removed
        sleep(RETRY[tries] || RETRY.last)
        tries += 1
      end
    end
  end

  def connected?
    @status == "connected"
  end

  # Returns at once; the switch changes when the accessory has answered.
  def write(switch, on)
    asked = connected? && @wire.post do
      @accessory.write(switch.aid, switch.iid, on)
      @home.changed(switch, on)
    end
    @home.log("#{switch.name}: not connected") unless asked
  end

  def remove
    @wire.post do
      @pairing.remove(@connection)
      forget
    end
  end

  # Only on our side
  def forget
    @removed = true
    @wire.close if @wire
    @home.removed(self)
  end

  private

  def status=(status)
    return if @removed
    @status = status
    @home.draw(self)
  end

  def connect
    self.status = "connecting"
    @wire = Wire.new(@address)
    @connection = HAP::Connection.new(@wire)
    @pairing.verify(@connection)
    @accessory = HAP::Accessory.new(@connection)
    known = @switches
    found = @accessory.switches
    @switches = found.map do |now|
      known.find { |switch| switch.aid == now[:aid] && switch.iid == now[:iid] && switch.name == now[:name] } ||
        Switch.new(self, now[:aid], now[:iid], now[:name], now[:on])
    end
    @switches.each { |switch| @accessory.subscribe(switch.aid, switch.iid) }
    self.status = "connected"
    # What changed while we were away, or before we subscribed
    @switches.each { |switch| @home.changed(switch, @accessory.read(switch.aid, switch.iid)) }
  end

  def work
    while true
      tell_changes
      item = @wire.wait
      case item
      when nil then return
      when Proc then item.call
      else @connection.receive(item)
      end
      return if @removed
    end
  end

  def tell_changes
    @accessory.changes.each do |aid, iid, on|
      switch = @switches.find { |one| one.aid == aid && one.iid == iid }
      @home.changed(switch, on) if switch
    end
  end
end
