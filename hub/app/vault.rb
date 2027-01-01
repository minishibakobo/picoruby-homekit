# What the hub remembers between visits: the accessories and their keys, sealed with a key from the passphrase.
# The passphrase and that key are never stored.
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
    @salt = [kept["salt"]].pack("H*")
    @key = key(passphrase)
    list
  end

  # [{ "address" =>, "pairing" => }, ...]
  def list
    box = kept
    raise Refused, "the keys were removed in another tab; reload the page" unless box.is_a?(Hash)
    plain = HAP::Crypto.open(@key, [box["nonce"]].pack("H*"), [box["sealed"]].pack("H*"))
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

  def write(list)
    nonce = Random.urandom(12)
    sealed = HAP::Crypto.seal(@key, nonce, JSON.generate(list))
    storage.setItem(PLACE, JSON.generate("salt" => hex(@salt), "nonce" => hex(nonce), "sealed" => hex(sealed)))
  end

  def kept
    text = storage.getItem(PLACE)
    text && JSON.parse(text.to_s)
  end

  def hex(bytes)
    bytes.unpack1("H*")
  end

  def storage
    JS.global[:localStorage]
  end
end
