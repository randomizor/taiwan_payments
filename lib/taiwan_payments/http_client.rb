# frozen_string_literal: true

require "net/http"
require "uri"

module TaiwanPayments
  class HttpClient
    Response = Data.define(:status, :body)

    NETWORK_ERRORS = [
      Timeout::Error, SocketError, EOFError, IOError, SystemCallError,
      OpenSSL::SSL::SSLError, Net::ProtocolError
    ].freeze

    attr_reader :open_timeout, :read_timeout

    # Short timeouts because these calls usually sit inside a web request.
    # There are deliberately no automatic retries: issuing an invoice or a
    # refund twice is worse than surfacing a failure to the caller.
    def initialize(open_timeout: 5, read_timeout: 15)
      @open_timeout = open_timeout
      @read_timeout = read_timeout
    end

    # @param log [Hash] what instrumentation subscribers see. Callers pass the
    #   plaintext parameters here because the wire body may be encrypted.
    def post_form(url, params, log: {})
      perform(url, "application/x-www-form-urlencoded", PhpCompat.http_build_query(params), log)
    end

    def post_json(url, payload, log: {})
      perform(url, "application/json", JSON.generate(payload), log)
    end

    private

    def perform(url, content_type, body, log)
      uri = URI(url)
      request = Net::HTTP::Post.new(uri.request_uri)
      request["Content-Type"] = content_type
      request["User-Agent"] = "taiwan_payments/#{VERSION}"
      request.body = body

      response = Instrumentation.instrument("request.taiwan_payments", log.merge(url: url)) do |payload|
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = open_timeout
        http.read_timeout = read_timeout
        result = http.start { |connection| connection.request(request) }
        payload[:status] = result.code.to_i
        result
      end

      # Vendors answer in UTF-8 but Net::HTTP hands back binary strings.
      Response.new(status: response.code.to_i, body: response.body.to_s.dup.force_encoding(Encoding::UTF_8))
    rescue *NETWORK_ERRORS => error
      raise TransportError.new("#{error.class}: #{error.message} (POST #{url})",
        zh: "連線失敗 #{error.class}: #{error.message}（POST #{url}）",
        ja: "接続に失敗しました #{error.class}: #{error.message}（POST #{url}）")
    end
  end
end
