# The key, IV and fields are the sample values from ezPay's own manual.
require "taiwan_payments"

keys = {hash_key: "abcdefghijklmnopqrstuvwxyzabcdef", hash_iv: "1234567891234567"}

# PostData_: the fields as a query string, padded to a 32-byte block,
# encrypted, in lowercase hex.
post_data = TaiwanPayments::EzPay::AesCipher.encrypt({
  "RespondType" => "JSON", "Version" => "1.4", "TimeStamp" => "1444963784", "TransNum" => "",
  "MerchantOrderNo" => "201409170000001", "BuyerName" => "王大品", "BuyerUBN" => "54352706",
  "BuyerAddress" => "台北市南港區南港路二段97號8樓", "BuyerEmail" => "54352706@pay2go.com", "Category" => "B2B",
  "TaxType" => "1", "TaxRate" => "5", "Amt" => "490", "TaxAmt" => "10", "TotalAmt" => "500",
  "CarrierType" => "", "CarrierNum" => "", "LoveCode" => "", "PrintFlag" => "Y",
  "ItemName" => "商品一|商品二", "ItemCount" => "1|2", "ItemUnit" => "個|個", "ItemPrice" => "300|100", "ItemAmt" => "300|200",
  "Comment" => "備註", "CreateStatusTime" => "", "Status" => "1"
}, **keys)
puts post_data

# CheckCode: SHA-256 of the IV, five fields of the answer in this order, and
# the key, in uppercase hex. Compare it with the CheckCode ezPay sent.
puts TaiwanPayments::EzPay::Signature.check_code({
  "InvoiceTransNo" => "14061313541640927", "MerchantID" => "3622183", "MerchantOrderNo" => "201409170000001",
  "RandomNum" => "0142", "TotalAmt" => "500"
}, **keys)

# Reading a PostData_ back, for example one copied from a log. Pass it as the
# first argument to read that one instead.
puts TaiwanPayments::EzPay::AesCipher.decrypt(ARGV.fetch(0, post_data), **keys)

# These are the steps laid bare. An application calls client.issue, which
# builds the fields, sends them and verifies the CheckCode of the answer.
