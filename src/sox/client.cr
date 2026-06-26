# src/sox/client.cr
#
# High‑level client for SOCKS4 and SOCKS5.

require "socket"
require "../socket"
require "../request"
require "../sox/udp/socket" # <-- add this require

module Sox
  class Client
    getter proxy_host : String
    getter proxy_port : Int32
    getter version : UInt8
    getter username : String?
    getter password : String?
    getter user_id : String

    def initialize(@proxy_host, @proxy_port,
                   @version = VERSION_5,
                   @username = nil, @password = nil,
                   @user_id = "")
    end

    # CONNECT – returns a TCPSocket already connected to target
    def connect(host : String, port : Int32) : TCPSocket
      req = Request.new(@version, host, port.to_u16, Command::Connect,
        @username, @password, @user_id)
      req.execute(@proxy_host, @proxy_port)
      req.socket.not_nil!
    end

    # BIND – returns the bound address/port; caller must then connect to it.
    def bind(host : String, port : Int32) : Tuple(String, UInt16)
      req = Request.new(@version, host, port.to_u16, Command::Bind,
        @username, @password, @user_id)
      resp = req.execute(@proxy_host, @proxy_port)
      case resp
      when V5::Response
        {resp.address, resp.port}
      when V4::Response
        {resp.address, resp.port}
      else
        raise Error.new("Unexpected response type")
      end
    end

    # UDP ASSOCIATE – returns a UDP::Socket that wraps datagrams with SOCKS5 headers.
    def udp_associate(host : String? = nil, port : Int32? = nil) : UDP::Socket
      raise Error.new("UDP ASSOCIATE is only supported for SOCKS5") if @version != VERSION_5
      target_host = host || "0.0.0.0"
      target_port = port || 0
      req = Request.new(VERSION_5, target_host, target_port.to_u16, Command::Udp,
        @username, @password, @user_id)
      resp = req.execute(@proxy_host, @proxy_port)
      if resp.is_a?(V5::Response)
        control_socket = req.socket.not_nil!
        UDP::Socket.new(resp.address, resp.port.to_i32, control_socket)
      else
        raise Error.new("Unexpected response type")
      end
    end

    @control_socket : TCPSocket?
  end
end
