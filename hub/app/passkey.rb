# A passkey of this computer, which Touch ID guards. For an input it gives a secret that it gives to nobody else: the PRF
# extension of WebAuthn. The secret comes only after a touch, and only to a page of this origin.
#
# The browser asks for the finger only in a click, so create and ask start at once. get waits for the answer.
class Passkey
  class Refused < StandardError; end

  # A browser has passkeys for a name such as localhost, and none for an address.
  def self.usable?
    return false unless JS.global[:location][:hostname].to_s == "localhost"
    passkeys = JS.global[:PublicKeyCredential]
    return false if passkeys.nil?
    passkeys.isUserVerifyingPlatformAuthenticatorAvailable.await == true
  end

  def self.create(input)
    new(credentials.create(JS::Bridge.to_js("publicKey" => {
      "challenge" => bytes(Random.urandom(32)), # nobody checks the answer: what counts is the secret
      "rp" => { "name" => "PicoRuby hub" },
      "user" => { "id" => bytes(Random.urandom(16)), "name" => "PicoRuby hub", "displayName" => "PicoRuby hub" },
      "pubKeyCredParams" => [-7, -257].map { |algorithm| { "type" => "public-key", "alg" => algorithm } },
      "authenticatorSelection" => { "authenticatorAttachment" => "platform", "residentKey" => "preferred",
                                    "userVerification" => "required" },
      "extensions" => prf(input)
    })))
  end

  def self.ask(id, input)
    new(credentials.get(JS::Bridge.to_js("publicKey" => {
      "challenge" => bytes(Random.urandom(32)),
      "allowCredentials" => [{ "type" => "public-key", "id" => bytes(id) }],
      "userVerification" => "required",
      "extensions" => prf(input)
    })))
  end

  def self.credentials
    JS.global[:navigator][:credentials]
  end

  def self.prf(input)
    { "prf" => { "eval" => { "first" => bytes(input) } } }
  end

  def self.bytes(string)
    JS.global[:Uint8Array].from(JS::Bridge.to_js(string.bytes))
  end

  attr_reader :id, :secret

  def initialize(promise)
    @promise = promise
  end

  # The secret stays nil when a new passkey does not tell it yet; ask for it then.
  def get
    answer = @promise.await
    raise Refused, "the browser gave no passkey" if answer.nil?
    @id = string(answer[:rawId])
    prf = answer.getClientExtensionResults[:prf]
    raise Refused, "the passkeys of this browser cannot make a key" if prf.nil? || prf[:enabled] == false
    results = prf[:results]
    @secret = string(results[:first]) unless results.nil?
    self
  end

  private

  def string(buffer)
    view = JS.global[:Reflect].construct(JS.global[:Uint8Array], JS::Bridge.to_js([buffer]))
    JS.global[:Array].from(view).to_a.pack("C*")
  end
end
