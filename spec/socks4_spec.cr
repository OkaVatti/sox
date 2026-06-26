# spec/socks4_spec.cr
require "./spec_helper"

describe Sox::V4::Request do
  it "encodes and decodes IPv4 request" do
    req = Sox::V4::Request.new(Sox::Command::Connect, "192.168.1.1", 8080, "user")
    bytes = req.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V4::Request.from_io(io)
    parsed.command.should eq(Sox::Command::Connect)
    parsed.address.should eq("192.168.1.1")
    parsed.port.should eq(8080)
    parsed.user_id.should eq("user")
  end

  it "encodes and decodes SOCKS4a request (domain name)" do
    req = Sox::V4::Request.new(Sox::Command::Connect, "example.com", 80, "test")
    bytes = req.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V4::Request.from_io(io)
    parsed.command.should eq(Sox::Command::Connect)
    parsed.address.should eq("example.com")
    parsed.port.should eq(80)
    parsed.user_id.should eq("test")
  end
end

describe Sox::V4::Response do
  it "encodes and decodes response" do
    resp = Sox::V4::Response.new(Sox::V4ReplyCode::Granted, "127.0.0.1", 12345)
    bytes = resp.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V4::Response.from_io(io)
    parsed.reply_code.should eq(Sox::V4ReplyCode::Granted)
    parsed.address.should eq("127.0.0.1")
    parsed.port.should eq(12345)
  end
end
