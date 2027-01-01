# All paired accessories, and the rules between their switches
class Home
  attr_reader :links
  attr_writer :screen

  def initialize(vault)
    @vault = vault
    @links = []
    @rules = []
  end

  # What a rule can say

  def on(name, &block)
    @rules << [name, true, block]
  end

  def off(name, &block)
    @rules << [name, false, block]
  end

  def turn_on(name)
    write(name, true)
  end

  def turn_off(name)
    write(name, false)
  end

  def on?(name)
    find(name).on
  end

  # Connects to what was paired before.
  def unlock(passphrase)
    @vault.unlock(passphrase).each { |kept| add(kept["address"], HAP::Pairing.load(kept["pairing"])) }
  end

  # Returns the time it took, in milliseconds.
  def pair(address, code)
    raise HAP::Error, "#{address} is paired already" if link(address)
    @vault.list # raises when the new key could not be kept
    from = Time.now.to_f
    wire = Wire.new(address)
    pairing = HAP::Pairing.setup(HAP::Connection.new(wire), code)
    took = ((Time.now.to_f - from) * 1000).to_i
    @vault.change { |list| list << { "address" => address, "pairing" => pairing.to_h } }
    add(address, pairing)
    took
  ensure
    wire.close if wire
  end

  def link(address)
    @links.find { |link| link.address == address }
  end

  # What the links tell

  # Runs the rules when this is news.
  def changed(switch, on)
    return if switch.on == on
    switch.on = on
    @screen.show(switch)
    log("#{switch.name} is #{on ? "on" : "off"}")
    @rules.each do |name, value, block|
      next unless name == switch.name && value == on
      begin
        block.call
      rescue StandardError => e
        log("automation.rb: #{e.message} (#{e.class})")
      end
    end
  end

  def removed(link)
    @links.delete(link)
    @vault.change { |list| list.delete_if { |kept| kept["pairing"]["id"] == link.pairing.id } }
    @screen.erase(link)
  end

  def draw(link)
    @screen.draw(link)
  end

  def log(text)
    @screen.log(text)
  end

  private

  def write(name, on)
    switch = find(name)
    switch.link.write(switch, on)
  end

  def find(name)
    @links.each do |link|
      switch = link.switches.find { |one| one.name == name }
      return switch if switch
    end
    raise ArgumentError, "there is no switch #{name}"
  end

  def add(address, pairing)
    link = Link.new(self, address, pairing)
    @links << link
    link.start
  end
end
