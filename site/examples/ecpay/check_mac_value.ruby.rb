require "taiwan_payments"

params = {
  "MerchantID" => "3002607",
  "MerchantTradeNo" => "ecpay20230312153023",
  "MerchantTradeDate" => "2023/03/12 15:30:23",
  "PaymentType" => "aio",
  "TotalAmount" => 30_000,
  "TradeDesc" => "促銷方案",
  "ItemName" => "Apple iphone 15",
  "ReturnURL" => "https://www.ecpay.com.tw/receive.php",
  "ChoosePayment" => "ALL",
  "EncryptType" => 1
}

puts TaiwanPayments::ECPay::CheckMacValue.generate(params, hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs")
