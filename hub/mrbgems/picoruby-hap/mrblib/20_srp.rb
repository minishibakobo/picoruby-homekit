module HAP
  # SRP-6a with the 3072-bit group of RFC 5054 and SHA-512: both sides prove that they know the setup code.
  class SRP
    N = (
      "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74" \
      "020BBEA63B139B22514A08798E3404DDEF9519B3CD3A431B302B0A6DF25F1437" \
      "4FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED" \
      "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF05" \
      "98DA48361C55D39A69163FA8FD24CF5F83655D23DCA3AD961C62F356208552BB" \
      "9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B" \
      "E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF695581718" \
      "3995497CEA956AE515D2261898FA051015728E5A8AAAC42DAD33170D04507A33" \
      "A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7" \
      "ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864" \
      "D87602733EC86A64521F2B18177B200CBBE117577A615D6C770988C0BAD946E2" \
      "08E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF"
    ).to_i(16)
    G = 5
    SIZE = 384

    attr_reader :public_key, :session_key, :proof

    # The secret is random; only a test gives one.
    def initialize(code, user: "Pair-Setup", secret: Random.urandom(32))
      @user = user
      @code = code
      @a = integer(secret)
      @public_key = bytes(G.pow(@a, N))
    end

    def answer(salt, their_key)
      b = integer(their_key)
      u = integer(Crypto.sha512(@public_key + bytes(b)))
      raise Error, "the accessory sent a bad key" if b % N == 0 || u == 0
      k = integer(Crypto.sha512(bytes(N) + bytes(G)))
      x = integer(Crypto.sha512(salt + Crypto.sha512("#{@user}:#{@code}")))
      secret = bytes(((b - k * G.pow(x, N)) % N).pow(@a + u * x, N))
      zeros = 0
      zeros += 1 while secret.getbyte(zeros) == 0
      @session_key = Crypto.sha512(secret.byteslice(zeros, SIZE))
      group = integer(Crypto.sha512(bytes(N))) ^ integer(Crypto.sha512(G.chr))
      @proof = Crypto.sha512(bytes(group, 64) + Crypto.sha512(@user) + salt + @public_key + their_key + @session_key)
    end

    def proves?(their_proof)
      their_proof == Crypto.sha512(@public_key + @proof + @session_key)
    end

    private

    def integer(string)
      string.unpack1("H*").to_i(16)
    end

    def bytes(number, size = SIZE)
      [number.to_s(16).rjust(size * 2, "0")].pack("H*")
    end
  end
end
