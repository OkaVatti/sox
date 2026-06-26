# spec/udp_spec.cr
require "./spec_helper"

describe Sox::UDP do
  it "performs UDP ASSOCIATE and relays datagrams" do
    with_udp_echo_server do |echo_port|
      proxy = Sox::Server.new("127.0.0.1", 0)
      spawn { proxy.start }
      wait_for_port(proxy.port, 1.second)
      proxy_port = proxy.port

      client = Sox::Client.new("127.0.0.1", proxy_port)
      udp_socket = client.udp_associate

      test_msg = "UDP test"
      udp_socket.send(test_msg.to_slice, "127.0.0.1", echo_port)

      channel = Channel({Bytes, String, Int32}).new(1)
      spawn do
        data, addr, port = udp_socket.receive(1024)
        channel.send({data, addr, port})
      end

      select
      when result = channel.receive
        data, _, _ = result
        String.new(data).should eq(test_msg)
      when timeout 2.seconds
        fail "Timeout waiting for UDP echo reply"
      end

      udp_socket.close
    ensure
      proxy.stop if proxy
    end
  end
end
