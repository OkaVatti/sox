# spec/spec_helper.cr
require "spec"
require "../src/sox"

def wait_for_port(port : Int32, timeout : Time::Span = 1.second) : Bool
  start = Time.instant
  loop do
    return true if Time.instant - start > timeout
    begin
      TCPSocket.new("127.0.0.1", port).close
      return true
    rescue
      sleep 0.01.seconds
    end
  end
end

def with_echo_server(port = 0, &block : Int32 -> _)
  server = TCPServer.new("127.0.0.1", port)
  actual_port = server.local_address.port
  spawn do
    loop do
      begin
        client = server.accept
        spawn do
          IO.copy(client, client)
        rescue
          client.close
        end
      rescue
        break
      end
    end
  end
  yield actual_port
ensure
  server.close if server && !server.closed?
end

# Helper for UDP echo server
def with_udp_echo_server(port = 0, &block : Int32 -> _)
  server = UDPSocket.new
  server.bind("127.0.0.1", port)
  actual_port = server.local_address.port
  spawn do
    loop do
      begin
        data_str, sender_addr = server.receive(1024)
        server.send(data_str, sender_addr)
      rescue
        break
      end
    end
  end
  yield actual_port
ensure
  server.close if server && !server.closed?
end
