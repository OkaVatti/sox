# spec/client_spec.cr
require "./spec_helper"

describe Sox::Client do
  it "connects to an echo server via SOCKS5 (no auth)" do
    with_echo_server do |echo_port|
      proxy = Sox::Server.new("127.0.0.1", 0)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      client = Sox::Client.new("127.0.0.1", proxy_port, version: Sox::VERSION_5)
      socket = client.connect("127.0.0.1", echo_port)
      message = "Hello, SOCKS!\n"
      socket.write(message.to_slice)
      socket.flush
      response = socket.gets
      response.should eq(message.chomp)
      socket.close
    ensure
      proxy.stop if proxy
    end
  end

  it "connects via SOCKS4" do
    with_echo_server do |echo_port|
      proxy = Sox::Server.new("127.0.0.1", 0)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      client = Sox::Client.new("127.0.0.1", proxy_port, version: Sox::VERSION_4)
      socket = client.connect("127.0.0.1", echo_port)
      socket.write("Hello SOCKS4\n".to_slice)
      socket.flush
      response = socket.gets
      response.should eq("Hello SOCKS4")
      socket.close
    ensure
      proxy.stop if proxy
    end
  end

  it "authenticates with username/password (SOCKS5)" do
    with_echo_server do |echo_port|
      auth_handler = ->(method : Sox::AuthMethod, user : String?, pass : String?) do
        method == Sox::AuthMethod::UsernamePassword && user == "user" && pass == "pass"
      end
      proxy = Sox::Server.new("127.0.0.1", 0, auth_handler: auth_handler)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      client = Sox::Client.new("127.0.0.1", proxy_port, username: "user", password: "pass")
      socket = client.connect("127.0.0.1", echo_port)
      socket.write("Auth test\n".to_slice)
      socket.flush
      response = socket.gets
      response.should eq("Auth test")
      socket.close
    ensure
      proxy.stop if proxy
    end
  end

  it "fails with wrong credentials" do
    with_echo_server do |_echo_port|
      auth_handler = ->(method : Sox::AuthMethod, user : String?, pass : String?) do
        method == Sox::AuthMethod::UsernamePassword && user == "user" && pass == "pass"
      end
      proxy = Sox::Server.new("127.0.0.1", 0, auth_handler: auth_handler)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      client = Sox::Client.new("127.0.0.1", proxy_port, username: "wrong", password: "wrong")
      expect_raises(Sox::Error) do
        client.connect("127.0.0.1", 1234)
      end
    ensure
      proxy.stop if proxy
    end
  end
end
