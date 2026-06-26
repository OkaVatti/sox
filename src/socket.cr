# src/socket.cr
#
# A TCPSocket subclass that automatically performs the SOCKS handshake.

require "socket"
require "./sox"
require "./request"

module Sox
  class Socket < TCPSocket
    @proxy_host : String
    @proxy_port : Int32
    @target_host : String
    @target_port : Int32
    @username : String?
    @password : String?
    @user_id : String
    @version : UInt8

    def self.open(proxy_host : String, proxy_port : Int32,
                  target_host : String, target_port : Int32,
                  version : UInt8 = VERSION_5,
                  username : String? = nil, password : String? = nil,
                  user_id : String = "")
      new(proxy_host, proxy_port, target_host, target_port, version, username, password, user_id)
    end

    def initialize(@proxy_host, @proxy_port, @target_host, @target_port,
                   @version = VERSION_5, @username = nil, @password = nil, @user_id = "")
      super(@proxy_host, @proxy_port)
      perform_handshake
    end

    private def perform_handshake
      req = Request.new(@version, @target_host, @target_port.to_u16, Command::Connect,
        @username, @password, @user_id)
      req.execute(@proxy_host, @proxy_port)
    end
  end
end
