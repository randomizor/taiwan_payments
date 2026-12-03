# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::PaymentClient do
  subject(:client) { newebpay_client }

  let(:testing) { TaiwanPayments::Testing }
  let(:query_url) { "#{NewebPayHelpers::HOST}/API/QueryTradeInfo" }
  let(:close_url) { "#{NewebPayHelpers::HOST}/API/CreditCard/Close" }
  let(:cancel_url) { "#{NewebPayHelpers::HOST}/API/CreditCard/Cancel" }
  let(:wallet_refund_url) { "#{NewebPayHelpers::HOST}/API/EWallet/refund" }
  let(:other_merchant) do
    described_class.new(merchant_id: "MS127874575", hash_key: "0123456789abcdef0123456789abcdef", hash_iv: "fedcba9876543210", env: :sandbox)
  end

  def form(request)
    TaiwanPayments::PhpCompat.parse_query(request.body)
  end

  describe "construction" do
    it "requires an explicit environment" do
      expect { described_class.new(**NewebPayHelpers::MANUAL_CREDENTIALS) }.to raise_error(ArgumentError, /env/)
      expect { described_class.new(**NewebPayHelpers::MANUAL_CREDENTIALS, env: :nope) }.to raise_error(TaiwanPayments::ConfigurationError)
    end

    it "requires all three credentials" do
      expect { described_class.new(merchant_id: "", hash_key: "k" * 32, hash_iv: "i" * 16, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "merchant_id is required")
    end

    # A wrong-sized key otherwise fails inside OpenSSL at the first checkout.
    it "rejects keys of the wrong size, which are usually ECPay's or a bad paste" do
      expect { described_class.new(merchant_id: "MS1", hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs", env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "hash_key must be 32 characters for NewebPay (got 16)") { |error|
          expect(error.message_zh).to eq("藍新金流的 hash_key 必須為 32 個字元（目前 16）")
        }
      expect { described_class.new(merchant_id: "MS1", hash_key: "k" * 32, hash_iv: "i" * 17, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "hash_iv must be 16 characters for NewebPay (got 17)")
    end

    it "is immutable and hides keys from inspect" do
      expect(client).to be_frozen
      expect(client.inspect).to eq('#<TaiwanPayments::NewebPay::PaymentClient merchant_id="MS127874575" env=:sandbox>')
    end

    it "has no shared test merchant to offer" do
      expect(described_class).not_to respond_to(:sandbox)
    end
  end

  describe "#checkout" do
    let(:order) { {order_no: "ORD1001", amount: 1200, description: "Order 1001", notify_url: "https://shop.example/webhooks/newebpay"} }

    it "produces exactly the TradeInfo and TradeSha printed in NewebPay's manual" do
      vector = manual_checkout_vector
      form = client.checkout(order_no: "Vanespl_ec_1695795410", amount: 30, description: "test", timestamp: Time.at(1_695_795_410),
        notify_url: vector[:params]["NotifyURL"], extra: {"RespondType" => "String", "Version" => "2.0"})

      expect(form.fields).to eq("MerchantID" => "MS127874575", "TradeInfo" => vector[:trade_info], "TradeSha" => vector[:trade_sha], "Version" => "2.0")
    end

    it "posts to the test payment page" do
      form = client.checkout(**order)

      expect(form.action_url).to eq("https://ccore.newebpay.com/MPG/mpg_gateway")
      expect(form.http_method).to eq("post")
    end

    it "posts to the production host in production" do
      production = described_class.new(**NewebPayHelpers::MANUAL_CREDENTIALS, env: :production)

      expect(production.checkout(**order).action_url).to eq("https://core.newebpay.com/MPG/mpg_gateway")
    end

    it "sends four fields, with everything else inside the encrypted TradeInfo" do
      form = client.checkout(**order, payment_methods: %i[credit atm], email: "buyer@example.com")
      sent = TaiwanPayments::PhpCompat.parse_query(client.decrypt(form.fields["TradeInfo"]))

      expect(form.fields.keys).to eq(%w[MerchantID TradeInfo TradeSha Version])
      expect(form.fields).to include("MerchantID" => "MS127874575", "Version" => "2.3")
      expect(sent).to include("MerchantID" => "MS127874575", "RespondType" => "JSON", "Version" => "2.3", "MerchantOrderNo" => "ORD1001",
        "Amt" => "1200", "ItemDesc" => "Order 1001", "NotifyURL" => "https://shop.example/webhooks/newebpay", "CREDIT" => "1",
        "VACC" => "1", "Email" => "buyer@example.com")
    end

    it "signs the TradeInfo it sends" do
      form = client.checkout(**order)

      expect(form.fields["TradeSha"]).to eq(client.trade_sha(form.fields["TradeInfo"]))
      expect(form.fields["TradeSha"]).to match(/\A[0-9A-F]{64}\z/)
    end

    it "validates before building anything" do
      expect { client.checkout(**order, amount: 0) }.to raise_error(TaiwanPayments::ValidationError)
    end
  end

  describe "#notification" do
    let(:params) { testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200) }

    it "verifies and decrypts the callback printed in NewebPay's manual" do
      notification = client.notification(manual_notification_vector[:params])

      expect(notification).to be_a(TaiwanPayments::NewebPay::PaymentNotification)
      expect(notification).to have_attributes(order_no: "Vanespl_ec_1695795668", amount: 30, paid?: true)
    end

    it "reads a JSON callback, the format the gem's checkout asks for" do
      expect(client.notification(params)).to have_attributes(order_no: "ORD1001", amount: 1200, paid?: true)
    end

    it "accepts symbol keys and Rails parameters, ignoring what the router adds" do
      rails_like = Struct.new(:to_unsafe_h).new(params.merge("controller" => "webhooks", "action" => "newebpay"))

      expect(client.notification(params.transform_keys(&:to_sym)).order_no).to eq("ORD1001")
      expect(client.notification(rails_like).order_no).to eq("ORD1001")
    end

    it "raises SignatureError when TradeSha does not match" do
      expect { client.notification(params.merge("TradeSha" => "0" * 64)) }
        .to raise_error(TaiwanPayments::SignatureError, "NewebPay notification failed TradeSha verification") { |error|
          expect(error.message_zh).to eq("藍新金流通知的 TradeSha 驗證失敗")
        }
    end

    it "raises SignatureError when TradeInfo was altered" do
      tampered = params.merge("TradeInfo" => params["TradeInfo"].sub(/.\z/) { |last| (last == "0") ? "1" : "0" })

      expect { client.notification(tampered) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "raises SignatureError for a callback signed with another merchant's keys" do
      forged = testing.newebpay_payment_notification(other_merchant, order_no: "ORD1001", amount: 1200)

      expect { client.notification(forged) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "raises SignatureError when the fields are missing altogether" do
      expect { client.notification({}) }.to raise_error(TaiwanPayments::SignatureError)
      expect { client.notification("Status" => "SUCCESS", "TradeInfo" => params["TradeInfo"]) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "accepts a TradeSha in lower case" do
      expect(client.notification(params.merge("TradeSha" => params["TradeSha"].downcase)).order_no).to eq("ORD1001")
    end

    # The outer Status is not signed. Only what is inside TradeInfo counts.
    it "takes the status from inside TradeInfo, not from the unsigned envelope" do
      failed = testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200, paid: false)

      expect(client.notification(failed.merge("Status" => "SUCCESS"))).to have_attributes(paid?: false, status_code: "MPG03009")
    end

    it "refuses AES-GCM callbacks with an explanation, before trying to read them" do
      expect { client.notification(params.merge("EncryptType" => "1")) }
        .to raise_error(TaiwanPayments::DecryptionError, /EncryptType=1 \(AES-GCM\), which is not supported/)
    end

    it "reads a callback that says EncryptType=0" do
      expect(client.notification(params.merge("EncryptType" => "0")).order_no).to eq("ORD1001")
    end

    it "raises DecryptionError for correctly signed data that is not a NewebPay result" do
      trade_info = client.encrypt("hello=world")

      expect { client.notification("TradeInfo" => trade_info, "TradeSha" => client.trade_sha(trade_info)) }
        .to raise_error(TaiwanPayments::DecryptionError, /has no Status field/)
    end

    it "raises DecryptionError for correctly signed data that does not decrypt" do
      trade_info = "ab" * 16

      expect { client.notification("TradeInfo" => trade_info, "TradeSha" => client.trade_sha(trade_info)) }
        .to raise_error(TaiwanPayments::DecryptionError, /check hash_key and hash_iv/)
    end
  end

  describe "#query" do
    let(:paid_at) { Time.new(2026, 12, 3, 17, 50, 0, "+08:00") }

    it "sends a plain form with a CheckValue over the amount, merchant and order" do
      stub = stub_request(:post, query_url).to_return(body: testing.newebpay_trade_query_body(client, order_no: "ORD1001", amount: 1200))

      client.query(order_no: "ORD1001", amount: 1200)

      expect(stub.with { |request|
        sent = form(request)
        expect(sent.keys).to eq(%w[MerchantID Version RespondType TimeStamp MerchantOrderNo Amt CheckValue])
        expect(sent).to include("MerchantID" => "MS127874575", "Version" => "1.3", "RespondType" => "JSON", "MerchantOrderNo" => "ORD1001", "Amt" => "1200")
        expect(sent["TimeStamp"].to_i).to be_within(5).of(Time.now.to_i)
        expect(sent["CheckValue"]).to eq(TaiwanPayments::NewebPay::Signature.check_value(sent, **newebpay_keys))
      }).to have_been_requested
    end

    it "returns the trade" do
      stub_request(:post, query_url).to_return(body: testing.newebpay_trade_query_body(client, order_no: "ORD1001", amount: 1200, paid_at: paid_at))

      expect(client.query(order_no: "ORD1001", amount: 1200)).to have_attributes(
        order_no: "ORD1001", amount: 1200, status: :paid, paid?: true, paid_at: paid_at, payment_method: :credit, refundable_amount: 1200
      )
    end

    it "reads the response printed in NewebPay's manual, whose CheckCode verifies" do
      stub_request(:post, query_url).to_return(body: fixture("newebpay/manual/query_response.json"))

      expect(client.query(order_no: "Vanespl_ec_1695795668", amount: 30)).to have_attributes(trade_no: "23092714215835071", status: :paid)
    end

    %i[unpaid failed cancelled refunded].each do |status|
      it "reports an order that is #{status}" do
        stub_request(:post, query_url).to_return(body: testing.newebpay_trade_query_body(client, order_no: "ORD1001", amount: 1200, status: status))

        expect(client.query(order_no: "ORD1001", amount: 1200)).to have_attributes(status: status, paid?: false, paid_at: nil)
      end
    end

    it "returns nil when NewebPay has no such trade" do
      stub_request(:post, query_url).to_return(body: testing.newebpay_error_body(code: "TRA10021", message: "查無資料"))

      expect(client.query(order_no: "NOPE", amount: 1)).to be_nil
    end

    it "raises SignatureError when the CheckCode does not verify" do
      body = testing.newebpay_trade_query_body(other_merchant, order_no: "ORD1001", amount: 1200)
      stub_request(:post, query_url).to_return(body: body)

      expect { client.query(order_no: "ORD1001", amount: 1200) }
        .to raise_error(TaiwanPayments::SignatureError, "NewebPay response failed CheckCode verification")
    end

    it "raises SignatureError when a signed field was altered or the CheckCode is missing" do
      body = JSON.parse(testing.newebpay_trade_query_body(client, order_no: "ORD1001", amount: 1200, status: :unpaid))
      altered = JSON.generate(body.merge("Result" => body["Result"].merge("Amt" => 1)))
      unsigned = JSON.generate(body.merge("Result" => body["Result"].except("CheckCode")))

      stub_request(:post, query_url).to_return({body: altered}, {body: unsigned})

      2.times { expect { client.query(order_no: "ORD1001", amount: 1200) }.to raise_error(TaiwanPayments::SignatureError) }
    end

    it "raises ApiError with a translated message when NewebPay refuses" do
      stub_request(:post, query_url).to_return(body: testing.newebpay_error_body(code: "TRA10071", message: "已超過查詢次數上限"))

      expect { client.query(order_no: "ORD1001", amount: 1200) }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error.code).to eq("TRA10071")
        expect(error.provider).to eq("NewebPay")
        expect(error.message_en).to match(/\ANewebPay error TRA10071: .*four hours/)
        expect(error.message_zh).to start_with("NewebPay 錯誤 TRA10071：")
        expect(error.raw).to include("Status" => "TRA10071", "Message" => "已超過查詢次數上限")
      }
    end

    it "falls back to NewebPay's own message for a code that is not in its manual" do
      stub_request(:post, query_url).to_return(body: testing.newebpay_error_body(code: "TRA99999", message: "未知的錯誤"))

      expect { client.query(order_no: "ORD1001", amount: 1200) }
        .to raise_error(TaiwanPayments::ApiError, "NewebPay error TRA99999: 未知的錯誤")
    end

    it "validates the amount before calling NewebPay" do
      expect { client.query(order_no: "ORD1001", amount: 10.5) }.to raise_error(TaiwanPayments::ValidationError, /amount \(Amt\)/)
      expect(a_request(:post, query_url)).not_to have_been_made
    end

    it "raises HttpError for a body that is not a query response" do
      stub_request(:post, query_url).to_return(status: 502, body: "<html>Bad Gateway</html>")

      expect { client.query(order_no: "ORD1001", amount: 1200) }
        .to raise_error(TaiwanPayments::HttpError, "unexpected response from NewebPay (HTTP 502)") { |error|
          expect(error.status).to eq(502)
          expect(error.body).to include("Bad Gateway")
          expect(error.message_zh).to eq("藍新金流回應格式不符預期（HTTP 502）")
        }
    end

    # Not from the API: NewebPay's edge filters callers by User-Agent.
    it "explains a 403 from NewebPay's network edge, and how to send another client name" do
      stub_request(:post, query_url).to_return(status: 403, body: "<HTML><HEAD><TITLE>Access Denied</TITLE></HEAD></HTML>")

      expect { client.query(order_no: "ORD1001", amount: 1200) }
        .to raise_error(TaiwanPayments::HttpError, /network edge refused the request \(HTTP 403\).*HttpClient\.new\(user_agent:/) { |error|
          expect(error.status).to eq(403)
          expect(error.body).to include("Access Denied")
          expect(error).not_to be_a(TaiwanPayments::RateLimitedError)
        }
    end

    it "sends the client name it was given" do
      named = newebpay_client(http: TaiwanPayments::HttpClient.new(user_agent: "ExampleShop/1.0"))
      stub = stub_request(:post, query_url).with(headers: {"User-Agent" => "ExampleShop/1.0"}).to_return(body: testing.newebpay_error_body(code: "TRA10021"))

      named.query(order_no: "ORD1001", amount: 1200)

      expect(stub).to have_been_requested
    end

    it "still reads a refusal the API itself sends with HTTP 403" do
      stub_request(:post, query_url).to_return(status: 403, body: testing.newebpay_error_body(code: "TRA10021"))

      expect(client.query(order_no: "ORD1001", amount: 1200)).to be_nil
    end

    it "raises TransportError when NewebPay cannot be reached" do
      stub_request(:post, query_url).to_timeout

      expect { client.query(order_no: "ORD1001", amount: 1200) }.to raise_error(TaiwanPayments::TransportError)
    end

    it "queries the production host in production" do
      production = described_class.new(**NewebPayHelpers::MANUAL_CREDENTIALS, env: :production)
      stub = stub_request(:post, "https://core.newebpay.com/API/QueryTradeInfo").to_return(body: testing.newebpay_error_body(code: "TRA10021"))

      production.query(order_no: "ORD1001", amount: 1200)

      expect(stub).to have_been_requested
    end
  end

  describe "credit card capture and refund" do
    let(:success_body) { testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500, trade_no: "26120317500000001") }

    {
      capture: {"CloseType" => "1"}, refund: {"CloseType" => "2"},
      cancel_capture: {"CloseType" => "1", "Cancel" => "1"}, cancel_refund: {"CloseType" => "2", "Cancel" => "1"}
    }.each do |method, expected|
      it "##{method} sends #{expected.map { |name, value| "#{name}=#{value}" }.join(" and ")}, encrypted" do
        stub = stub_request(:post, close_url).to_return(body: success_body)

        result = client.public_send(method, order_no: "ORD1001", amount: 500)

        expect(stub.with { |request|
          sent = testing.newebpay_request(client, request.body)
          expect(form(request).keys).to eq(%w[MerchantID_ PostData_])
          expect(form(request)["MerchantID_"]).to eq("MS127874575")
          expect(sent).to include({"RespondType" => "JSON", "Version" => "1.1", "Amt" => "500", "MerchantOrderNo" => "ORD1001", "IndexType" => "1"}.merge(expected))
          expect(sent.key?("Cancel")).to eq(expected.key?("Cancel"))
          expect(sent).not_to have_key("TradeNo")
        }).to have_been_requested
        expect(result).to have_attributes(order_no: "ORD1001", trade_no: "26120317500000001", amount: 500, status_code: "SUCCESS",
          message: "請款資料新增成功", pending?: false)
        expect(result.raw).to include("MerchantID" => "MS127874575").and be_frozen
      end
    end

    # NewebPay's own plugin switched to this "to raise the success rate".
    it "looks the order up by NewebPay's transaction number when one is given" do
      stub = stub_request(:post, close_url).to_return(body: success_body)

      client.refund(order_no: "ORD1001", amount: 500, trade_no: "26120317500000001")

      expect(stub.with { |request|
        expect(testing.newebpay_request(client, request.body)).to include("IndexType" => "2", "TradeNo" => "26120317500000001", "MerchantOrderNo" => "ORD1001")
      }).to have_been_requested
    end

    it "raises ApiError with a translated message when the action is refused" do
      stub_request(:post, close_url).to_return(body: testing.newebpay_error_body(code: "TRA10035", message: "該交易非授權成功或已請款完成狀態，無法請退款"))

      expect { client.refund(order_no: "ORD1001", amount: 500) }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error.code).to eq("TRA10035")
        expect(error.message_en).to start_with("NewebPay error TRA10035: ")
        expect(error.message_ja).to start_with("NewebPay エラー TRA10035：")
      }
    end

    it "validates the amount before calling NewebPay" do
      expect { client.capture(order_no: "ORD1001", amount: -1) }.to raise_error(TaiwanPayments::ValidationError)
      expect(a_request(:post, close_url)).not_to have_been_made
    end

    it "raises HttpError for an unrecognisable response" do
      stub_request(:post, close_url).to_return(status: 500, body: "<html>Error</html>")

      expect { client.refund(order_no: "ORD1001", amount: 500) }.to raise_error(TaiwanPayments::HttpError)
    end
  end

  describe "#void_authorization" do
    it "sends the cancellation to its own endpoint and version" do
      stub = stub_request(:post, cancel_url)
        .to_return(body: testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500, message: "放棄授權成功"))

      result = client.void_authorization(order_no: "ORD1001", amount: 500)

      expect(stub.with { |request|
        sent = testing.newebpay_request(client, request.body)
        expect(sent).to include("RespondType" => "JSON", "Version" => "1.0", "Amt" => "500", "MerchantOrderNo" => "ORD1001", "IndexType" => "1")
        expect(sent.keys & %w[CloseType Cancel TradeNo]).to eq([])
      }).to have_been_requested
      expect(result).to have_attributes(order_no: "ORD1001", amount: 500, status_code: "SUCCESS", pending?: false)
    end

    it "accepts NewebPay's transaction number in place of the order number" do
      stub = stub_request(:post, cancel_url).to_return(body: testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500))

      client.void_authorization(order_no: "ORD1001", amount: 500, trade_no: "26120317500000001")

      expect(stub.with { |request|
        expect(testing.newebpay_request(client, request.body)).to include("IndexType" => "2", "TradeNo" => "26120317500000001")
      }).to have_been_requested
    end

    it "reports a cancellation the bank will run in its next batch as pending, not as an error" do
      stub_request(:post, cancel_url)
        .to_return(body: testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500, status: "TRA20001", message: "批次處理中"))

      expect(client.void_authorization(order_no: "ORD1001", amount: 500)).to have_attributes(status_code: "TRA20001", pending?: true, order_no: "ORD1001")
    end

    it "raises ApiError when the authorisation cannot be cancelled" do
      stub_request(:post, cancel_url).to_return(body: testing.newebpay_error_body(code: "TRA10013", message: "該交易已取消授權"))

      expect { client.void_authorization(order_no: "ORD1001", amount: 500) }.to raise_error(TaiwanPayments::ApiError, /TRA10013/)
    end
  end

  describe "#refund_wallet" do
    let(:refunded_at) { Time.new(2026, 12, 3, 18, 0, 0, "+08:00") }
    let(:success_body) { testing.newebpay_wallet_refund_body(client, order_no: "ORD1001", amount: 300, trade_no: "26120318000000001", refunded_at: refunded_at) }

    it "sends JSON, encrypted and signed, under this API's own field names" do
      stub = stub_request(:post, wallet_refund_url).to_return(body: success_body)

      client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay)

      expect(stub.with { |request|
        sent = form(request)
        expect(sent.keys).to eq(%w[UID_ Version_ EncryptData_ RespondType_ HashData_])
        expect(sent).to include("UID_" => "MS127874575", "Version_" => "1.0", "RespondType_" => "JSON")
        expect(sent["HashData_"]).to eq(client.trade_sha(sent["EncryptData_"]))
        expect(client.decrypt(sent["EncryptData_"])).to start_with("{")
        expect(testing.newebpay_request(client, request.body))
          .to include("MerchantOrderNo" => "ORD1001", "Amount" => "300", "PaymentType" => "LINEPAY", "TimeStamp" => a_string_matching(/\A\d{10}\z/))
      }).to have_been_requested
    end

    it "returns the refund, read from the encrypted details" do
      stub_request(:post, wallet_refund_url).to_return(body: success_body)

      result = client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: "TAIWAN_PAY")

      expect(result).to have_attributes(order_no: "ORD1001", trade_no: "26120318000000001", amount: 300, refunded_at: refunded_at, message: "退款申請完成")
      expect(result.raw).to include("Status" => "1000", "RefundAmount" => "300", "UID" => "MS127874575").and be_frozen
    end

    it "accepts each wallet NewebPay can refund, and no other method" do
      stub_request(:post, wallet_refund_url).to_return(body: success_body)

      %i[esun_wallet line_pay taiwan_pay twqr alipay wechat_pay].each do |wallet|
        expect(client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: wallet).amount).to eq(300)
      end
      expect { client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :credit) }
        .to raise_error(TaiwanPayments::ValidationError, /payment_method \(PaymentType\) must be one of/)
    end

    # The refund cannot be undone, so an exception here would only invite a second one.
    it "still reports the refund when its details cannot be verified" do
      body = JSON.parse(success_body)

      [body.merge("HashData" => "0" * 64), body.except("EncryptData", "HashData"),
        JSON.parse(testing.newebpay_wallet_refund_body(other_merchant, order_no: "ORD1001", amount: 300))].each do |unverifiable|
        stub_request(:post, wallet_refund_url).to_return(body: JSON.generate(unverifiable))

        result = client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay)

        expect(result).to have_attributes(order_no: "ORD1001", amount: 300, trade_no: nil, refunded_at: nil, message: "退款申請完成")
      end
    end

    it "still reports the refund when its details are signed but do not decrypt" do
      garbage = "ab" * 16
      body = JSON.generate("Status" => "1000", "Message" => "退款申請完成", "EncryptData" => garbage, "HashData" => client.trade_sha(garbage))
      stub_request(:post, wallet_refund_url).to_return(body: body)

      expect(client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay)).to have_attributes(order_no: "ORD1001", trade_no: nil)
    end

    it "raises ApiError when NewebPay refuses" do
      stub_request(:post, wallet_refund_url).to_return(body: JSON.generate("Status" => "4104", "Message" => "退款金額超過可退款餘額"))

      expect { client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay) }.to raise_error(TaiwanPayments::ApiError, /NewebPay error 4104/)
    end

    # The manual says 1000. Mistaking a refund that went through for a
    # failure is the costlier error, so the usual word is taken too.
    it "also reads SUCCESS as a refund that went through" do
      stub_request(:post, wallet_refund_url).to_return(body: JSON.generate("Status" => "SUCCESS", "Message" => "退款成功"))

      expect(client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay)).to have_attributes(order_no: "ORD1001", amount: 300, message: "退款成功")
    end

    it "validates the amount before calling NewebPay" do
      expect { client.refund_wallet(order_no: "ORD1001", amount: 0, payment_method: :line_pay) }.to raise_error(TaiwanPayments::ValidationError, /amount \(Amount\)/)
      expect(a_request(:post, wallet_refund_url)).not_to have_been_made
    end
  end

  describe "debugging helpers" do
    it "encrypts and decrypts with the merchant's keys" do
      expect(client.decrypt(client.encrypt("Amt" => 30, "ItemDesc" => "茶"))).to eq("Amt=30&ItemDesc=%E8%8C%B6")
      expect(client.encrypt(manual_checkout_vector[:params])).to eq(manual_checkout_vector[:trade_info])
    end

    it "computes a TradeSha" do
      expect(client.trade_sha(manual_checkout_vector[:trade_info])).to eq(manual_checkout_vector[:trade_sha])
    end
  end

  describe "instrumentation" do
    def events_for
      events = []
      subscriber = TaiwanPayments::Instrumentation.subscribe { |name, payload| events << [name, payload] }
      yield
      events
    ensure
      TaiwanPayments::Instrumentation.unsubscribe(subscriber)
    end

    it "publishes a query with its checksum redacted" do
      stub_request(:post, query_url).to_return(body: testing.newebpay_error_body(code: "TRA10021"))

      events = events_for { client.query(order_no: "ORD1001", amount: 1200) }

      expect(events.dig(0, 1)).to include(provider: "NewebPay", operation: "query", status: 200, url: query_url)
      expect(events.dig(0, 1, :params)).to include("MerchantOrderNo" => "ORD1001", "Amt" => "1200", "CheckValue" => "[REDACTED]")
    end

    it "publishes an encrypted call with the parameters it had before encryption" do
      stub_request(:post, close_url).to_return(body: testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500))

      events = events_for { client.refund(order_no: "ORD1001", amount: 500) }

      expect(events.dig(0, 1)).to include(provider: "NewebPay", operation: "refund")
      expect(events.dig(0, 1, :params)).to include("MerchantOrderNo" => "ORD1001", "Amt" => "500", "CloseType" => "2")
      expect(events.dig(0, 1, :params).keys).not_to include("PostData_")
    end

    it "names each operation" do
      stub_request(:post, cancel_url).to_return(body: testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500))
      stub_request(:post, wallet_refund_url).to_return(body: testing.newebpay_wallet_refund_body(client, order_no: "ORD1001", amount: 300))

      events = events_for do
        client.void_authorization(order_no: "ORD1001", amount: 500)
        client.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :twqr)
      end

      expect(events.map { |_, payload| payload[:operation] }).to eq(%w[void_authorization refund_wallet])
    end
  end
end
