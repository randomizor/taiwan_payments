# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::Checkout do
  let(:time) { Time.at(1_695_795_410) }
  let(:base) { {order_no: "ORD1001", amount: 1200, description: "Order 1001", timestamp: time} }

  def params(**overrides)
    described_class.new(**base, **overrides).to_vendor_params
  end

  describe "required parameters" do
    it "builds the smallest valid request, in the order of the manual's example" do
      expect(params.to_a).to eq([
        %w[RespondType JSON], %w[TimeStamp 1695795410], %w[Version 2.3], %w[MerchantOrderNo ORD1001], %w[Amt 1200],
        ["ItemDesc", "Order 1001"]
      ])
    end

    it "sends the Version NewebPay now requires, not the 2.0 of the manual's samples" do
      expect(params["Version"]).to eq("2.3")
    end

    it "returns every value as a String" do
      expect(params(payment_methods: [:credit], trade_limit: 300).values).to all(be_a(String))
    end

    it "uses the current time by default, within NewebPay's 120 second allowance" do
      stamp = described_class.new(**base.except(:timestamp)).to_vendor_params["TimeStamp"].to_i

      expect(stamp).to be_within(5).of(Time.now.to_i)
    end
  end

  describe "order number" do
    it "accepts letters, digits and underscores up to 30 characters" do
      expect(params(order_no: "Vanespl_ec_1695795410")["MerchantOrderNo"]).to eq("Vanespl_ec_1695795410")
      expect(params(order_no: "A" * 30)["MerchantOrderNo"]).to eq("A" * 30)
    end

    it "rejects what NewebPay would refuse with MPG01012" do
      ["", "A" * 31, "ORD-1001", "ORD 1001", "訂單1001", nil].each do |bad|
        expect { params(order_no: bad) }.to raise_error(TaiwanPayments::ValidationError, /order_no \(MerchantOrderNo\) must be 1-30 letters, digits or underscores/)
      end
    end
  end

  describe "amount" do
    it "accepts whole TWD as an Integer or a numeric String" do
      expect(params(amount: "30")["Amt"]).to eq("30")
    end

    it "rejects zero, negative and fractional amounts" do
      [0, -1, 10.5, "abc", nil].each do |bad|
        expect { params(amount: bad) }.to raise_error(TaiwanPayments::ValidationError, /amount \(Amt\)/)
      end
    end
  end

  describe "description" do
    it "is required" do
      expect { params(description: " ") }.to raise_error(TaiwanPayments::ValidationError, "description (ItemDesc) is required")
    end

    it "is cut to the 50 characters NewebPay allows, counting characters and not bytes" do
      expect(params(description: "茶" * 60)["ItemDesc"]).to eq("茶" * 50)
    end

    it "loses its line breaks, which the manual says break the payment page" do
      expect(params(description: "Oolong tea\r\n  two tins\n")["ItemDesc"]).to eq("Oolong tea two tins")
    end
  end

  describe "URLs" do
    let(:urls) do
      {notify_url: "https://shop.example/webhooks/newebpay", return_url: "https://shop.example/orders/1/paid",
       customer_url: "https://shop.example/orders/1/code", client_back_url: "https://shop.example/cart"}
    end

    it "maps each to its vendor parameter" do
      expect(params(**urls)).to include(
        "NotifyURL" => "https://shop.example/webhooks/newebpay", "ReturnURL" => "https://shop.example/orders/1/paid",
        "CustomerURL" => "https://shop.example/orders/1/code", "ClientBackURL" => "https://shop.example/cart"
      )
    end

    it "requires none of them, since a merchant can set them in NewebPay's back office" do
      expect(params.keys & %w[NotifyURL ReturnURL CustomerURL ClientBackURL]).to eq([])
    end

    it "rejects a value that is not an http(s) URL, or is over 200 characters" do
      expect { params(notify_url: "shop.example/hook") }.to raise_error(TaiwanPayments::ValidationError, /notify_url \(NotifyURL\) must be an http\(s\) URL/)
      expect { params(return_url: "https://shop.example/#{"a" * 200}") }.to raise_error(TaiwanPayments::ValidationError, /return_url \(ReturnURL\) must be at most 200/)
    end

    # NewebPay posts the same payload to both, so one endpoint would handle
    # every payment twice. The manual warns against it.
    it "refuses the same address for the webhook and the browser's return" do
      expect { params(notify_url: urls[:notify_url], return_url: urls[:notify_url]) }
        .to raise_error(TaiwanPayments::ValidationError, "return_url (ReturnURL) must differ from notify_url (NotifyURL)") { |error|
          expect(error.field).to eq(:return_url)
          expect(error.message_zh).to include("不可與 notify_url (NotifyURL) 相同")
        }
    end

    it "allows a return address on its own" do
      expect(params(return_url: urls[:return_url])).to include("ReturnURL" => urls[:return_url])
    end
  end

  describe "payment methods" do
    it "sends no switch by default, leaving the choice to the merchant's back-office settings" do
      expect(params.keys & TaiwanPayments::NewebPay::PaymentMethods::SWITCHES.values).to eq([])
    end

    it "switches on each method asked for" do
      expect(params(payment_methods: %i[credit atm cvs google_pay])).to include("CREDIT" => "1", "VACC" => "1", "CVS" => "1", "ANDROIDPAY" => "1")
    end

    it "accepts a single method" do
      expect(params(payment_methods: :line_pay)).to include("LINEPAY" => "1")
    end

    it "rejects an unknown method before anything is built" do
      expect { params(payment_methods: %i[credit paypal]) }.to raise_error(TaiwanPayments::ValidationError, /payment_methods/)
    end
  end

  describe "instalments" do
    it "joins the offered terms with commas" do
      expect(params(installments: [3, 6, 12])["InstFlag"]).to eq("3,6,12")
      expect(params(installments: "24")["InstFlag"]).to eq("24")
    end

    it "sends 1 for every term the merchant has" do
      expect(params(installments: :all)["InstFlag"]).to eq("1")
      expect(params(installments: "all")["InstFlag"]).to eq("1")
    end

    it "sends nothing when there are none" do
      expect(params).not_to have_key("InstFlag")
      expect(params(installments: [])).not_to have_key("InstFlag")
    end

    it "rejects a term NewebPay does not offer" do
      expect { params(installments: [3, 5]) }.to raise_error(TaiwanPayments::ValidationError, /installments \(InstFlag\) must be one of 3, 6, 8, 12, 18, 24, 30 \(got 5\)/)
      expect { params(installments: ["six"]) }.to raise_error(TaiwanPayments::ValidationError, /got "six"/)
    end
  end

  describe "optional settings" do
    it "leaves every one of them out unless asked for" do
      expect(params.size).to eq(6)
    end

    it "maps the payer's email and whether they may change it" do
      expect(params(email: "buyer@example.com", email_editable: false)).to include("Email" => "buyer@example.com", "EmailModify" => "0")
      expect(params(email: "buyer@example.com", email_editable: true)).to include("EmailModify" => "1")
      expect(params(email: "buyer@example.com")).not_to have_key("EmailModify")
    end

    it "rejects an email longer than NewebPay stores" do
      expect { params(email: "#{"a" * 50}@example.com") }.to raise_error(TaiwanPayments::ValidationError, /email \(Email\) must be at most 50/)
    end

    it "maps languages to NewebPay's codes, which differ from the usual ones for Japanese" do
      expect(params(language: :en)["LangType"]).to eq("en")
      expect(params(language: :ja)["LangType"]).to eq("jp")
      expect(params(language: "jp")["LangType"]).to eq("jp")
      expect(params(language: "zh-TW")["LangType"]).to eq("zh-tw")
      expect(params(language: :zh_tw)["LangType"]).to eq("zh-tw")
    end

    it "rejects a language NewebPay's page does not have" do
      expect { params(language: :ko) }.to raise_error(TaiwanPayments::ValidationError, /language \(LangType\) must be one of :en, :ja, :zh_tw/)
    end

    it "formats the payment deadline as yyyymmdd in Taiwan time" do
      expect(params(expires_on: Time.utc(2026, 12, 9, 20, 0, 0))["ExpireDate"]).to eq("20261210")
      expect(params(expires_on: Date.new(2026, 12, 10))["ExpireDate"]).to eq("20261210")
      expect(params(expires_on: "2026-12-10")["ExpireDate"]).to eq("20261210")
      expect(params(expires_on: "20261210")["ExpireDate"]).to eq("20261210")
    end

    it "maps the remaining settings" do
      expect(params(trade_limit: 300, comment: "Leave at the door", three_d_secure: true, redeem: true))
        .to include("TradeLimit" => "300", "OrderComment" => "Leave at the door", "P3D" => "1", "CreditRed" => "1")
    end

    it "rejects a comment longer than 300 characters" do
      expect { params(comment: "a" * 301) }.to raise_error(TaiwanPayments::ValidationError, /comment \(OrderComment\) must be at most 300/)
    end
  end

  describe "extra" do
    it "passes raw vendor parameters through for anything not modelled" do
      expect(params(extra: {"CVSCOM" => 2, :LgsType => "C2C"})).to include("CVSCOM" => "2", "LgsType" => "C2C")
    end

    # NewebPay takes whatever arrives in fields such as TokenTerm at its
    # word, so a value the caller did not have must not be sent as a blank.
    it "leaves out an extra whose value is nil, without removing what the gem sends" do
      built = params(extra: {"TokenTerm" => nil, "Version" => nil})

      expect(built).not_to have_key("TokenTerm")
      expect(built["Version"]).to eq("2.3")
    end

    # The manual gives no format for AES-GCM, so the gem could not read the
    # callbacks that such an order leads to.
    it "refuses EncryptType 1, which asks NewebPay for AES-GCM" do
      [{"EncryptType" => 1}, {"EncryptType" => "1"}, {EncryptType: 1}].each do |extra|
        expect { params(extra: extra) }.to raise_error(TaiwanPayments::ValidationError) { |error|
          expect(error.field).to eq(:extra)
          expect(error.message).to match(/extra \(EncryptType\) must be 0 or left out: AES-GCM \(EncryptType=1\) is not supported/)
          expect(error.message_zh).to include("尚未支援 AES-GCM")
          expect(error.message_ja).to include("AES-GCM（EncryptType=1）には未対応")
        }
      end
    end

    it "refuses an EncryptType that NewebPay does not define, quoting it" do
      expect { params(extra: {"EncryptType" => "GCM"}) }.to raise_error(TaiwanPayments::ValidationError, /\(got "GCM"\)/)
    end

    it "accepts EncryptType 0 or no value, which both mean the AES-CBC the gem uses" do
      expect(params(extra: {"EncryptType" => 0})).to include("EncryptType" => "0")
      expect(params(extra: {"EncryptType" => nil})).not_to have_key("EncryptType")
    end

    it "overrides what the gem would send, keeping the parameter's place" do
      overridden = params(extra: {"RespondType" => "String", "Version" => "2.0"})

      expect(overridden.keys.first(3)).to eq(%w[RespondType TimeStamp Version])
      expect(overridden).to include("RespondType" => "String", "Version" => "2.0")
    end
  end
end
