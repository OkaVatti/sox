# src/request.cr
#
# Client‑side request executor for both SOCKS4 and SOCKS5.

require "socket"
require "./sox"
require "./socks4"
require "./socks5"

module Sox
  class Request
    getter socket : TCPSocket?
    getter response : V5::Response | V4::Response | Nil
    getter version : UInt8

    def initialize(@version : UInt8 = VERSION_5,
                   @address : String? = nil,
                   @port : UInt16? = nil,
                   @command : Command = Command::Connect,
                   @username : String? = nil,
                   @password : String? = nil,
                   @user_id : String = "")
    end

    def execute(proxy_host : String, proxy_port : Int32) : V5::Response | V4::Response
      sock = TCPSocket.new(proxy_host, proxy_port)
      @socket = sock
      begin
        if @version == VERSION_4
          negotiate_v4
        else
          negotiate_v5
        end
      ensure
        # For CONNECT, keep socket open; for others, caller manages.
      end
    end

    private def negotiate_v4
      io = @socket.not_nil!
      req = V4::Request.new(@command, @address.not_nil!, @port.not_nil!, @user_id || "")
      io.write(req.to_bytes)
      resp = V4::Response.from_io(io)
      @response = resp
      unless resp.reply_code == V4ReplyCode::Granted
        raise Error.new("SOCKS4 request failed: #{resp.reply_code}")
      end
      resp
    end

    private def negotiate_v5
      io = @socket.not_nil!
      methods = [AuthMethod::NoAuthentication]
      methods << AuthMethod::UsernamePassword if @username && @password

      io.write_byte(VERSION_5)
      io.write_byte(methods.size.to_u8)
      methods.each { |m| io.write_byte(m.value) }

      ver = io.read_byte
      raise ProtocolError.new("Invalid SOCKS version") if ver != VERSION_5
      chosen = AuthMethod.new(io.read_byte.not_nil!)

      case chosen
      when .no_authentication?
        # ok
      when .username_password?
        raise AuthError.new("Username/password required") unless @username && @password
        io.write_byte(0x01_u8)
        io.write_byte(@username.not_nil!.bytesize.to_u8)
        io.write(@username.not_nil!.to_slice)
        io.write_byte(@password.not_nil!.bytesize.to_u8)
        io.write(@password.not_nil!.to_slice)
        sub_ver = io.read_byte
        status = io.read_byte
        if status != 0_u8
          raise AuthError.new("Username/password authentication failed")
        end
      else
        raise AuthError.new("No acceptable authentication method")
      end

      req = V5::Request.new(@command, determine_address_type, @address.not_nil!, @port.not_nil!)
      io.write(req.to_bytes)
      resp = V5::Response.from_io(io)
      @response = resp
      unless resp.reply_code.succeeded?
        raise Error.new("SOCKS5 request failed: #{resp.reply_code}")
      end
      resp
    end

    private def determine_address_type : AddressType
      begin
        addr = Socket::IPAddress.new(@address.not_nil!, 0)
        case addr.family
        when Socket::Family::INET  then AddressType::IPv4
        when Socket::Family::INET6 then AddressType::IPv6
        else                            AddressType::Domain
        end
      rescue
        AddressType::Domain
      end
    end
  end
end
