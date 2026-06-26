# src/sox/server.cr
#
# SOCKS4 and SOCKS5 server with all commands.

require "socket"
require "../sox"
require "../socks4"
require "../socks5"
require "./udp"

module Sox
  class Server
    getter port : Int32
    getter? running : Bool = false

    @host : String
    @auth_handler : (AuthMethod, String?, String? -> Bool)?
    @v4_auth_handler : (String, String -> Bool)?
    @server : TCPServer?
    @fiber : Fiber?

    def initialize(@host = "0.0.0.0", @port = 1080,
                   @auth_handler = nil, @v4_auth_handler = nil)
    end

    def start
      return if running?
      server = TCPServer.new(@host, @port)
      @server = server
      @port = server.local_address.port
      puts "SOCKS server listening on #{@host}:#{@port}"
      @running = true

      @fiber = spawn do
        loop do
          begin
            client = server.accept
            client.read_timeout = 2.seconds
            client.write_timeout = 2.seconds
            spawn handle_client(client)
          rescue IO::Error
            break
          end
        end
      ensure
        @running = false
        server.close if server && !server.closed?
      end
    end

    def stop
      @server.try(&.close)
      sleep 0.1.seconds if @running
      @running = false
    end

    private def choose_method(methods)
      if methods.includes?(AuthMethod::UsernamePassword) && @auth_handler
        return AuthMethod::UsernamePassword
      end

      if methods.includes?(AuthMethod::NoAuthentication)
        if @auth_handler.nil? || @auth_handler.not_nil!.call(AuthMethod::NoAuthentication, nil, nil)
          return AuthMethod::NoAuthentication
        end
      end

      AuthMethod::NoAcceptable
    end

    # ---- Private handler methods ----
    private def handle_client(client : TCPSocket)
      begin
        ver = client.read_byte
        if ver.nil?
          client.close
          return
        end

        case ver
        when VERSION_4
          handle_v4(client, ver)
        when VERSION_5
          handle_v5(client)
        else
          client.close
        end
      rescue ex
        puts "Client error: #{ex}"
        client.close
      end
    end

    private def handle_v4(client, version : UInt8)
      req = V4::Request.from_io(client, version)
      if handler = @v4_auth_handler
        unless handler.call(req.user_id, req.address)
          resp = V4::Response.new(V4ReplyCode::IdentdMismatch, "0.0.0.0", 0_u16)
          client.write(resp.to_bytes)
          client.close
          return
        end
      end

      case req.command
      when .connect?
        handle_v4_connect(client, req)
      when .bind?
        handle_v4_bind(client, req)
      else
        resp = V4::Response.new(V4ReplyCode::Rejected, "0.0.0.0", 0_u16)
        client.write(resp.to_bytes)
        client.close
      end
    end

    private def handle_v4_connect(client, req)
      begin
        target = TCPSocket.new(req.address, req.port)
        bnd = target.local_address
        resp = V4::Response.new(V4ReplyCode::Granted, bnd.address, bnd.port.to_u16)
        client.write(resp.to_bytes)
        relay(client, target)
      rescue
        resp = V4::Response.new(V4ReplyCode::Rejected, "0.0.0.0", 0_u16)
        client.write(resp.to_bytes)
        client.close
      end
    end

    private def handle_v4_bind(client, req)
      server = TCPServer.new("0.0.0.0", 0)
      bnd = server.local_address
      resp = V4::Response.new(V4ReplyCode::Granted, bnd.address, bnd.port.to_u16)
      client.write(resp.to_bytes)
      spawn do
        begin
          target = server.accept
          server.close
          relay(client, target)
        rescue
        end
      end
    end

    private def handle_v5(client)
      n_methods = client.read_byte
      if n_methods.nil?
        client.close
        return
      end

      methods = Array(AuthMethod).new(n_methods.to_i) do
        method = client.read_byte
        if method.nil?
          client.close
          return
        end
        AuthMethod.new(method)
      end

      chosen = choose_method(methods)
      client.write_byte(VERSION_5)
      client.write_byte(chosen.value)

      if chosen.username_password?
        sub_ver = client.read_byte
        if sub_ver != 0x01_u8
          client.write_byte(0x01_u8); client.write_byte(0x01_u8)
          client.close
          return
        end
        username_len = client.read_byte
        if username_len.nil?
          client.close
          return
        end
        username_bytes = Bytes.new(username_len)
        client.read_fully(username_bytes)
        username = String.new(username_bytes)

        password_len = client.read_byte
        if password_len.nil?
          client.close
          return
        end
        password_bytes = Bytes.new(password_len)
        client.read_fully(password_bytes)
        password = String.new(password_bytes)

        if handler = @auth_handler
          unless handler.call(AuthMethod::UsernamePassword, username, password)
            client.write_byte(0x01_u8); client.write_byte(0x01_u8)
            client.close
            return
          end
        end
        client.write_byte(0x01_u8); client.write_byte(0x00_u8)
      elsif chosen.no_authentication?
        if handler = @auth_handler
          unless handler.call(AuthMethod::NoAuthentication, nil, nil)
            client.write_byte(VERSION_5); client.write_byte(AuthMethod::NoAcceptable.value)
            client.close
            return
          end
        end
      else
        client.write_byte(VERSION_5); client.write_byte(AuthMethod::NoAcceptable.value)
        client.close
        return
      end

      req = V5::Request.from_io(client)
      case req.command
      when .connect?
        handle_v5_connect(client, req)
      when .bind?
        handle_v5_bind(client, req)
      when .udp?
        handle_v5_udp(client, req)
      else
        resp = V5::Response.new(ReplyCode::CommandNotSupported, AddressType::IPv4, "0.0.0.0", 0_u16)
        client.write(resp.to_bytes)
        client.close
      end
    end

    private def handle_v5_connect(client, req)
      begin
        target = TCPSocket.new(req.address, req.port)
        bnd = target.local_address
        resp = V5::Response.new(ReplyCode::Succeeded, determine_address_type(bnd.address), bnd.address, bnd.port.to_u16)
        client.write(resp.to_bytes)
        relay(client, target)
      rescue
        resp = V5::Response.new(ReplyCode::HostUnreachable, AddressType::IPv4, "0.0.0.0", 0_u16)
        client.write(resp.to_bytes)
        client.close
      end
    end

    private def handle_v5_bind(client, req)
      server = TCPServer.new("0.0.0.0", 0)
      bnd = server.local_address
      resp = V5::Response.new(ReplyCode::Succeeded, determine_address_type(bnd.address), bnd.address, bnd.port.to_u16)
      client.write(resp.to_bytes)
      spawn do
        begin
          target = server.accept
          server.close
          relay(client, target)
        rescue
        end
      end
    end

    private def handle_v5_udp(client, req)
      udp_socket = UDPSocket.new
      udp_socket.bind("0.0.0.0", 0)
      bnd = udp_socket.local_address
      resp = V5::Response.new(ReplyCode::Succeeded, determine_address_type(bnd.address), bnd.address, bnd.port.to_u16)
      client.write(resp.to_bytes)
      UDP::Relay.new(client, udp_socket, req.address, req.port).run
    end

    # ---- Helpers ----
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

    private def relay(a, b)
      spawn do
        IO.copy(a, b)
        b.close
      rescue
      end
      spawn do
        IO.copy(b, a)
        a.close
      rescue
      end
    end
  end
end
