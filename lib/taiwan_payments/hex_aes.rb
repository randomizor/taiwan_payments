# frozen_string_literal: true

module TaiwanPayments
  # AES-256-CBC with hex output, the cipher NewebPay and ezPay share: they
  # are two products of one platform. They differ in the block they pad to
  # and in how they word a failure, so each wraps this with its own.
  module HexAes
    ALGORITHM = "aes-256-cbc"
    KEY_BYTES = 32
    IV_BYTES = 16
    AES_BLOCK = 16
    # The platform's own samples pad to a 32-byte block, twice what AES
    # needs. Nothing it sends is padded further than that.
    WIDE_BLOCK = 32
    HEX = /\A\h+\z/

    module_function

    # @param block [Integer] the block the padding fills: 16 is ordinary
    #   PKCS7, 32 is what ezPay's servers insist on
    # @return [String] lowercase hex
    def encrypt(plaintext, hash_key:, hash_iv:, block: AES_BLOCK)
      plaintext = plaintext.b
      size = block - (plaintext.bytesize % block)
      cipher = OpenSSL::Cipher.new(ALGORITHM).encrypt
      cipher.key = hash_key
      cipher.iv = hash_iv
      cipher.padding = 0
      (cipher.update(plaintext + (size.chr * size)) + cipher.final).unpack1("H*")
    end

    # Reads either padding. OpenSSL's own unpadding would reject the wide
    # one, so it is removed by hand.
    #
    # @return [String] UTF-8 plaintext
    # @raise [ArgumentError, OpenSSL::Cipher::CipherError] not this cipher's
    #   output, or not these keys
    def decrypt(ciphertext, hash_key:, hash_iv:)
      hex = ciphertext.to_s.strip
      raise ArgumentError, "not hex-encoded AES blocks" unless HEX.match?(hex) && (hex.length % (AES_BLOCK * 2)).zero?

      cipher = OpenSSL::Cipher.new(ALGORITHM).decrypt
      cipher.key = hash_key
      cipher.iv = hash_iv
      cipher.padding = 0
      strip_padding(cipher.update([hex].pack("H*")) + cipher.final).force_encoding(Encoding::UTF_8)
    end

    def strip_padding(padded)
      size = padded.getbyte(-1)
      valid = size.between?(1, [WIDE_BLOCK, padded.bytesize].min) && padded.byteslice(-size, size).each_byte.all?(size)
      raise ArgumentError, "invalid padding" unless valid

      padded.byteslice(0, padded.bytesize - size)
    end
    private_class_method :strip_padding
  end
end
