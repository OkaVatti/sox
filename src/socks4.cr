# src/socks4.cr
#
# SOCKS4 (and 4a) request and response structures.

require "./sox"

module Sox::V4
  # Helper: convert IPv4 string to 4 binary bytes
  def self.ipv4_to_bytes(ip : String) : Bytes
    parts = ip.split('.').map(&.to_u8)
    Bytes.new(4) { |i| parts[i] }
  rescue
    raise ProtocolError.new("Invalid IPv4 address: #{ip}")
  end

  # SOCKS4 request (client → server)
  struct Request
    getter command : Command
    getter address : String
    getter port : UInt16
    getter user_id : String

    def initialize(@command : Command, @address : String, @port : UInt16, @user_id : String = "")
    end

    def to_bytes : Bytes
      io = IO::Memory.new
      io.write_byte(VERSION_4)
      io.write_byte(command.value)
      io.write_bytes(port, IO::ByteFormat::NetworkEndian)

      if address =~ /^\d+\.\d+\.\d+\.\d+$/
        io.write(V4.ipv4_to_bytes(address))
      else
        # SOCKS4a: placeholder IP 0.0.0.1
        io.write(Bytes[0, 0, 0, 1])
      end

      io.write(user_id.to_slice)
      io.write_byte(0_u8)

      if address !~ /^\d+\.\d+\.\d+\.\d+$/
        io.write(address.to_slice)
        io.write_byte(0_u8)
      end

      io.to_slice
    end

    # Accept an optional `version` to avoid re‑reading it (used by server)
    def self.from_io(io : IO, version : UInt8? = nil) : Request
      ver = version || io.read_byte
      raise ProtocolError.new("Invalid SOCKS version") if ver != VERSION_4

      cmd = Command.new(io.read_byte.not_nil!)
      port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      ip_bytes = Bytes.new(4)
      io.read_fully(ip_bytes)

      # Read user_id (always present)
      user_id = String.build do |str|
        loop do
          ch = io.read_byte
          break if ch.nil? || ch == 0_u8
          str << ch.chr
        end
      end

      # Check if SOCKS4a (IP 0.0.0.1)
      if ip_bytes == Bytes[0, 0, 0, 1]
        # Read domain name
        domain = String.build do |str|
          loop do
            ch = io.read_byte
            break if ch.nil? || ch == 0_u8
            str << ch.chr
          end
        end
        address = domain
      else
        address = ip_bytes.map(&.to_s).join('.')
      end

      new(cmd, address, port, user_id)
    end
  end

  # SOCKS4 response (server → client)
  struct Response
    getter reply_code : V4ReplyCode
    getter address : String
    getter port : UInt16

    def initialize(@reply_code : V4ReplyCode, @address : String, @port : UInt16)
    end

    def to_bytes : Bytes
      io = IO::Memory.new
      io.write_byte(0_u8)
      io.write_byte(reply_code.value)
      io.write_bytes(port, IO::ByteFormat::NetworkEndian)
      io.write(V4.ipv4_to_bytes(address))
      io.to_slice
    end

    def self.from_io(io : IO) : Response
      ver = io.read_byte
      raise ProtocolError.new("Invalid SOCKS version") if ver != 0_u8
      rep = V4ReplyCode.new(io.read_byte.not_nil!)
      port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      ip_bytes = Bytes.new(4)
      io.read_fully(ip_bytes)
      address = ip_bytes.map(&.to_s).join('.')
      new(rep, address, port)
    end
  end
end
