# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # NewebPay's three keyed SHA-256 checksums. They share the keys but wrap
    # them differently, and each belongs to one direction of one API.
    # Reference: manual NDNF-1.2.6, sections 4.1.2, 4.1.5 and 4.1.6.
    module Signature
      CHECK_VALUE_FIELDS = %w[Amt MerchantID MerchantOrderNo].freeze
      CHECK_CODE_FIELDS = %w[Amt MerchantID MerchantOrderNo TradeNo].freeze

      module_function

      # Signs the encrypted `TradeInfo` of a checkout or a callback.
      #
      # @param trade_info [String] the hex ciphertext, not the plaintext
      # @return [String] 64 uppercase hex characters
      def trade_sha(trade_info, hash_key:, hash_iv:)
        digest("HashKey=#{hash_key}&#{trade_info}&HashIV=#{hash_iv}")
      end

      # Signs a QueryTradeInfo request.
      #
      # @param fields [Hash] must hold Amt, MerchantID and MerchantOrderNo
      def check_value(fields, hash_key:, hash_iv:)
        digest("IV=#{hash_iv}&#{query(fields, CHECK_VALUE_FIELDS)}&Key=#{hash_key}")
      end

      # What NewebPay signs its query and cancellation responses with.
      #
      # @param fields [Hash] must hold Amt, MerchantID, MerchantOrderNo and TradeNo
      def check_code(fields, hash_key:, hash_iv:)
        digest("HashIV=#{hash_iv}&#{query(fields, CHECK_CODE_FIELDS)}&HashKey=#{hash_key}")
      end

      # Constant-time so a forged callback cannot learn the checksum byte by byte.
      def matches?(expected, given)
        given = given.to_s
        !given.empty? && OpenSSL.secure_compare(expected, given.upcase)
      end

      def digest(text)
        Digest::SHA256.hexdigest(text).upcase
      end
      private_class_method :digest

      # The field lists are already in the A-Z order the manual asks for.
      def query(fields, names)
        values = fields.to_h { |name, value| [name.to_s, value.to_s] }
        PhpCompat.http_build_query(names.to_h { |name| [name, values[name].to_s] })
      end
      private_class_method :query
    end
  end
end
