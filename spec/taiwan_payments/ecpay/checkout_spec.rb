# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::Checkout do
  let(:required) do
    {order_no: "ORD1001", amount: 1200, description: "Order 1001", items: ["Widget x2", "Shipping"],
     return_url: "https://shop.example/webhooks/ecpay", trade_date: Time.utc(2026, 12, 3, 4, 5, 6)}
  end

  def params(**overrides)
    described_class.new(**required, **overrides).to_vendor_params
  end

  def validation_error(**overrides)
    described_class.new(**required, **overrides)
    nil
  rescue TaiwanPayments::ValidationError => error
    error
  end

  it "builds the required AioCheckOut parameters as strings" do
    expect(params).to eq(
      "MerchantTradeNo" => "ORD1001",
      "MerchantTradeDate" => "2026/12/03 12:05:06",
      "PaymentType" => "aio",
      "TotalAmount" => "1200",
      "TradeDesc" => "Order 1001",
      "ItemName" => "Widget x2#Shipping",
      "ReturnURL" => "https://shop.example/webhooks/ecpay",
      "ChoosePayment" => "ALL",
      "EncryptType" => "1"
    )
  end

  it "renders the trade date in Taiwan time regardless of the server's zone" do
    expect(params(trade_date: Time.new(2026, 12, 31, 20, 0, 0, "-05:00"))["MerchantTradeDate"]).to eq("2027/01/01 09:00:00")
  end

  it "accepts a single item given as a string" do
    expect(params(items: "Annual plan")["ItemName"]).to eq("Annual plan")
  end

  it "omits every optional parameter that was not given" do
    expect(params.keys).not_to include("Language", "IgnorePayment", "CustomField1", "NeedExtraPaidInfo", "Redeem", "OrderResultURL")
  end

  describe "optional parameters" do
    it "maps each keyword to its vendor field" do
      result = params(
        payment_method: :credit, sub_method: "TAISHIN", ignore_methods: %i[atm cvs],
        order_result_url: "https://shop.example/orders/1/result", client_back_url: "https://shop.example/orders/1",
        payment_info_url: "https://shop.example/webhooks/ecpay/code", client_redirect_url: "https://shop.example/orders/1/code",
        item_url: "https://shop.example/widgets", remark: "gift", store_id: "S01", language: :en, extra_paid_info: true,
        custom_fields: ["user-42", "", "campaign"], atm_expire_days: 5, store_expire: 4320,
        store_descriptions: ["Line 1", "Line 2"], installments: [3, 6, 12], redeem: true, union_pay: 2
      )

      expect(result).to include(
        "ChoosePayment" => "Credit", "ChooseSubPayment" => "TAISHIN", "IgnorePayment" => "ATM#CVS",
        "OrderResultURL" => "https://shop.example/orders/1/result", "ClientBackURL" => "https://shop.example/orders/1",
        "PaymentInfoURL" => "https://shop.example/webhooks/ecpay/code", "ClientRedirectURL" => "https://shop.example/orders/1/code",
        "ItemURL" => "https://shop.example/widgets", "Remark" => "gift", "StoreID" => "S01", "Language" => "ENG",
        "NeedExtraPaidInfo" => "Y", "CustomField1" => "user-42", "CustomField3" => "campaign",
        "ExpireDate" => "5", "StoreExpireDate" => "4320", "Desc_1" => "Line 1", "Desc_2" => "Line 2",
        "CreditInstallment" => "3,6,12", "Redeem" => "Y", "UnionPay" => "2"
      )
      expect(result).not_to have_key("CustomField2")
    end

    it "accepts languages as symbols, locale strings or ECPay codes" do
      expect(params(language: :ja)["Language"]).to eq("JPN")
      expect(params(language: "zh-CN")["Language"]).to eq("CHI")
      expect(params(language: "ko")["Language"]).to eq("KOR")
      expect(params(language: "ENG")["Language"]).to eq("ENG")
      expect(validation_error(language: :fr).message).to include("language (Language) must be one of")
    end

    it "lets `extra` pass raw vendor parameters through, overriding modelled ones" do
      result = params(extra: {"PeriodAmount" => 1200, :PeriodType => "M", "ChoosePayment" => "Credit"})

      expect(result).to include("PeriodAmount" => "1200", "PeriodType" => "M", "ChoosePayment" => "Credit")
    end
  end

  describe "validation" do
    it "requires an alphanumeric order number of at most 20 characters" do
      ["", nil, "ORD-1001", "ORD_1001", "訂單1", "A" * 21, "ORD 1"].each do |order_no|
        error = validation_error(order_no: order_no)

        expect(error&.field).to eq(:order_no), "expected #{order_no.inspect} to be rejected"
        expect(error.message).to include("order_no (MerchantTradeNo) must be 1-20 letters or digits")
      end
      expect(validation_error(order_no: "A" * 20)).to be_nil
    end

    it "requires a positive whole-TWD amount" do
      expect(validation_error(amount: 99.5).field).to eq(:amount)
      expect(validation_error(amount: 0).field).to eq(:amount)
      expect(params(amount: "250")["TotalAmount"]).to eq("250")
    end

    it "requires a description and at least one item" do
      expect(validation_error(description: " ").field).to eq(:description)
      expect(validation_error(items: []).field).to eq(:items)
      expect(validation_error(items: [""]).field).to eq(:items)
    end

    it "requires http(s) URLs" do
      expect(validation_error(return_url: "shop.example/hook").field).to eq(:return_url)
      expect(validation_error(client_back_url: "javascript:alert(1)").field).to eq(:client_back_url)
      expect(validation_error(payment_info_url: "ftp://x").message).to include("payment_info_url (PaymentInfoURL)")
    end

    it "refuses to use one URL for both the webhook and the browser result" do
      error = validation_error(order_result_url: required[:return_url])

      expect(error.field).to eq(:order_result_url)
      expect(error.message_zh).to include("不可與 return_url (ReturnURL) 相同")
    end

    it "rejects unknown payment methods, including in ignore_methods" do
      expect(validation_error(payment_method: :paypal).field).to eq(:payment_method)
      expect(validation_error(ignore_methods: [:atm, :venmo]).field).to eq(:ignore_methods)
    end

    it "limits custom fields to four values of 50 characters" do
      expect(validation_error(custom_fields: %w[a b c d e]).message).to include("at most 4 values")
      expect(validation_error(custom_fields: ["x" * 51]).message).to include("custom_fields (CustomField1) must be at most 50")
      expect(validation_error(custom_fields: ["x" * 50])).to be_nil
    end

    it "limits kiosk descriptions to four values of 20 characters" do
      expect(validation_error(store_descriptions: ["x" * 21]).message).to include("(Desc_1)")
    end
  end

  describe "over-long display text" do
    it "shortens item names to 400 bytes without splitting a character" do
      item_name = params(items: ["烏龍茶禮盒"] * 40)["ItemName"]

      expect(item_name.bytesize).to be <= 400
      expect(item_name).to be_valid_encoding
      expect(item_name).to start_with("烏龍茶禮盒#烏龍茶禮盒")
      expect(item_name.bytesize).to be > 396
    end

    it "shortens the description to 200 bytes" do
      description = params(description: "促銷" * 60)["TradeDesc"]

      expect(description.bytesize).to be <= 200
      expect(description).to be_valid_encoding
    end

    it "leaves text within the limit untouched" do
      expect(params(items: ["a" * 400])["ItemName"]).to eq("a" * 400)
    end
  end
end
