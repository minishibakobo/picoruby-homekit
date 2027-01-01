# picoruby-hap

The controller side of the HomeKit Accessory Protocol (HAP) for PicoRuby on the mruby VM: pairing, the encrypted
session, and switches. It is tested on Linux and in a browser, and untested on a board.

It opens no socket. You give it a transport, any object with two methods:

- `write(bytes)` sends the bytes.
- `read` waits for more bytes and returns them, or nil when the connection is closed.

```ruby
require "hap"
require "socket"

class TCPTransport
  def initialize(host, port)
    @socket = TCPSocket.new(host, port)
  end

  def write(bytes)
    @socket.write(bytes)
  end

  def read
    @socket.readpartial(4096)
  rescue EOFError
    nil
  end
end

# Once. Keep pairing.to_h in a safe place: it holds the secret key. HAP::Pairing.load takes it back.
pairing = HAP::Pairing.setup(HAP::Connection.new(TCPTransport.new("192.168.1.20", 80)), "111-22-333")

connection = HAP::Connection.new(TCPTransport.new("192.168.1.20", 80))
pairing.verify(connection)
accessory = HAP::Accessory.new(connection)
lamp = accessory.switches.first
accessory.subscribe(lamp[:aid], lamp[:iid])
accessory.write(lamp[:aid], lamp[:iid], true)
```

When bytes come while no request waits, give them to `connection.receive`. `accessory.changes` then returns what
changed, as `[aid, iid, on]`.

## Cryptography

- Ed25519, X25519, ChaCha20-Poly1305, SHA-512, HKDF and Argon2id come from [Monocypher](https://monocypher.org) 4.0.3,
  unchanged, in [`lib/monocypher`](lib/monocypher). Its license is BSD-2-Clause or CC0-1.0, at your choice.
- HAP itself does not use Argon2id. It makes a key from a passphrase, with which a program can seal `pairing.to_h`, as
  the hub's [`vault.rb`](../../app/vault.rb) does.
- SRP, which proves the setup code, is in Ruby on the Integers of mruby-bigint. Their time depends on the numbers, so
  somebody who can measure it precisely might learn something about the setup code.

[`test`](test) checks each with published values: FIPS 180-4, RFC 7748, RFC 8032, RFC 8439, Wycheproof, the
reference implementation of Argon2, and the HAP specification.

## License

MIT, except `lib/monocypher`.
