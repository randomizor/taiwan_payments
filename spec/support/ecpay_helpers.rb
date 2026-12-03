# frozen_string_literal: true

module ECPayHelpers
  PAYMENT_HOST = "https://payment-stage.ecpay.com.tw"
  INVOICE_HOST = "https://einvoice-stage.ecpay.com.tw"

  def payment_client(**options)
    TaiwanPayments::ECPay::PaymentClient.sandbox(**options)
  end

  def invoice_client(**options)
    TaiwanPayments::ECPay::InvoiceClient.sandbox(**options)
  end

  # A recorded stage response; see spec/fixtures/README.md.
  def invoice_fixture(name)
    fixture("ecpay/invoice/#{name}.json")
  end

  # Parameters and expected signature from ECPay's CheckMacValue documentation.
  def official_check_mac_vector
    {
      params: {
        "TradeDesc" => "促銷方案", "PaymentType" => "aio", "MerchantTradeDate" => "2023/03/12 15:30:23",
        "MerchantTradeNo" => "ecpay20230312153023", "MerchantID" => "3002607",
        "ReturnURL" => "https://www.ecpay.com.tw/receive.php", "ItemName" => "Apple iphone 15",
        "TotalAmount" => "30000", "ChoosePayment" => "ALL", "EncryptType" => "1"
      },
      hash_key: "pwFHCqoQZGmho4w6",
      hash_iv: "EkRm7iFT261dpevs",
      expected: "6C51C9E6888DE861FD62FB1DD17029FC742634498FD813DC43D4243B5685B840"
    }
  end
end

RSpec.configure { |config| config.include ECPayHelpers }
