# frozen_string_literal: true

module TaiwanPayments
  module NewebPay
    # Encrypts and decrypts NewebPay's `TradeInfo` and `PostData_` values:
    # query string -> AES-256-CBC/PKCS7 -> lowercase hex.
    # Reference: manual NDNF-1.2.6, section 4.1.1.
    module AesCipher
      ALGORITHM = HexAes::ALGORITHM
      KEY_BYTES = HexAes::KEY_BYTES
      IV_BYTES = HexAes::IV_BYTES

      module_function

      # @param data [Hash, String] a Hash becomes a PHP-style query string; a
      #   String is encrypted as it stands (the e-wallet APIs send JSON)
      # @return [String] lowercase hex
      def encrypt(data, hash_key:, hash_iv:)
        plaintext = data.is_a?(Hash) ? PhpCompat.http_build_query(data) : data.to_s
        HexAes.encrypt(plaintext, hash_key: hash_key, hash_iv: hash_iv)
      end

      # NewebPay's older samples and its own shopping-cart plugins pad to a
      # 32-byte block instead of AES's 16. Its servers accept both, and
      # nothing says which they answer with, so both are read here.
      #
      # @return [String] the plaintext: a query string or JSON, depending on
      #   the RespondType of the request it answers
      # @raise [DecryptionError] wrong keys, or a value that is not NewebPay ciphertext
      def decrypt(ciphertext, hash_key:, hash_iv:)
        HexAes.decrypt(ciphertext, hash_key: hash_key, hash_iv: hash_iv)
      rescue OpenSSL::Cipher::CipherError, ArgumentError => error
        raise DecryptionError.new("could not decrypt NewebPay data (#{error.message}); check hash_key and hash_iv",
          zh: "無法解密藍新金流資料（#{error.message}），請確認 hash_key 與 hash_iv",
          ja: "NewebPay のデータを復号できませんでした（#{error.message}）。hash_key と hash_iv を確認してください")
      end
    end
  end
end
