require "json"
require "openssl"
require "socket"

module HAP
  class Error < StandardError; end

  module TLV
    TYPES = { method: 0, identifier: 1, salt: 2, public_key: 3, proof: 4, encrypted: 5, state: 6, error: 7, signature: 10 }.freeze

    module_function

    def encode(items)
      items.flat_map { |name, value|
        bytes = value.is_a?(Integer) ? [value].pack("C") : value.b
        pieces = bytes.empty? ? [""] : bytes.scan(/.{1,255}/mn)
        pieces.map { |piece| [TYPES.fetch(name), piece.bytesize].pack("CC") + piece }
      }.join
    end

    def decode(bytes)
      items = {}
      last = nil
      until bytes.empty?
        type, size = bytes.unpack("CC")
        value = bytes.byteslice(2, size)
        last == type ? items[TYPES.key(type)] << value : items[TYPES.key(type)] = +value
        last = size == 255 ? type : nil
        bytes = bytes.byteslice(2 + size..)
      end
      items
    end
  end

  module Crypto
    module_function

    def sha512(*parts) = OpenSSL::Digest::SHA512.digest(parts.join)

    def hkdf(secret, salt, info)
      OpenSSL::KDF.hkdf(secret, salt: salt, info: info, length: 32, hash: "SHA512")
    end

    def seal(key, nonce, plain, aad = "")
      cipher = OpenSSL::Cipher.new("chacha20-poly1305").encrypt
      cipher.key = key
      cipher.iv = nonce.rjust(12, "\0")
      cipher.auth_data = aad
      cipher.update(plain) + cipher.final + cipher.auth_tag
    end

    def open(key, nonce, sealed, aad = "")
      cipher = OpenSSL::Cipher.new("chacha20-poly1305").decrypt
      cipher.key = key
      cipher.iv = nonce.rjust(12, "\0")
      cipher.auth_data = aad
      cipher.auth_tag = sealed.byteslice(-16, 16)
      cipher.update(sealed.byteslice(0, sealed.bytesize - 16)) + cipher.final
    end
  end

  class SRP
    N = Integer(<<~HEX.delete("\n "), 16)
      FFFFFFFF FFFFFFFF C90FDAA2 2168C234 C4C6628B 80DC1CD1 29024E08 8A67CC74
      020BBEA6 3B139B22 514A0879 8E3404DD EF9519B3 CD3A431B 302B0A6D F25F1437
      4FE1356D 6D51C245 E485B576 625E7EC6 F44C42E9 A637ED6B 0BFF5CB6 F406B7ED
      EE386BFB 5A899FA5 AE9F2411 7C4B1FE6 49286651 ECE45B3D C2007CB8 A163BF05
      98DA4836 1C55D39A 69163FA8 FD24CF5F 83655D23 DCA3AD96 1C62F356 208552BB
      9ED52907 7096966D 670C354E 4ABC9804 F1746C08 CA18217C 32905E46 2E36CE3B
      E39E772C 180E8603 9B2783A2 EC07A28F B5C55DF0 6F4C52C9 DE2BCBF6 95581718
      3995497C EA956AE5 15D22618 98FA0510 15728E5A 8AAAC42D AD33170D 04507A33
      A85521AB DF1CBA64 ECFB8504 58DBEF0A 8AEA7157 5D060C7D B3970F85 A6E1E4C7
      ABF5AE8C DB0933D7 1E8C94E0 4A25619D CEE3D226 1AD2EE6B F12FFA06 D98A0864
      D8760273 3EC86A64 521F2B18 177B200C BBE11757 7A615D6C 770988C0 BAD946E2
      08E24FA0 74E5AB31 43DB5BFC E0FD108E 4B82D120 A93AD2CA FFFFFFFF FFFFFFFF
    HEX
    G = 5
    SIZE = 384
    USER = "Pair-Setup"

    attr_reader :public_key, :session_key, :proof

    def initialize(code)
      @code = code
      @a = OpenSSL::BN.rand(256).to_i
      @public_key = bytes(G.pow(@a, N))
    end

    def answer(salt, their_key)
      b = integer(their_key)
      k = integer(Crypto.sha512(bytes(N), bytes(G)))
      u = integer(Crypto.sha512(@public_key, bytes(b)))
      x = integer(Crypto.sha512(salt, Crypto.sha512("#{USER}:#{@code}")))
      secret = ((b - k * G.pow(x, N)) % N).pow(@a + u * x, N)
      @session_key = Crypto.sha512(bytes(secret).b.sub(/\A\0+/n, ""))
      group = integer(Crypto.sha512(bytes(N))) ^ integer(Crypto.sha512([G].pack("C")))
      @proof = Crypto.sha512(bytes(group, 64), Crypto.sha512(USER), salt, @public_key, their_key, @session_key)
    end

    def proves?(their_proof) = their_proof == Crypto.sha512(@public_key, @proof, @session_key)

    private

    def integer(string) = string.unpack1("H*").to_i(16)

    def bytes(number, size = SIZE) = [number.to_s(16).rjust(size * 2, "0")].pack("H*")
  end

  class Connection
    FRAME = 1024

    def initialize(host, port)
      @socket = TCPSocket.new(host, port)
      @socket.timeout = 30
      @received = +"".b
    end

    def close = @socket.close

    def encrypt(read_key, write_key)
      @read_key, @write_key = read_key, write_key
      @reads = @writes = 0
    end

    def request(method, path, body = nil, type: "application/hap+json")
      head = +"#{method} #{path} HTTP/1.1\r\nHost: accessory\r\n"
      head << "Content-Type: #{type}\r\nContent-Length: #{body.bytesize}\r\n" if body
      write("#{head}\r\n".b + body.to_s.b)
      response
    end

    private

    def write(bytes)
      return @socket.write(bytes) unless @write_key
      bytes.scan(/.{1,#{FRAME}}/mn) do |piece|
        size = [piece.bytesize].pack("v")
        @socket.write(size + Crypto.seal(@write_key, [@writes].pack("Q<"), piece, size))
        @writes += 1
      end
    end

    def more
      return @received << @socket.readpartial(4096) unless @read_key
      size = @socket.read(2) or raise Error, "the accessory closed the session"
      @received << Crypto.open(@read_key, [@reads].pack("Q<"), @socket.read(size.unpack1("v") + 16), size)
      @reads += 1
    end

    def take_until(mark)
      more until (at = @received.index(mark))
      @received.slice!(0, at + mark.bytesize).delete_suffix(mark)
    end

    def take(size)
      more while @received.bytesize < size
      @received.slice!(0, size)
    end

    def response
      status, *fields = take_until("\r\n\r\n").split("\r\n")
      headers = fields.to_h { |field| name, value = field.split(": ", 2); [name.downcase, value] }
      body = headers["transfer-encoding"] == "chunked" ? chunks : take(headers["content-length"].to_i)
      [Integer(status.split[1]), body]
    end

    def chunks
      body = +"".b
      until (size = take_until("\r\n").hex).zero?
        body << take(size)
        take(2)
      end
      take(2)
      body
    end
  end

  class Controller
    ON = /\A(?:00000025-0000-1000-8000-0026BB765291|25)\z/i

    def initialize(host, port, id: "11111111-2222-3333-4444-555555555555", key: OpenSSL::PKey.generate_key("ED25519"))
      @host, @port, @id, @key = host, port, id, key
    end

    def reach(host, port)
      @host, @port = host, port
    end

    def keep = Marshal.dump([@id, @key.raw_private_key, @accessory_id, @accessory.raw_public_key])

    def restore(bytes)
      @id, mine, @accessory_id, theirs = Marshal.load(bytes)
      @key = OpenSSL::PKey.new_raw_private_key("ED25519", mine)
      @accessory = OpenSSL::PKey.new_raw_public_key("ED25519", theirs)
    end

    def pair(code)
      with_connection do |connection|
        srp = SRP.new(code)
        m2 = exchange(connection, "/pair-setup", state: 1, method: 0)
        srp.answer(m2.fetch(:salt), m2.fetch(:public_key))
        m4 = exchange(connection, "/pair-setup", state: 3, public_key: srp.public_key, proof: srp.proof)
        raise Error, "the accessory does not know the code" unless srp.proves?(m4.fetch(:proof))

        key = Crypto.hkdf(srp.session_key, "Pair-Setup-Encrypt-Salt", "Pair-Setup-Encrypt-Info")
        signed = Crypto.hkdf(srp.session_key, "Pair-Setup-Controller-Sign-Salt", "Pair-Setup-Controller-Sign-Info") +
                 @id + @key.raw_public_key
        mine = TLV.encode(identifier: @id, public_key: @key.raw_public_key, signature: @key.sign(nil, signed))
        m6 = exchange(connection, "/pair-setup", state: 5, encrypted: Crypto.seal(key, "PS-Msg05", mine))
        theirs = TLV.decode(Crypto.open(key, "PS-Msg06", m6.fetch(:encrypted)))
        signed = Crypto.hkdf(srp.session_key, "Pair-Setup-Accessory-Sign-Salt", "Pair-Setup-Accessory-Sign-Info") +
                 theirs.fetch(:identifier) + theirs.fetch(:public_key)
        accessory = OpenSSL::PKey.new_raw_public_key("ED25519", theirs.fetch(:public_key))
        raise Error, "bad signature of the accessory" unless accessory.verify(nil, theirs.fetch(:signature), signed)
        @accessory_id, @accessory = theirs.fetch(:identifier), accessory
      end
    end

    def connect
      connection = Connection.new(@host, @port)
      mine = OpenSSL::PKey.generate_key("X25519")
      m2 = exchange(connection, "/pair-verify", state: 1, public_key: mine.raw_public_key)
      their_key = m2.fetch(:public_key)
      secret = mine.derive(OpenSSL::PKey.new_raw_public_key("X25519", their_key))
      key = Crypto.hkdf(secret, "Pair-Verify-Encrypt-Salt", "Pair-Verify-Encrypt-Info")
      theirs = TLV.decode(Crypto.open(key, "PV-Msg02", m2.fetch(:encrypted)))
      signed = their_key + theirs.fetch(:identifier) + mine.raw_public_key
      raise Error, "another accessory answers" unless theirs.fetch(:identifier) == @accessory_id
      raise Error, "bad signature of the accessory" unless @accessory.verify(nil, theirs.fetch(:signature), signed)

      signature = @key.sign(nil, mine.raw_public_key + @id + their_key)
      proof = Crypto.seal(key, "PV-Msg03", TLV.encode(identifier: @id, signature: signature))
      exchange(connection, "/pair-verify", state: 3, encrypted: proof)
      connection.encrypt(Crypto.hkdf(secret, "Control-Salt", "Control-Read-Encryption-Key"),
                         Crypto.hkdf(secret, "Control-Salt", "Control-Write-Encryption-Key"))
      @connection = connection
    end

    def unpair
      exchange(@connection, "/pairings", state: 1, method: 4, identifier: @id)
      close
    end

    def close = @connection.close

    def accessories
      status, body = @connection.request("GET", "/accessories")
      raise Error, "GET /accessories: #{status}" unless status == 200
      JSON.parse(body).fetch("accessories")
    end

    def switch
      accessories.each do |accessory|
        accessory["services"].each do |service|
          found = service["characteristics"].find { |c| ON.match?(c["type"]) } or next
          return [accessory["aid"], found["iid"]]
        end
      end
      raise Error, "no switch"
    end

    def write(aid, iid, value)
      body = JSON.generate(characteristics: [{ aid: aid, iid: iid, value: value }])
      status, answer = @connection.request("PUT", "/characteristics", body)
      raise Error, "PUT /characteristics: #{status} #{answer}" unless status == 204
    end

    def read(aid, iid)
      status, answer = @connection.request("GET", "/characteristics?id=#{aid}.#{iid}")
      raise Error, "GET /characteristics: #{status} #{answer}" unless status == 200
      JSON.parse(answer)["characteristics"][0]["value"]
    end

    private

    def with_connection
      connection = Connection.new(@host, @port)
      yield connection
    ensure
      connection&.close
    end

    def exchange(connection, path, items)
      status, body = connection.request("POST", path, TLV.encode(items), type: "application/pairing+tlv8")
      raise Error, "POST #{path}: #{status}" unless status == 200
      answer = TLV.decode(body)
      raise Error, "#{path} M#{items[:state] + 1}: error #{answer[:error].unpack1("C")}" if answer[:error]
      answer
    end
  end
end
