# src/sox/udp.cr
#
# Complete SOCKS5 UDP relay with bidirectional forwarding and header wrapping.

require "socket"
require "../sox"
require "../socks5"

module Sox::UDP
  MAX_UDP_SIZE = 65535

  class Relay
    @control : TCPSocket
    @udp : UDPSocket
    @target_host : String
    @target_port : UInt16
    @pending : Hash({String, UInt16}, {String, Int32}) = {} of {String, UInt16} => {String, Int32}

    def initialize(@control, @udp, @target_host, @target_port)
    end

    def run
      spawn handle_traffic
      # Wait for control connection to close
      begin
        @control.read_byte
      rescue
        # control closed
      end
      @udp.close
    end

    private def handle_traffic
      loop do
        begin
          data_str, sender_addr = @udp.receive(MAX_UDP_SIZE)
          break if data_str.empty?
          data = data_str.to_slice
          sender_ip = sender_addr.as(Socket::IPAddress)
          sender_addr_str = sender_ip.address
          sender_port = sender_ip.port

          # Detect client datagram by checking first two bytes (RSV = 0x0000)
          if data.size >= 4 && data[0] == 0_u8 && data[1] == 0_u8
            handle_client_datagram(data, sender_addr_str, sender_port)
          else
            handle_target_reply(data, sender_addr_str, sender_port)
          end
        rescue
          break
        end
      end
    end

    private def handle_client_datagram(data : Bytes, client_addr : String, client_port : Int32)
      io = IO::Memory.new(data)
      _rsv = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      frag = io.read_byte
      return unless frag == 0_u8

      atyp_byte = io.read_byte
      return if atyp_byte.nil?
      atyp = AddressType.new(atyp_byte)

      address = case atyp
                when AddressType::IPv4
                  addr_bytes = Bytes.new(4)
                  io.read_fully(addr_bytes)
                  addr_bytes.map(&.to_s).join('.')
                when AddressType::Domain
                  len = io.read_byte
                  return if len.nil?
                  domain_bytes = Bytes.new(len)
                  io.read_fully(domain_bytes)
                  String.new(domain_bytes)
                when AddressType::IPv6
                  addr_bytes = Bytes.new(16)
                  io.read_fully(addr_bytes)
                  ipv6_bytes_to_string(addr_bytes)
                else
                  return
                end

      port = io.read_bytes(UInt16, IO::ByteFormat::NetworkEndian)
      payload = io.gets_to_end.to_slice

      target_addr = Socket::IPAddress.new(address, port)
      @udp.send(payload, target_addr)

      @pending[{address, port}] = {client_addr, client_port}
    end

    private def handle_target_reply(data : Bytes, target_addr : String, target_port : Int32)
      key = {target_addr, target_port.to_u16}
      mapping = @pending[key]?
      return unless mapping

      client_addr, client_port = mapping

      atyp = begin
        ip = Socket::IPAddress.new(client_addr, 0)
        case ip.family
        when Socket::Family::INET  then AddressType::IPv4
        when Socket::Family::INET6 then AddressType::IPv6
        else                            AddressType::Domain
        end
      rescue
        AddressType::Domain
      end

      io = IO::Memory.new
      io.write_bytes(0_u16, IO::ByteFormat::NetworkEndian)
      io.write_byte(0_u8)
      io.write_byte(atyp.value)

      case atyp
      when AddressType::IPv4
        io.write(ip_to_bytes(client_addr, Socket::Family::INET))
      when AddressType::Domain
        io.write_byte(client_addr.bytesize.to_u8)
        io.write(client_addr.to_slice)
      when AddressType::IPv6
        io.write(ip_to_bytes(client_addr, Socket::Family::INET6))
      end

      io.write_bytes(client_port.to_u16, IO::ByteFormat::NetworkEndian)
      io.write(data)

      dest_addr = Socket::IPAddress.new(client_addr, client_port)
      @udp.send(io.to_slice, dest_addr)
    end

    private def ip_to_bytes(ip : String, family : Socket::Family) : Bytes
      case family
      when Socket::Family::INET
        parts = ip.split('.').map(&.to_u8)
        Bytes.new(4) { |i| parts[i] }
      when Socket::Family::INET6
        addr = Socket::IPAddress.new(ip, 0)
        sockaddr = addr.to_unsafe.as(LibC::SockaddrIn6*)
        ptr = sockaddr.as(UInt8*)
        Bytes.new(16) { |i| ptr[8 + i] }
      else
        raise ProtocolError.new("Unsupported address family")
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
  end
end
