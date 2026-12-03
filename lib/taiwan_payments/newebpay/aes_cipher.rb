# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Encrypts and decrypts NewebPay's `TradeInfo` and `PostData_` values:
    # query string -> AES-256-CBC/PKCS7 -> lowercase hex.
    # Reference: manual NDNF-1.2.6, section 4.1.1.
    module AesCipher
      ALGORITHM = "aes-256-cbc"
      KEY_BYTES = 32
      IV_BYTES = 16
      BLOCK_BYTES = 16
      # NewebPay's older samples and its own shopping-cart plugins pad to a
      # 32-byte block instead of AES's 16. Its servers accept both, and
      # nothing says which they answer with, so both are accepted here. A
      # standard PKCS7 unpad would reject the longer form.
      MAX_PADDING = 32
      HEX = /\A\h+\z/

      module_function

      # @param data [Hash, String] a Hash becomes a PHP-style query string; a
      #   String is encrypted as it stands (the e-wallet APIs send JSON)
      # @return [String] lowercase hex
      def encrypt(data, hash_key:, hash_iv:)
        plaintext = data.is_a?(Hash) ? PhpCompat.http_build_query(data) : data.to_s
        cipher = OpenSSL::Cipher.new(ALGORITHM).encrypt
        cipher.key = hash_key
        cipher.iv = hash_iv
        (cipher.update(plaintext) + cipher.final).unpack1("H*")
      end

      # @return [String] the plaintext: a query string or JSON, depending on
      #   the RespondType of the request it answers
      # @raise [DecryptionError] wrong keys, or a value that is not NewebPay ciphertext
      def decrypt(ciphertext, hash_key:, hash_iv:)
        hex = ciphertext.to_s.strip
        raise ArgumentError, "not hex-encoded AES blocks" unless HEX.match?(hex) && (hex.length % (BLOCK_BYTES * 2)).zero?

        cipher = OpenSSL::Cipher.new(ALGORITHM).decrypt
        cipher.key = hash_key
        cipher.iv = hash_iv
        cipher.padding = 0
        strip_padding(cipher.update([hex].pack("H*")) + cipher.final).force_encoding(Encoding::UTF_8)
      rescue OpenSSL::Cipher::CipherError, ArgumentError => error
        raise DecryptionError.new("could not decrypt NewebPay data (#{error.message}); check hash_key and hash_iv",
          zh: "無法解密藍新金流資料（#{error.message}），請確認 hash_key 與 hash_iv",
          ja: "NewebPay のデータを復号できませんでした（#{error.message}）。hash_key と hash_iv を確認してください")
      end

      def strip_padding(padded)
        size = padded.getbyte(-1)
        valid = size.between?(1, [MAX_PADDING, padded.bytesize].min) && padded.byteslice(-size, size).each_byte.all?(size)
        raise ArgumentError, "invalid padding" unless valid

        padded.byteslice(0, padded.bytesize - size)
      end
      private_class_method :strip_padding
    end
  end
end
