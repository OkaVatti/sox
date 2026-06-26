# src/sox/udp/socket.cr
#
# A UDPSocket that automatically wraps datagrams with the SOCKS5 header.

require "socket"
require "../udp"

module Sox::UDP
  class Socket < UDPSocket
    @relay_addr : String
    @relay_port : Int32
    @control : TCPSocket

    def initialize(relay_addr : String, relay_port : Int32, control : TCPSocket)
      @relay_addr = relay_addr
      @relay_port = relay_port
      @control = control
      super()
      connect(relay_addr, relay_port)
    end

    def send(data : Bytes, target_host : String, target_port : Int32) : Nil
      io = IO::Memory.new
      io.write_bytes(0_u16, IO::ByteFormat::NetworkEndian) # RSV
      io.write_byte(0_u8)                                  # FRAG
      atyp = determine_address_type(target_host)
      io.write_byte(atyp.value)

      case atyp
      when AddressType::IPv4
        addr = Socket::IPAddress.new(target_host, 0)
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn*)
        s_addr = sockaddr.value.sin_addr.s_addr
        bytes = Bytes.new(4) do |i|
          ((s_addr >> (i * 8)) & 0xFF_u32).to_u8
        end
        io.write(bytes)
      when AddressType::Domain
        if target_host.bytesize > 255
          raise ProtocolError.new("Domain name exceeds 255 bytes")
        end
        io.write_byte(target_host.bytesize.to_u8)
        io.write(target_host.to_slice)
      when AddressType::IPv6
        addr = Socket::IPAddress.new(target_host, 0)
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn6*)
        ptr = sockaddr.as(UInt8*)
        bytes = Bytes.new(16) { |i| ptr[8 + i] }
        io.write(bytes)
      end

      io.write_bytes(target_port.to_u16, IO::ByteFormat::NetworkEndian)
      io.write(data)
      super(io.to_slice)
    end

    def receive(maxlen : Int) : {Bytes, String, Int32}
      data_str, _ = super(maxlen)
      data = data_str.to_slice
      io = IO::Memory.new(data)

      _rsv = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      _frag = io.read_byte
      atyp_byte = io.read_byte
      raise ProtocolError.new("Unexpected EOF") if atyp_byte.nil?
      atyp = AddressType.new(atyp_byte)

      target_addr = case atyp
                    when AddressType::IPv4
                      addr_bytes = Bytes.new(4)
                      io.read_fully(addr_bytes)
                      addr_bytes.map(&.to_s).join('.')
                    when AddressType::Domain
                      len = io.read_byte
                      raise ProtocolError.new("Unexpected EOF") if len.nil?
                      domain_bytes = Bytes.new(len)
                      io.read_fully(domain_bytes)
                      String.new(domain_bytes)
                    when AddressType::IPv6
                      addr_bytes = Bytes.new(16)
                      io.read_fully(addr_bytes)
                      ipv6_bytes_to_string(addr_bytes)
                    else
                      raise ProtocolError.new("Unknown address type")
                    end

      target_port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      payload = io.gets_to_end.to_slice
      {payload, target_addr, target_port.to_i32}
    end

    private def determine_address_type(addr : String) : AddressType
      begin
        ip = Socket::IPAddress.new(addr, 0)
        case ip.family
        when Socket::Family::INET  then AddressType::IPv4
        when Socket::Family::INET6 then AddressType::IPv6
        else                            AddressType::Domain
        end
      rescue
        AddressType::Domain
      end
    end

    private def ipv6_bytes_to_string(bytes : Bytes) : String
      parts = (0...8).map do |i|
        hi = bytes[i * 2]
        lo = bytes[i * 2 + 1]
        sprintf("%02x%02x", hi, lo)
      end
      parts.join(":")
    end

    def finalize
      @control.close if @control && !@control.closed?
    end
  end
end
