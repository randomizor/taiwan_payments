# frozen_string_literal: true

module TaiwanPayments
  module EzPay
    # Encrypts and decrypts ezPay's `PostData_` and encrypted `Result`
    # values: query string -> AES-256-CBC -> lowercase hex.
    #
    # The padding follows PKCS7's rule on a 32-byte block, twice AES's own.
    # ezPay's manuals say its servers refuse anything else with KEY10002,
    # and its answers are padded the same way. Ordinary PKCS7 produces the
    # same bytes for about half of all messages, which is how an
    # integration can pass its first tests and fail later.
    # Reference: manual EZP_INVI_1.2.2, appendix 1; EZP_BDV_1.0.1, appendices 1 and 2.
    module AesCipher
      KEY_BYTES = HexAes::KEY_BYTES
      IV_BYTES = HexAes::IV_BYTES
      PADDING_BLOCK = HexAes::WIDE_BLOCK

      module_function

      # @param data [Hash, String] a Hash becomes a PHP-style query string
      # @return [String] lowercase hex
      def encrypt(data, hash_key:, hash_iv:)
        plaintext = data.is_a?(Hash) ? PhpCompat.http_build_query(data) : data.to_s
        HexAes.encrypt(plaintext, hash_key: hash_key, hash_iv: hash_iv, block: PADDING_BLOCK)
      end

      # @return [String] the plaintext, a query string
      # @raise [DecryptionError] wrong keys, or a value that is not ezPay ciphertext
      def decrypt(ciphertext, hash_key:, hash_iv:)
        HexAes.decrypt(ciphertext, hash_key: hash_key, hash_iv: hash_iv)
      rescue OpenSSL::Cipher::CipherError, ArgumentError => error
        raise DecryptionError.new("could not decrypt ezPay data (#{error.message}); check hash_key and hash_iv",
          zh: "無法解密 ezPay 資料（#{error.message}），請確認 hash_key 與 hash_iv",
          ja: "ezPay のデータを復号できませんでした（#{error.message}）。hash_key と hash_iv を確認してください")
      end
    end
  end
end
