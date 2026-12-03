# Plain Ruby: NewebPay support in the taiwan_payments gem is planned, not released.
# The key, IV and parameters are the sample values from NewebPay's own manual.
require "digest"
require "openssl"
require "uri"

HASH_KEY = "12345678901234567890123456789012"
HASH_IV = "1234567890123456"

def aes(mode, data)
  cipher = OpenSSL::Cipher.new("aes-256-cbc").public_send(mode)
  cipher.key = HASH_KEY
  cipher.iv = HASH_IV
  cipher.update(data) + cipher.final
end

query = URI.encode_www_form(
  MerchantID: "3430112", RespondType: "JSON", TimeStamp: 1485232229, Version: "1.4",
  MerchantOrderNo: "S_1485232229", Amt: 40, ItemDesc: "UnitTest"
)

# TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
trade_info = aes(:encrypt, query).unpack1("H*")
# TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
trade_sha = Digest::SHA256.hexdigest("HashKey=#{HASH_KEY}&#{trade_info}&HashIV=#{HASH_IV}").upcase

puts trade_info
puts trade_sha

# Reading what NewebPay sends back: hex to bytes, then decrypt.
puts aes(:decrypt, [trade_info].pack("H*"))
