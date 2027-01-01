# The values that the standards publish
class HAPCryptoTest < Picotest::Test
  def bytes(hex)
    [hex].pack("H*")
  end

  def hex(bytes)
    bytes.unpack1("H*")
  end

  # FIPS 180-4, one block
  def test_sha512
    assert_equal "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a" \
                 "2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f", hex(HAP::Crypto.sha512("abc"))
  end

  # Wycheproof hkdf_sha512_test.json, tcId 74
  def test_hkdf_sha512
    secret = bytes("ddba77f227f237c791c07ee7e1ce9d933ecad3614212cc98d4f12afc90a3b21f" \
                   "4c7c3b4c54f44ad7d1e8ce45cd36aad5cb0bbf84e90cb054a1e7dc558690c5fa")
    key = HAP::Crypto.hkdf(secret, "\0" * 64, bytes("6b478027231379b6bbed6c61732aad5636b5aab2"))
    assert_equal "1a4d9bb4aebb50780a57fe8e922dfbf5ba6018236b2196a0f96d704b063f739e", hex(key)
  end

  # The test of the reference implementation, P-H-C/phc-winner-argon2 src/test.c
  def test_argon2id
    assert_equal "9dfeb910e80bad0311fee20f9c0e2b12c17987b4cac90c2ef54d5b3021c68bfe",
                 hex(HAP::Crypto.argon2id("password", "somesalt", 256, 2))
    assert_equal "09316115d5cf24ed5a15a31a3ba326e5cf32edc24702987c02b6566f61913cf7",
                 hex(HAP::Crypto.argon2id("password", "somesalt", 65536, 2))
    assert_raise(ArgumentError) { HAP::Crypto.argon2id("password", "somesalt", 7, 2) }
  end

  # RFC 8439, 2.8.2
  def test_chacha20_poly1305
    key = bytes("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
    nonce = bytes("070000004041424344454647")
    aad = bytes("50515253c0c1c2c3c4c5c6c7")
    plain = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, " \
            "sunscreen would be it."
    sealed = HAP::Crypto.seal(key, nonce, plain, aad)
    assert_equal "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6" \
                 "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36" \
                 "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc" \
                 "3ff4def08e4b7a9de576d26586cec64b6116" \
                 "1ae10b594f09e26a7e902ecbd0600691", hex(sealed)
    assert_equal plain, HAP::Crypto.open(key, nonce, sealed, aad)

    sealed.setbyte(0, sealed.getbyte(0) ^ 1)
    assert_nil HAP::Crypto.open(key, nonce, sealed, aad)
    assert_nil HAP::Crypto.open(key, nonce, "short", aad)
  end

  # RFC 7748, 6.1
  def test_x25519
    alice = bytes("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
    bob = bytes("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
    assert_equal "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a",
                 hex(HAP::Crypto.x25519_public_key(alice))
    assert_equal "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742", hex(HAP::Crypto.x25519(alice, bob))
  end

  # RFC 8032, 7.1, TEST 2
  def test_ed25519
    seed = bytes("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb")
    key = HAP::Crypto.ed25519_public_key(seed)
    signature = HAP::Crypto.ed25519_sign(seed, "r")
    assert_equal "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", hex(key)
    assert_equal "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da" \
                 "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00", hex(signature)
    assert_true HAP::Crypto.ed25519_verify(key, signature, "r")
    assert_false HAP::Crypto.ed25519_verify(key, signature, "s")
  end

  def test_a_key_of_a_wrong_size_is_refused
    assert_raise(ArgumentError) { HAP::Crypto.seal("short", "nonce", "plain") }
    assert_raise(ArgumentError) { HAP::Crypto.x25519("short", "short") }
    assert_raise(ArgumentError) { HAP::Crypto.ed25519_sign("short", "message") }
  end
end
