# Loads the hub in order, then the rules in automation.rb.
require "js"
require "json"

def source(path)
  text = nil
  JS.global.fetch(path) do |response|
    raise "#{path}: #{response[:status]}" unless response[:ok]
    text = response.to_binary.force_encoding("UTF-8")
  end
  text
end

%w[wire.rb link.rb passkey.rb vault.rb home.rb screen.rb].each { |file| eval(source(file), nil, file) }

vault = Vault.new
$home = Home.new(vault)
screen = Screen.new($home, vault, source("accessories").split("\n"))
begin
  $home.instance_eval(source("automation.rb"), "automation.rb")
rescue StandardError, SyntaxError => e
  $home.log("automation.rb: #{e.message} (#{e.class})")
end
screen.ready
