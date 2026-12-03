# frozen_string_literal: true

module NewebPayHelpers
  HOST = "https://ccore.newebpay.com"
  # The sample merchant printed beside every example in NewebPay's manual
  # (NDNF-1.2.6). The fixtures under newebpay/manual were made with it.
  MANUAL_CREDENTIALS = {
    merchant_id: "MS127874575", hash_key: "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn", hash_iv: "C6AcmfqJILwgnhIP"
  }.freeze

  def newebpay_client(**options)
    TaiwanPayments::NewebPay::PaymentClient.new(**MANUAL_CREDENTIALS, env: :sandbox, **options)
  end

  def newebpay_keys
    MANUAL_CREDENTIALS.slice(:hash_key, :hash_iv)
  end

  # Sections 4.1.1 and 4.1.2 of the manual: a checkout's plaintext, its
  # TradeInfo and the TradeSha over it.
  def manual_checkout_vector
    {
      params: {
        "MerchantID" => "MS127874575", "RespondType" => "String", "TimeStamp" => "1695795410", "Version" => "2.0",
        "MerchantOrderNo" => "Vanespl_ec_1695795410", "Amt" => "30", "ItemDesc" => "test",
        "NotifyURL" => "https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb"
      },
      trade_info: fixture("newebpay/manual/checkout_trade_info.txt").strip,
      trade_sha: "84E4D9F96537E029F8450BE1E759080F9AF6995921B7F6F9AAFDDD2C36E7B287"
    }
  end

  # Sections 4.1.3, 4.1.4 and 4.2.2: the callback NewebPay posts after a
  # card payment, and what its TradeInfo decrypts to.
  def manual_notification_vector
    trade_info = fixture("newebpay/manual/notify_trade_info.txt").strip
    {
      params: {
        "Status" => "SUCCESS", "MerchantID" => "MS127874575", "Version" => "2.0", "TradeInfo" => trade_info,
        "TradeSha" => "C80876AEBAC0036268C0E240E5BFF69C0470DE9606EEE083C5C8DD64FDB3347A"
      },
      plaintext: "Status=SUCCESS&Message=%E6%8E%88%E6%AC%8A%E6%88%90%E5%8A%9F&MerchantID=MS127874575&Amt=30" \
        "&TradeNo=23092714215835071&MerchantOrderNo=Vanespl_ec_1695795668&RespondType=String&IP=123.51.237.115" \
        "&EscrowBank=HNCB&PaymentType=CREDIT&RespondCode=00&Auth=115468&Card6No=400022&Card4No=1111&Exp=2609" \
        "&AuthBank=KGI&TokenUseStatus=0&InstFirst=0&InstEach=0&Inst=0&ECI=&PayTime=2023-09-27+14%3A21%3A59&PaymentMethod=CREDIT"
    }
  end
end

RSpec.configure { |config| config.include NewebPayHelpers }
