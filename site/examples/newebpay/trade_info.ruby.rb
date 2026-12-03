# The key, IV and parameters are the sample values from NewebPay's own manual.
require "taiwan_payments"

client = TaiwanPayments::NewebPay::PaymentClient.new(
  merchant_id: "MS127874575", hash_key: "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn", hash_iv: "C6AcmfqJILwgnhIP", env: :sandbox
)

# TradeInfo: the parameters as a query string, encrypted, in lowercase hex.
trade_info = client.encrypt(
  "MerchantID" => "MS127874575", "RespondType" => "String", "TimeStamp" => 1695795410, "Version" => "2.0",
  "MerchantOrderNo" => "Vanespl_ec_1695795410", "Amt" => 30, "ItemDesc" => "test",
  "NotifyURL" => "https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb"
)
puts trade_info
# TradeSha: SHA-256 of the key, TradeInfo and the IV, in uppercase hex.
puts client.trade_sha(trade_info)

# Reading what NewebPay sends back. decrypt removes NewebPay's padding, which
# runs to a 32-byte block. Pass a TradeInfo as the first argument to read that
# one instead.
puts client.decrypt(ARGV.fetch(0, trade_info))

# These are the steps laid bare. An application calls client.checkout, which
# builds the whole form, and client.notification, which verifies TradeSha
# before it decrypts.
