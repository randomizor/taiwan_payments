# frozen_string_literal: true

module TaiwanPayments
  # ECPay and NewebPay publish their signing algorithms as PHP samples, so
  # signatures only match if we reproduce PHP's `urlencode` and
  # `http_build_query` byte for byte. Ruby's own encoders differ on "~", "*"
  # and space, which is enough to break a checksum.
  module PhpCompat
    ESCAPED = /[^A-Za-z0-9\-_.]/n

    module_function

    # PHP urlencode (RFC 1738): keeps alphanumerics and "-_.", turns space into
    # "+", and percent-encodes everything else with uppercase hex.
    def urlencode(value)
      value.to_s.b.gsub(ESCAPED) { |char| (char == " ") ? "+" : format("%%%02X", char.ord) }.force_encoding(Encoding::US_ASCII)
    end

    def urldecode(value)
      decoded = value.to_s.b.tr("+", " ").gsub(/%([0-9A-Fa-f]{2})/n) { $1.hex.chr }
      decoded.force_encoding(Encoding::UTF_8)
    end

    # Insertion order is kept because NewebPay encrypts this string as-is and
    # stable output keeps recorded fixtures reproducible.
    def http_build_query(params)
      params.map { |key, value| "#{urlencode(key)}=#{urlencode(value)}" }.join("&")
    end

    def parse_query(string)
      string.to_s.split("&").each_with_object({}) do |pair, hash|
        key, value = pair.split("=", 2)
        next if key.nil? || key.empty?

        hash[urldecode(key)] = urldecode(value)
      end
    end
  end
end
