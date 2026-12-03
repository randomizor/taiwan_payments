# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # The signature on every ECPay payment request, response and webhook.
    # Reference: https://developers.ecpay.com.tw/?p=2902
    module CheckMacValue
      FIELD = "CheckMacValue"

      # ECPay's servers encode with .NET's HttpUtility.UrlEncode, which leaves
      # these four characters bare. PHP-style encoding escapes them, so they
      # are restored to make both sides hash the same string.
      DOTNET_LITERALS = {"%21" => "!", "%2a" => "*", "%28" => "(", "%29" => ")"}.freeze

      module_function

      # @param params [Hash] every field being sent or received; a CheckMacValue
      #   entry is ignored so a received payload can be passed in whole
      # @return [String] 64 uppercase hex characters
      def generate(params, hash_key:, hash_iv:)
        # ECPay's reference implementations sort with strcasecmp. Plain byte
        # order would place lowercase fields such as "card4no" after every
        # capitalised one and produce a different signature.
        pairs = params
          .map { |key, value| [key.to_s, value.to_s] }
          .reject { |key, _| key == FIELD }
          .sort_by { |key, _| key.downcase }
          .map { |key, value| "#{key}=#{value}" }

        sign(pairs.join("&"), hash_key: hash_key, hash_iv: hash_iv)
      end

      # @param query [String] already-ordered "A=1&B=2" pairs, values unescaped
      def sign(query, hash_key:, hash_iv:)
        payload = "HashKey=#{hash_key}&#{query}&HashIV=#{hash_iv}"
        encoded = PhpCompat.urlencode(payload).downcase.gsub(/%(?:21|2a|28|29)/, DOTNET_LITERALS)
        Digest::SHA256.hexdigest(encoded).upcase
      end

      def valid?(params, hash_key:, hash_iv:)
        given = params.find { |key, _| key.to_s == FIELD }&.last
        matches?(generate(params, hash_key: hash_key, hash_iv: hash_iv), given)
      end

      # Verifies a raw `k=v&...&CheckMacValue=X` response body without parsing
      # it first. ECPay does not escape response values, so a value containing
      # "&" cannot be split back into fields reliably, but the body is already
      # in signing order and can be hashed as it stands.
      def valid_body?(body, hash_key:, hash_iv:)
        signed, separator, given = body.to_s.strip.rpartition("&#{FIELD}=")
        return false if separator.empty?

        matches?(sign(signed, hash_key: hash_key, hash_iv: hash_iv), given)
      end

      # Constant-time so a forged webhook cannot learn the signature byte by byte.
      def matches?(expected, given)
        given = given.to_s
        !given.empty? && OpenSSL.secure_compare(expected, given.upcase)
      end
    end
  end
end
