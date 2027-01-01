# What the hub remembers between visits: the accessories and their keys, sealed with a key from the passphrase.
# The passphrase and that key are never stored. With a passkey, the key is kept too, sealed with the secret of the passkey.
class Vault
  class Refused < StandardError; end

  PLACE = "picoruby-hub"
  SHORTEST = 12
  # For Argon2id: 64 MiB and three passes, as RFC 9106 recommends where memory is not plenty
  KIBIBYTES = 65_536
  PASSES = 3

  # True until a passphrase is chosen
  def new?
    !kept.is_a?(Hash)
  end

  def unlock(passphrase)
    return choose(passphrase) if new?
    @salt = binary(kept["salt"])
    @key = key(passphrase)
    list
  end

  def passkey?
    !new? && !kept["passkey"].nil?
  end

  # Only in a click
  def ask_passkey
    box = kept["passkey"]
    Passkey.ask(binary(box["id"]), binary(box["input"]))
  end

  def unlock_with(passkey)
    box = kept["passkey"]
    key = HAP::Crypto.open(wrapping_key(passkey.secret, binary(box["input"])), binary(box["nonce"]), binary(box["sealed"]))
    raise Refused, "this passkey does not fit" unless key
    @salt = binary(kept["salt"])
    @key = key
    list
  end

  def add_passkey(passkey, input)
    list # raises when another tab removed the keys
    store("passkey" => { "id" => hex(passkey.id), "input" => hex(input) }.merge(seal(wrapping_key(passkey.secret, input), @key)))
  end

  def remove_passkey
    store("passkey" => nil)
  end

  # [{ "address" =>, "pairing" => }, ...]
  def list
    box = kept
    raise Refused, "the keys were removed in another tab; reload the page" unless box.is_a?(Hash)
    plain = HAP::Crypto.open(@key, binary(box["nonce"]), binary(box["sealed"]))
    raise Refused, "the passphrase is wrong" unless plain
    JSON.parse(plain)
  end

  # The block changes the list. It is read again first, because another tab may have changed it.
  def change
    changed = list
    yield changed
    write(changed)
  end

  def erase
    storage.removeItem(PLACE)
  end

  private

  def choose(passphrase)
    raise Refused, "the passphrase needs #{SHORTEST} characters at least" if passphrase.size < SHORTEST
    plain = kept || [] # an earlier version of the hub kept the list as it is
    @salt = Random.urandom(16)
    @key = key(passphrase)
    write(plain)
    plain
  end

  def key(passphrase)
    HAP::Crypto.argon2id(passphrase, @salt, KIBIBYTES, PASSES)
  end

  def wrapping_key(secret, input)
    raise Refused, "the passkey gave no key" unless secret
    HAP::Crypto.hkdf(secret, input, "picoruby-hub passkey")
  end

  def write(list)
    store({ "salt" => hex(@salt) }.merge(seal(@key, JSON.generate(list))))
  end

  # Keeps what the changes do not name; nil takes it away.
  def store(changes)
    box = new? ? {} : kept
    storage.setItem(PLACE, JSON.generate(box.merge(changes).compact))
  end

  def seal(key, plain)
    nonce = Random.urandom(12)
    { "nonce" => hex(nonce), "sealed" => hex(HAP::Crypto.seal(key, nonce, plain)) }
  end

  def kept
    text = storage.getItem(PLACE)
    text && JSON.parse(text.to_s)
  end

  def binary(hex)
    [hex].pack("H*")
  end

  def hex(bytes)
    bytes.unpack1("H*")
  end

  def storage
    JS.global[:localStorage]
  end
end
