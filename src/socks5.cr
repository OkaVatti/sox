# src/socks5.cr
#
# SOCKS5 request and response structures.

require "./sox"

module Sox::V5
  # Helper: convert 16 bytes to an IPv6 string (colon-separated hex)
  def self.ipv6_bytes_to_string(bytes : Bytes) : String
    parts = (0...8).map do |i|
      hi = bytes[i * 2]
      lo = bytes[i * 2 + 1]
      sprintf("%02x%02x", hi, lo)
    end
    parts.join(":")
  end

  struct Request
    getter command : Command
    getter address_type : AddressType
    getter address : String
    getter port : UInt16

    def initialize(@command : Command, @address_type : AddressType, @address : String, @port : UInt16)
    end

    def to_bytes : Bytes
      io = IO::Memory.new
      io.write_byte(VERSION_5)
      io.write_byte(command.value)
      io.write_byte(0_u8) # RSV
      io.write_byte(address_type.value)

      case address_type
      when AddressType::IPv4
        io.write(ip_to_bytes(address, Socket::Family::INET))
      when AddressType::Domain
        if address.bytesize > 255
          raise ProtocolError.new("Domain name exceeds 255 bytes")
        end
        io.write_byte(address.bytesize.to_u8)
        io.write(address.to_slice)
      when AddressType::IPv6
        io.write(ip_to_bytes(address, Socket::Family::INET6))
      end

      io.write_bytes(port, IO::ByteFormat::NetworkEndian)
      io.to_slice
    end

    private def ip_to_bytes(ip : String, family : Socket::Family) : Bytes
      addr = Socket::IPAddress.new(ip, 0)

      case family
      when Socket::Family::INET
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn*)
        Bytes.new(4) do |i|
          ((sockaddr.value.sin_addr.s_addr >> (i * 8)) & 0xFF_u32).to_u8
        end
      when Socket::Family::INET6
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn6*)
        ptr = sockaddr.as(UInt8*)
        Bytes.new(16) { |i| ptr[8 + i] }
      else
        raise ProtocolError.new("Unsupported address family")
      end
    end

    # Accept an optional `version` to avoid re‑reading it (used by server)
    def self.from_io(io : IO, version : UInt8? = nil) : Request
      ver = version || io.read_byte
      raise ProtocolError.new("Invalid SOCKS version") if ver != VERSION_5

      cmd = Command.new(io.read_byte.not_nil!)
      _rsv = io.read_byte
      atyp = AddressType.new(io.read_byte.not_nil!)

      address = case atyp
                when AddressType::IPv4
                  addr_bytes = Bytes.new(4)
                  io.read_fully(addr_bytes)
                  addr_bytes.map(&.to_s).join('.')
                when AddressType::Domain
                  len = io.read_byte.not_nil!
                  domain_bytes = Bytes.new(len)
                  io.read_fully(domain_bytes)
                  String.new(domain_bytes)
                when AddressType::IPv6
                  addr_bytes = Bytes.new(16)
                  io.read_fully(addr_bytes)
                  Sox::V5.ipv6_bytes_to_string(addr_bytes)
                else
                  raise ProtocolError.new("Unsupported address type")
                end

      port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      new(cmd, atyp, address, port)
    end
  end

  struct Response
    getter reply_code : ReplyCode
    getter address_type : AddressType
    getter address : String
    getter port : UInt16

    def initialize(@reply_code : ReplyCode, @address_type : AddressType, @address : String, @port : UInt16)
    end

    def to_bytes : Bytes
      io = IO::Memory.new
      io.write_byte(VERSION_5)
      io.write_byte(reply_code.value)
      io.write_byte(0_u8) # RSV
      io.write_byte(address_type.value)

      case address_type
      when AddressType::IPv4
        io.write(ip_to_bytes(address, Socket::Family::INET))
      when AddressType::Domain
        if address.bytesize > 255
          raise ProtocolError.new("Domain name exceeds 255 bytes")
        end
        io.write_byte(address.bytesize.to_u8)
        io.write(address.to_slice)
      when AddressType::IPv6
        io.write(ip_to_bytes(address, Socket::Family::INET6))
      end

      io.write_bytes(port, IO::ByteFormat::NetworkEndian)
      io.to_slice
    end

    private def ip_to_bytes(ip : String, family : Socket::Family) : Bytes
      addr = Socket::IPAddress.new(ip, 0)

      case family
      when Socket::Family::INET
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn*)
        Bytes.new(4) do |i|
          ((sockaddr.value.sin_addr.s_addr >> (i * 8)) & 0xFF_u32).to_u8
        end
      when Socket::Family::INET6
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn6*)
        ptr = sockaddr.as(UInt8*)
        Bytes.new(16) { |i| ptr[8 + i] }
      else
        raise ProtocolError.new("Unsupported address family")
      end
    end

    def self.from_io(io : IO) : Response
      ver = io.read_byte
      raise ProtocolError.new("Invalid SOCKS version") if ver != VERSION_5

      rep = ReplyCode.new(io.read_byte.not_nil!)
      _rsv = io.read_byte
      atyp = AddressType.new(io.read_byte.not_nil!)

      address = case atyp
                when AddressType::IPv4
                  addr_bytes = Bytes.new(4)
                  io.read_fully(addr_bytes)
                  addr_bytes.map(&.to_s).join('.')
                when AddressType::Domain
                  len = io.read_byte.not_nil!
                  domain_bytes = Bytes.new(len)
                  io.read_fully(domain_bytes)
                  String.new(domain_bytes)
                when AddressType::IPv6
                  addr_bytes = Bytes.new(16)
                  io.read_fully(addr_bytes)
                  Sox::V5.ipv6_bytes_to_string(addr_bytes)
                else
                  raise ProtocolError.new("Unsupported address type")
                end

      port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      new(rep, atyp, address, port)
    end
  end
end
