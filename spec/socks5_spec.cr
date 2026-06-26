# spec/socks5_spec.cr
require "./spec_helper"

describe Sox::V5::Request do
  it "encodes and decodes IPv4 request" do
    req = Sox::V5::Request.new(Sox::Command::Connect, Sox::AddressType::IPv4, "192.168.1.1", 8080)
    bytes = req.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V5::Request.from_io(io)
    parsed.command.should eq(Sox::Command::Connect)
    parsed.address_type.should eq(Sox::AddressType::IPv4)
    parsed.address.should eq("192.168.1.1")
    parsed.port.should eq(8080)
  end

  it "encodes and decodes domain request" do
    req = Sox::V5::Request.new(Sox::Command::Connect, Sox::AddressType::Domain, "example.com", 443)
    bytes = req.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V5::Request.from_io(io)
    parsed.command.should eq(Sox::Command::Connect)
    parsed.address_type.should eq(Sox::AddressType::Domain)
    parsed.address.should eq("example.com")
    parsed.port.should eq(443)
  end

  it "encodes and decodes IPv6 request" do
    req = Sox::V5::Request.new(Sox::Command::Connect, Sox::AddressType::IPv6, "::1", 22)
    bytes = req.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V5::Request.from_io(io)
    parsed.command.should eq(Sox::Command::Connect)
    parsed.address_type.should eq(Sox::AddressType::IPv6)
    parsed.address.should eq("0000:0000:0000:0000:0000:0000:0000:0001")
    parsed.port.should eq(22)
  end
end

describe Sox::V5::Response do
  it "encodes and decodes response" do
    resp = Sox::V5::Response.new(Sox::ReplyCode::Succeeded, Sox::AddressType::IPv4, "127.0.0.1", 12345)
    bytes = resp.to_bytes
    io = IO::Memory.new(bytes)
    parsed = Sox::V5::Response.from_io(io)
    parsed.reply_code.should eq(Sox::ReplyCode::Succeeded)
    parsed.address_type.should eq(Sox::AddressType::IPv4)
    parsed.address.should eq("127.0.0.1")
    parsed.port.should eq(12345)
  end
end
