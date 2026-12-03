# frozen_string_literal: true

module TaiwanPayments
  module ECPay
    # Encrypts the `Data` member of ECPay's JSON APIs (e-invoice):
    # JSON -> URL-encode -> AES-128-CBC/PKCS7 -> Base64.
    # Reference: https://developers.ecpay.com.tw/22160/
    module AesCipher
      ALGORITHM = "aes-128-cbc"
      KEY_BYTES = 16

      module_function

      def encrypt(data, hash_key:, hash_iv:)
        cipher = OpenSSL::Cipher.new(ALGORITHM).encrypt
        cipher.key = hash_key
        cipher.iv = hash_iv
        [cipher.update(PhpCompat.urlencode(JSON.generate(data))) + cipher.final].pack("m0")
      end

      # @return [Hash] the decoded JSON object
      # @raise [DecryptionError] wrong keys, or a body that is not ECPay ciphertext
      def decrypt(ciphertext, hash_key:, hash_iv:)
        cipher = OpenSSL::Cipher.new(ALGORITHM).decrypt
        cipher.key = hash_key
        cipher.iv = hash_iv
        plaintext = cipher.update(ciphertext.to_s.unpack1("m")) + cipher.final
        JSON.parse(PhpCompat.urldecode(plaintext))
      rescue OpenSSL::Cipher::CipherError, JSON::ParserError, ArgumentError => error
        raise DecryptionError.new("could not decrypt ECPay data (#{error.class}); check hash_key and hash_iv",
          zh: "無法解密綠界資料（#{error.class}），請確認 hash_key 與 hash_iv",
          ja: "ECPay のデータを復号できませんでした（#{error.class}）。hash_key と hash_iv を確認してください")
      end
    end
  end
end
