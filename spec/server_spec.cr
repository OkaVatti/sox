# spec/server_spec.cr
require "./spec_helper"

describe Sox::Server do
  it "handles CONNECT and forwards data" do
    with_echo_server do |echo_port|
      proxy = Sox::Server.new("127.0.0.1", 0)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      sock = TCPSocket.new("127.0.0.1", proxy_port)
      sock.write_byte(Sox::VERSION_5)
      sock.write_byte(1)
      sock.write_byte(Sox::AuthMethod::NoAuthentication.value)
      ver = sock.read_byte
      ver.should eq(Sox::VERSION_5)
      method = sock.read_byte
      method.should eq(Sox::AuthMethod::NoAuthentication.value)

      req = Sox::V5::Request.new(Sox::Command::Connect, Sox::AddressType::IPv4, "127.0.0.1", echo_port.to_u16)
      sock.write(req.to_bytes)
      resp = Sox::V5::Response.from_io(sock)
      resp.reply_code.should eq(Sox::ReplyCode::Succeeded)

      sock.write("Server test\n".to_slice)
      sock.flush
      response = sock.gets
      response.should eq("Server test")
      sock.close
    ensure
      proxy.stop if proxy
    end
  end

  it "rejects unsupported command" do
    proxy = Sox::Server.new("127.0.0.1", 0)
    spawn { proxy.start }
    wait_for_port(proxy.port, 1.second)
    proxy_port = proxy.port

    sock = TCPSocket.new("127.0.0.1", proxy_port)
    sock.write_byte(Sox::VERSION_5)
    sock.write_byte(1)
    sock.write_byte(Sox::AuthMethod::NoAuthentication.value)
    sock.read_byte; sock.read_byte

    req = Sox::V5::Request.new(Sox::Command::Connect, Sox::AddressType::IPv4, "127.0.0.1", 1234)
    bytes = req.to_bytes
    bytes[1] = 0x09_u8
    sock.write(bytes)
    resp = Sox::V5::Response.from_io(sock)
    resp.reply_code.should eq(Sox::ReplyCode::CommandNotSupported)
    sock.close
  ensure
    proxy.stop if proxy
  end
end
