# src/sox.cr
#
# Common constants, enums, and exceptions for SOCKS4 and SOCKS5.

require "socket"

require "./socks4"
require "./socks5"
require "./reply"
require "./request"
require "./socket"
require "./sox/client"
require "./sox/server"
require "./sox/udp"
require "./sox/tcp/server"
require "./sox/tcp/socket"
require "./sox/udp/socket"

module Sox
  # SOCKS versions
  VERSION_4 = 4_u8
  VERSION_5 = 5_u8

  # SOCKS5 command codes (RFC 1928)
  enum Command : UInt8
    Connect = 0x01
    Bind    = 0x02
    Udp     = 0x03
  end

  # SOCKS5 address types
  enum AddressType : UInt8
    IPv4   = 0x01
    Domain = 0x03
    IPv6   = 0x04
  end

  # SOCKS5 reply codes
  enum ReplyCode : UInt8
    Succeeded               = 0x00
    GeneralFailure          = 0x01
    ConnectionNotAllowed    = 0x02
    NetworkUnreachable      = 0x03
    HostUnreachable         = 0x04
    ConnectionRefused       = 0x05
    TTLExpired              = 0x06
    CommandNotSupported     = 0x07
    AddressTypeNotSupported = 0x08
  end

  # SOCKS5 authentication methods
  enum AuthMethod : UInt8
    NoAuthentication = 0x00
    GSSAPI           = 0x01
    UsernamePassword = 0x02
    NoAcceptable     = 0xFF
  end

  # SOCKS4 reply codes
  enum V4ReplyCode : UInt8
    Granted        = 0x5A
    Rejected       = 0x5B
    IdentdRequired = 0x5C
    IdentdMismatch = 0x5D
  end

  # Base exception
  class Error < Exception; end

  class AuthError < Error; end

  class ProtocolError < Error; end
end
