# The page: shows what the home tells, and tells it what was clicked
class Screen
  LINES = 200

  def initialize(home, vault, addresses)
    @home = home
    @vault = vault
    home.screen = self
    @sections = {}
    @buttons = {}
    @list = element("accessories")
    addresses.each { |address| add(element("address"), "option", address) }
    element("log")[:textContent] = ""
    log("The relay names no accessory. Name one when you start it.") if addresses.empty?
    listen
  end

  # Asks for the passphrase, or for a new one.
  def ready
    fresh = @vault.new?
    element("again")[:hidden] = !fresh
    element("erase")[:hidden] = fresh
    element("passphrase").setAttribute("autocomplete", fresh ? "new-password" : "current-password")
    element("open")[:textContent] = fresh ? "Choose this passphrase" : "Unlock"
    element("unlock")[:hidden] = false
    log("Choose a passphrase. It seals the keys of your accessories in this browser.") if fresh
  end

  def draw(link)
    section = @sections[link] ||= add(@list, "section")
    section[:textContent] = ""
    add(section, "h2", link.address)
    add(section, "p", link.status).setAttribute("class", "status")
    link.switches.each { |switch| add_switch(section, link, switch) }
    button(section, link, "remove", "Remove")
  end

  def erase(link)
    section = @sections.delete(link)
    @list.removeChild(section) if section
  end

  def show(switch)
    button = @buttons[switch]
    button.setAttribute("aria-checked", switch.on ? "true" : "false") if button
  end

  def log(text)
    log = element("log")
    @lines = ((@lines || []) << text).last(LINES)
    log[:textContent] = @lines.join("\n")
    log[:scrollTop] = log[:scrollHeight]
  end

  private

  def element(id)
    JS.document.getElementById(id)
  end

  def add(parent, tag, text = nil)
    child = JS.document.createElement(tag)
    child[:textContent] = text if text
    parent.appendChild(child)
    child
  end

  def button(section, link, action, text)
    button = add(section, "button", text)
    button.setAttribute("data-link", link.address)
    button.setAttribute("data-action", action)
    button
  end

  def add_switch(section, link, switch)
    button = button(section, link, link.switches.index(switch).to_s, switch.name)
    button.setAttribute("class", "switch")
    button.setAttribute("role", "switch")
    @buttons[switch] = button
    show(switch)
  end

  # One listener for all buttons, which come and go
  def listen
    @list.addEventListener("click") do |event|
      target = event[:target]
      link = @home.link(target.getAttribute("data-link").to_s)
      click(link, target.getAttribute("data-action").to_s) if link
    end
    submitted("add") { pair(element("address")[:value].to_s, element("code")[:value].to_s) }
    submitted("unlock") { unlock(element("passphrase")[:value].to_s, element("repeated")[:value].to_s) }
    element("erase").addEventListener("click") { forget_all }
  end

  def submitted(form)
    element(form).addEventListener("submit", sync: true) do |event|
      event.preventDefault
      Task.new { yield }
    end
  end

  def unlock(passphrase, repeated)
    return log("The two passphrases differ") if @vault.new? && passphrase != repeated
    element("open")[:disabled] = true
    sleep 0.05 # the browser shows it before the key takes all of its time
    @home.unlock(passphrase)
    element("passphrase")[:value] = ""
    element("repeated")[:value] = ""
    element("unlock")[:hidden] = true
    element("new")[:hidden] = false
    element("pair")[:disabled] = false
  rescue StandardError => e
    log("Not unlocked: #{e.message}")
  ensure
    element("open")[:disabled] = false
  end

  def forget_all
    return unless JS.global.confirm("Forget the keys of all accessories? They still know this hub: reset each of them.")
    @vault.erase
    JS.global[:location].reload
  end

  def click(link, action)
    if action == "remove"
      remove(link)
    else
      switch = link.switches[action.to_i]
      link.write(switch, !switch.on)
    end
  end

  def remove(link)
    return link.remove if link.connected?
    question = "#{link.address} is not connected. Forget it here? It still knows this hub, so reset it before you pair it again."
    link.forget if JS.global.confirm(question)
  end

  def pair(address, code)
    element("pair")[:disabled] = true
    log("Pairing with #{address}…")
    took = @home.pair(address, code)
    element("code")[:value] = ""
    log("Paired in #{took} ms")
  rescue StandardError => e
    log("Not paired: #{e.message}")
  ensure
    element("pair")[:disabled] = false
  end
end
