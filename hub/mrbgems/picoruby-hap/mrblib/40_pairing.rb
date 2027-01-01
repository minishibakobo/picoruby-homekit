module HAP
  # What both sides keep after the setup code was proved once: our long-term key, and who the accessory is.
  class Pairing
    # Pairs with the accessory on the other end of a new connection.
    def self.setup(connection, code)
      srp = SRP.new(code)
      m2 = exchange(connection, "/pair-setup", state: 1, method: 0)
      srp.answer(m2.fetch(:salt), m2.fetch(:public_key))
      m4 = exchange(connection, "/pair-setup", state: 3, public_key: srp.public_key, proof: srp.proof)
      raise Error, "the accessory does not know the code" unless srp.proves?(m4.fetch(:proof))

      id = uuid
      seed = Random.urandom(32)
      key = Crypto.hkdf(srp.session_key, "Pair-Setup-Encrypt-Salt", "Pair-Setup-Encrypt-Info")
      public_key = Crypto.ed25519_public_key(seed)
      signed = Crypto.hkdf(srp.session_key, "Pair-Setup-Controller-Sign-Salt", "Pair-Setup-Controller-Sign-Info")
      signature = Crypto.ed25519_sign(seed, signed + id + public_key)
      mine = TLV.encode(identifier: id, public_key: public_key, signature: signature)
      m6 = exchange(connection, "/pair-setup", state: 5, encrypted: Crypto.seal(key, "PS-Msg05", mine))

      theirs = decrypt(key, "PS-Msg06", m6)
      signed = Crypto.hkdf(srp.session_key, "Pair-Setup-Accessory-Sign-Salt", "Pair-Setup-Accessory-Sign-Info")
      signed += theirs.fetch(:identifier) + theirs.fetch(:public_key)
      unless Crypto.ed25519_verify(theirs.fetch(:public_key), theirs.fetch(:signature), signed)
        raise Error, "bad signature of the accessory"
      end
      new(id, seed, theirs.fetch(:identifier), theirs.fetch(:public_key))
    end

    # From what to_h gave
    def self.load(hash)
      new(hash["id"], [hash["seed"]].pack("H*"), hash["accessory_id"], [hash["accessory_key"]].pack("H*"))
    end

    def self.exchange(connection, path, items)
      status, body = connection.request("POST", path, TLV.encode(items), "application/pairing+tlv8")
      raise Error, "POST #{path}: #{status}" unless status == 200
      answer = TLV.decode(body)
      return answer unless answer[:error]
      code = answer[:error].getbyte(0)
      raise Error, "#{path} M#{items[:state] + 1}: error #{code}#{ERRORS[code]}"
    end

    ERRORS = { 2 => " (the code or the pairing is wrong)", 3 => " (wait before the next try)",
               5 => " (too many tries; restart the accessory)", 6 => " (it is paired with another controller)",
               7 => " (it is busy)" }

    def self.decrypt(key, nonce, answer)
      plain = Crypto.open(key, nonce, answer.fetch(:encrypted))
      raise Error, "a pairing message of the accessory is not authentic" unless plain
      TLV.decode(plain)
    end

    def self.uuid
      hex = Random.urandom(16).unpack1("H*").upcase
      [hex[0, 8], hex[8, 4], "4" + hex[13, 3], "8" + hex[17, 3], hex[20, 12]].join("-")
    end

    attr_reader :id, :accessory_id

    def initialize(id, seed, accessory_id, accessory_key)
      @id = id
      @seed = seed
      @accessory_id = accessory_id
      @accessory_key = accessory_key
    end

    # Strings only, so that it can be kept as JSON. It holds the secret key.
    def to_h
      { "id" => @id, "seed" => @seed.unpack1("H*"),
        "accessory_id" => @accessory_id, "accessory_key" => @accessory_key.unpack1("H*") }
    end

    # The secret key must not reach a log.
    def inspect
      "#<HAP::Pairing #{@accessory_id}>"
    end

    # Proves to each other who we are on a new connection, and encrypts it from then on.
    def verify(connection)
      secret = Random.urandom(32)
      public_key = Crypto.x25519_public_key(secret)
      m2 = Pairing.exchange(connection, "/pair-verify", state: 1, public_key: public_key)
      their_key = m2.fetch(:public_key)
      shared = Crypto.x25519(secret, their_key)
      key = Crypto.hkdf(shared, "Pair-Verify-Encrypt-Salt", "Pair-Verify-Encrypt-Info")
      theirs = Pairing.decrypt(key, "PV-Msg02", m2)
      raise Error, "another accessory answers" unless theirs.fetch(:identifier) == @accessory_id
      signed = their_key + @accessory_id + public_key
      unless Crypto.ed25519_verify(@accessory_key, theirs.fetch(:signature), signed)
        raise Error, "bad signature of the accessory"
      end

      signature = Crypto.ed25519_sign(@seed, public_key + @id + their_key)
      proof = Crypto.seal(key, "PV-Msg03", TLV.encode(identifier: @id, signature: signature))
      Pairing.exchange(connection, "/pair-verify", state: 3, encrypted: proof)
      connection.encrypt(Crypto.hkdf(shared, "Control-Salt", "Control-Read-Encryption-Key"),
                         Crypto.hkdf(shared, "Control-Salt", "Control-Write-Encryption-Key"))
    end

    # Makes the accessory forget us, on a verified connection.
    def remove(connection)
      Pairing.exchange(connection, "/pairings", state: 1, method: 4, identifier: @id)
    end
  end
end
