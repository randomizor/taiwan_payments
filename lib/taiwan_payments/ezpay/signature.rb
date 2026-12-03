# frozen_string_literal: true

module TaiwanPayments
  module EzPay
    # ezPay's keyed SHA-256 checksums. They share the keys but wrap them in
    # opposite orders, and each belongs to one direction of one API.
    # Reference: manual EZP_INVI_1.2.2, appendix 2; EZP_BDV_1.0.1, appendices 3 and 4.
    module Signature
      # Already in the A-Z order the manual asks for.
      INVOICE_FIELDS = %w[InvoiceTransNo MerchantID MerchantOrderNo RandomNum TotalAmt].freeze

      module_function

      # What ezPay signs an invoice with when it answers issuing, triggering
      # or looking one up.
      #
      # @param fields [Hash] must hold the five INVOICE_FIELDS
      # @return [String] 64 uppercase hex characters
      def check_code(fields, hash_key:, hash_iv:)
        values = fields.to_h { |name, value| [name.to_s, value.to_s] }
        query = PhpCompat.http_build_query(INVOICE_FIELDS.to_h { |name| [name, values[name].to_s] })
        digest("HashIV=#{hash_iv}&#{query}&HashKey=#{hash_key}")
      end

      # Signs the request of a mobile barcode or donation code check.
      #
      # @param post_data [String] the hex ciphertext, not the plaintext
      def check_value(post_data, hash_key:, hash_iv:)
        digest("HashKey=#{hash_key}&#{post_data}&HashIV=#{hash_iv}")
      end

      # What ezPay signs the encrypted answer of those checks with. The same
      # text as {check_value} with the key and the IV changing places.
      #
      # @param result [String] the hex ciphertext
      def result_check_code(result, hash_key:, hash_iv:)
        digest("HashIV=#{hash_iv}&#{result}&HashKey=#{hash_key}")
      end

      # Constant-time, as any comparison against a keyed digest should be.
      def matches?(expected, given)
        given = given.to_s
        !given.empty? && OpenSSL.secure_compare(expected, given.upcase)
      end

      def digest(text)
        Digest::SHA256.hexdigest(text).upcase
      end
      private_class_method :digest
    end
  end
end
