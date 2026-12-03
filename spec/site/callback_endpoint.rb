# frozen_string_literal: true

# A minimal HTTP endpoint for the guide's callback examples to post to. It
# hands the form fields to the handler shown on the Callbacks page and answers
# the way that page says to: the acknowledgement, or an error status when the
# signature does not verify.
#
#   ruby callback_endpoint.rb site/examples/ecpay/receive.ruby.rb
#
# Prints its port on the first line of output and serves until it is killed.
require "socket"
require "uri"

load ARGV.fetch(0)

server = TCPServer.new("127.0.0.1", 0)
puts server.addr[1]
$stdout.flush

loop do
  client = server.accept
  client.gets
  length = 0
  while (line = client.gets) && line != "\r\n"
    length = line.split(":", 2).last.to_i if line.downcase.start_with?("content-length:")
  end
  fields = URI.decode_www_form(client.read(length)).to_h

  status, body =
    begin
      ["200 OK", handle_ecpay_callback(fields)]
    rescue TaiwanPayments::SignatureError => error
      ["400 Bad Request", error.message]
    end
  client.write("HTTP/1.1 #{status}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}")
  client.close
end
