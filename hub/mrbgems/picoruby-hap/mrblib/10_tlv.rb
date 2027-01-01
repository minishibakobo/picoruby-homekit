# The controller side of the HomeKit Accessory Protocol.
#
# It opens no socket. It talks through a transport, any object with two methods:
#   write(bytes)  sends the bytes
#   read          waits for more bytes and returns them, or nil when the connection is closed
module HAP
  class Error < StandardError; end

  # What the pairing messages are written in: type, length and value
  module TLV
    TYPES = {
      method: 0, identifier: 1, salt: 2, public_key: 3, proof: 4, encrypted: 5, state: 6, error: 7, signature: 10
    }

    def self.encode(items)
      bytes = ""
      items.each do |name, value|
        value = value.chr if value.is_a?(Integer)
        at = 0
        loop do
          piece = value.byteslice(at, 255)
          bytes << [TYPES.fetch(name), piece.bytesize].pack("CC") << piece
          at += 255
          break unless at < value.bytesize
        end
      end
      bytes
    end

    # A value longer than 255 bytes comes in pieces of the same type.
    def self.decode(bytes)
      items = {}
      last = nil
      at = 0
      while at + 1 < bytes.bytesize
        type = bytes.getbyte(at)
        size = bytes.getbyte(at + 1)
        value = bytes.byteslice(at + 2, size)
        raise Error, "a pairing message is cut short" if value.nil? || value.bytesize < size
        name = TYPES.key(type)
        last == type ? items[name] << value : items[name] = value
        last = size == 255 ? type : nil
        at += 2 + size
      end
      items
    end
  end
end
