# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::PaymentClient do
  subject(:client) { payment_client }

  let(:keys) { {hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs"} }
  let(:query_url) { "#{ECPayHelpers::PAYMENT_HOST}/Cashier/QueryTradeInfo/V5" }
  let(:action_url) { "#{ECPayHelpers::PAYMENT_HOST}/CreditDetail/DoAction" }

  def sent_fields(request)
    TaiwanPayments::PhpCompat.parse_query(request.body)
  end

  describe "construction" do
    it "requires an explicit environment" do
      expect { described_class.new(merchant_id: "1", hash_key: "k", hash_iv: "i") }.to raise_error(ArgumentError, /env/)
      expect { described_class.new(merchant_id: "1", hash_key: "k", hash_iv: "i", env: :nope) }.to raise_error(TaiwanPayments::ConfigurationError)
    end

    it "requires all three credentials" do
      expect { described_class.new(merchant_id: "1", hash_key: "", hash_iv: "i", env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "hash_key is required")
    end

    it "is immutable and hides keys from inspect" do
      expect(client).to be_frozen
      expect(client.inspect).to eq('#<TaiwanPayments::ECPay::PaymentClient merchant_id="3002607" env=:sandbox>')
    end

    it "offers ECPay's public test merchant" do
      expect(described_class.sandbox).to have_attributes(env: :sandbox)
      expect(described_class.sandbox.credentials.merchant_id).to eq("3002607")
    end
  end

  describe "#checkout" do
    let(:order) do
      {order_no: "ecpay20230312153023", amount: 30_000, description: "促銷方案", items: ["Apple iphone 15"],
       return_url: "https://www.ecpay.com.tw/receive.php", trade_date: Time.new(2023, 3, 12, 15, 30, 23, "+08:00")}
    end

    it "produces exactly the request, and signature, in ECPay's documentation" do
      form = client.checkout(**order)

      expect(form.action_url).to eq("https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5")
      expect(form.http_method).to eq("post")
      expect(form.fields).to eq(official_check_mac_vector[:params].merge("CheckMacValue" => official_check_mac_vector[:expected]))
    end

    it "posts to the production host in production" do
      production = described_class.new(**described_class::SANDBOX_CREDENTIALS, env: :production)

      expect(production.checkout(**order).action_url).to eq("https://payment.ecpay.com.tw/Cashier/AioCheckOut/V5")
    end

    it "signs the platform ID for platform merchants" do
      form = payment_client(platform_id: "3002599").checkout(**order)

      expect(form.fields["PlatformID"]).to eq("3002599")
      expect(TaiwanPayments::ECPay::CheckMacValue.valid?(form.fields, **keys)).to be(true)
    end

    it "signs optional parameters too" do
      form = client.checkout(**order, payment_method: :atm, atm_expire_days: 3, custom_fields: ["a+b c&d"], language: :en)

      expect(form.fields).to include("ChoosePayment" => "ATM", "ExpireDate" => "3", "CustomField1" => "a+b c&d", "Language" => "ENG")
      expect(TaiwanPayments::ECPay::CheckMacValue.valid?(form.fields, **keys)).to be(true)
    end

    it "validates before building anything" do
      expect { client.checkout(**order, amount: 0) }.to raise_error(TaiwanPayments::ValidationError)
    end

    it "makes no network request" do
      client.checkout(**order)

      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end
  end

  describe "#notification" do
    let(:params) { TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200) }

    it "returns a typed notification for a correctly signed payload" do
      expect(client.notification(params)).to have_attributes(order_no: "ORD1001", amount: 1200, paid?: true)
    end

    it "accepts symbol keys" do
      expect(client.notification(params.transform_keys(&:to_sym))).to be_paid
    end

    it "accepts Rails-style parameter objects and ignores the routing keys Rails adds" do
      rails_params = Class.new do
        def initialize(hash) = @hash = hash

        def to_unsafe_h = @hash.merge("controller" => "webhooks/ecpay", "action" => "create")
      end.new(params)

      expect(client.notification(rails_params)).to be_paid
      expect(client.notification(rails_params).raw).not_to include("controller", "action")
    end

    it "rejects a payload whose amount was changed" do
      expect { client.notification(params.merge("TradeAmt" => "1")) }
        .to raise_error(TaiwanPayments::SignatureError, "ECPay notification failed CheckMacValue verification")
    end

    it "rejects a payload flipped from simulated to real" do
      simulated = TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200, simulated: true)

      expect { client.notification(simulated.merge("SimulatePaid" => "0")) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "rejects a payload signed for another merchant" do
      other = described_class.new(merchant_id: "3002607", hash_key: "otherotherother1", hash_iv: "otherotherother2", env: :sandbox)

      expect { other.notification(params) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "rejects unsigned, empty and nonsense input" do
      [params.except("CheckMacValue"), {}, {"CheckMacValue" => ""}, {"RtnCode" => "1"}].each do |payload|
        expect { client.notification(payload) }.to raise_error(TaiwanPayments::SignatureError)
      end
    end

    it "verifies payment code notifications, whose vAccount field starts lowercase" do
      atm = TaiwanPayments::Testing.ecpay_payment_code_notification(client, order_no: "ORD1001", amount: 1200, payment_method: :atm)

      expect(client.notification(atm).payment_instructions.virtual_account).to eq("5219111811417485")
    end

    it "verifies notifications carrying the lowercase extra-info fields" do
      extra = TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200,
        card4no: "2222", card6no: "431195", auth_code: "777777", gwsr: "12345678", eci: "5", stage: "0", red_dan: "0")

      expect(client.notification(extra)["card4no"]).to eq("2222")
    end

    it "reports the failure in Chinese when asked" do
      TaiwanPayments.locale = :zh_tw

      expect { client.notification({}) }.to raise_error(TaiwanPayments::SignatureError, "綠界通知的 CheckMacValue 驗證失敗")
    end
  end

  describe "#query" do
    it "sends a signed, timestamped request for the order" do
      stub = stub_request(:post, query_url).to_return(body: fixture("ecpay/payment/query_unpaid.txt"))

      client.query(order_no: "TWP1796291299")

      expect(stub.with { |request|
        fields = sent_fields(request)
        expect(fields.keys).to contain_exactly("MerchantID", "MerchantTradeNo", "TimeStamp", "CheckMacValue")
        expect(fields).to include("MerchantID" => "3002607", "MerchantTradeNo" => "TWP1796291299")
        expect(fields["TimeStamp"].to_i).to be_within(5).of(Time.now.to_i)
        expect(TaiwanPayments::ECPay::CheckMacValue.valid?(fields, **keys)).to be(true)
      }).to have_been_requested
    end

    it "returns the trade from a real stage response" do
      stub_request(:post, query_url).to_return(body: fixture("ecpay/payment/query_unpaid.txt"))

      expect(client.query(order_no: "TWP1796291299")).to have_attributes(status: :unpaid, amount: 100, trade_no: "2612031748193837")
    end

    it "returns a paid trade" do
      stub_request(:post, query_url).to_return(body: TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500))

      expect(client.query(order_no: "ORD1")).to have_attributes(paid?: true, amount: 500, order_no: "ORD1")
    end

    it "verifies a response whose item name contains an ampersand" do
      body = TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500, ItemName: "Salt & Pepper#Tea")
      stub_request(:post, query_url).to_return(body: body)

      expect(client.query(order_no: "ORD1").item_name).to eq("Salt & Pepper#Tea")
    end

    it "returns nil when ECPay has no trade for the order (real stage response)" do
      stub_request(:post, query_url).to_return(body: fixture("ecpay/payment/query_not_found.txt"))

      expect(client.query(order_no: "NOPE1796291302")).to be_nil
    end

    it "raises a translated error for a stale timestamp (real stage response)" do
      stub_request(:post, query_url).to_return(body: fixture("ecpay/payment/query_stale_timestamp.txt"))

      expect { client.query(order_no: "TWP1796291299") }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error.code).to eq("10200084")
        expect(error.provider).to eq("ECPay")
        expect(error.message).to include("outside ECPay's 3-minute window")
        expect(error.raw).to include("TradeStatus" => "10200084")
      }
    end

    it "explains wrong keys instead of failing on the response signature (real stage response, HTTP 500)" do
      wrong_keys = described_class.new(merchant_id: "3002607", hash_key: "wrongwrongwrong1", hash_iv: "wrongwrongwrong2", env: :sandbox)
      stub_request(:post, query_url).to_return(status: 500, body: fixture("ecpay/payment/query_bad_check_mac_value.txt"))

      expect { wrong_keys.query(order_no: "TWP1796291299") }
        .to raise_error(TaiwanPayments::ApiError, /10200073: CheckMacValue verification failed\. Check hash_key and hash_iv/)
    end

    it "rejects a trade whose status was altered in transit" do
      forged = fixture("ecpay/payment/query_unpaid.txt").sub("TradeStatus=0", "TradeStatus=1")
      stub_request(:post, query_url).to_return(body: forged)

      expect { client.query(order_no: "TWP1796291299") }
        .to raise_error(TaiwanPayments::SignatureError, "ECPay response failed CheckMacValue verification")
    end

    it "rejects a trade response with no signature" do
      stub_request(:post, query_url).to_return(body: "MerchantTradeNo=ORD1&TradeNo=123&TradeAmt=500&TradeStatus=1")

      expect { client.query(order_no: "ORD1") }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "raises RateLimitedError on HTTP 403 so callers can back off" do
      stub_request(:post, query_url).to_return(status: 403, body: "Forbidden")

      expect { client.query(order_no: "ORD1") }.to raise_error(TaiwanPayments::RateLimitedError) { |error|
        expect(error.status).to eq(403)
        expect(error.message).to include("wait about 30 minutes")
        expect(error).to be_a(TaiwanPayments::TransportError)
      }
    end

    it "raises HttpError for a body that is not a query response" do
      stub_request(:post, query_url).to_return(status: 502, body: "<html>Bad Gateway</html>")

      expect { client.query(order_no: "ORD1") }.to raise_error(TaiwanPayments::HttpError) { |error|
        expect(error.status).to eq(502)
        expect(error.body).to include("Bad Gateway")
      }
    end

    it "raises TransportError when ECPay cannot be reached" do
      stub_request(:post, query_url).to_timeout

      expect { client.query(order_no: "ORD1") }.to raise_error(TaiwanPayments::TransportError)
    end

    it "queries the production host in production" do
      production = described_class.new(**described_class::SANDBOX_CREDENTIALS, env: :production)
      stub = stub_request(:post, "https://payment.ecpay.com.tw/Cashier/QueryTradeInfo/V5").to_return(body: fixture("ecpay/payment/query_not_found.txt"))

      production.query(order_no: "ORD1")

      expect(stub).to have_been_requested
    end
  end

  describe "credit card actions" do
    let(:success_body) { "MerchantID=3002607&MerchantTradeNo=ORD1&TradeNo=2612031748193837&RtnCode=1&RtnMsg=" }

    {capture: "C", refund: "R", cancel_capture: "E", void_authorization: "N"}.each do |method, action_code|
      it "##{method} sends Action=#{action_code}, signed" do
        stub = stub_request(:post, action_url).to_return(body: success_body)

        result = client.public_send(method, order_no: "ORD1", trade_no: "2612031748193837", amount: 500)

        expect(stub.with { |request|
          fields = sent_fields(request)
          expect(fields).to include("MerchantID" => "3002607", "MerchantTradeNo" => "ORD1", "TradeNo" => "2612031748193837",
            "Action" => action_code, "TotalAmount" => "500")
          expect(TaiwanPayments::ECPay::CheckMacValue.valid?(fields, **keys)).to be(true)
        }).to have_been_requested
        expect(result).to have_attributes(order_no: "ORD1", trade_no: "2612031748193837", message: "")
      end
    end

    it "raises ApiError with ECPay's message when the action is refused (real stage response)" do
      stub_request(:post, action_url).to_return(body: fixture("ecpay/payment/do_action_order_not_found.txt"))

      expect { client.refund(order_no: "TWP1796291299", trade_no: "2312011234567890", amount: 100) }
        .to raise_error(TaiwanPayments::ApiError) { |error|
          expect(error.code).to eq("0")
          expect(error.message_en).to eq("ECPay error 0: 訂單不存在")
          expect(error.message_zh).to eq("ECPay 錯誤 0：訂單不存在")
          expect(error.raw).to include("RtnMsg" => "訂單不存在")
        }
    end

    it "validates the amount and trade number before calling ECPay" do
      expect { client.refund(order_no: "ORD1", trade_no: "123", amount: 10.5) }.to raise_error(TaiwanPayments::ValidationError)
      expect { client.refund(order_no: "ORD1", trade_no: "", amount: 10) }.to raise_error(TaiwanPayments::ValidationError, /trade_no \(TradeNo\) is required/)
      expect(a_request(:post, action_url)).not_to have_been_made
    end

    it "raises HttpError for an unrecognisable response" do
      stub_request(:post, action_url).to_return(status: 500, body: "<html>Error</html>")

      expect { client.refund(order_no: "ORD1", trade_no: "123", amount: 10) }.to raise_error(TaiwanPayments::HttpError)
    end

    it "raises RateLimitedError on HTTP 403" do
      stub_request(:post, action_url).to_return(status: 403)

      expect { client.capture(order_no: "ORD1", trade_no: "123", amount: 10) }.to raise_error(TaiwanPayments::RateLimitedError)
    end
  end

  describe "instrumentation" do
    it "publishes each API call with the signature redacted" do
      events = []
      subscriber = TaiwanPayments::Instrumentation.subscribe { |name, payload| events << [name, payload] }
      stub_request(:post, query_url).to_return(body: fixture("ecpay/payment/query_not_found.txt"))

      client.query(order_no: "ORD1")

      expect(events.dig(0, 1)).to include(provider: "ECPay", operation: "query", status: 200)
      expect(events.dig(0, 1, :params)).to include("MerchantTradeNo" => "ORD1", "CheckMacValue" => "[REDACTED]")
    ensure
      TaiwanPayments::Instrumentation.unsubscribe(subscriber)
    end
  end
end
