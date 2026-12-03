# frozen_string_literal: true

RSpec.describe TaiwanPayments::Testing do
  let(:client) { payment_client }

  # The value of these builders is that their output passes the same
  # verification as a real vendor payload, so every example round-trips
  # through the production parser.
  describe ".ecpay_payment_notification" do
    it "builds a payload the client accepts as a real payment" do
      params = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500)

      expect(params).to all(satisfy { |name, value| name.is_a?(String) && value.is_a?(String) })
      expect(client.notification(params)).to have_attributes(order_no: "ORD1", amount: 500, paid?: true)
    end

    it "builds failed and simulated payments" do
      failed = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, paid: false)
      simulated = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, simulated: true)

      expect(client.notification(failed).status).to eq(:failed)
      expect(client.notification(simulated).status).to eq(:simulated)
    end

    it "re-signs after applying raw field overrides" do
      params = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, PaymentType: "WebATM_BOT", CustomField1: "x")

      expect(client.notification(params)).to have_attributes(payment_method: :web_atm, custom_fields: ["x", "", "", ""])
    end

    it "signs with the given client's keys, so another merchant rejects it" do
      other = TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "9", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)
      params = described_class.ecpay_payment_notification(other, order_no: "ORD1", amount: 500)

      expect(other.notification(params)).to be_paid
      expect { client.notification(params) }.to raise_error(TaiwanPayments::SignatureError)
    end
  end

  describe ".ecpay_payment_code_notification" do
    %i[atm cvs barcode].each do |method|
      it "builds a verifiable #{method} payment code" do
        params = described_class.ecpay_payment_code_notification(client, order_no: "ORD1", amount: 500, payment_method: method)

        expect(client.notification(params)).to have_attributes(status: :awaiting_payment, payment_method: method)
      end
    end

    it "rejects methods that have no payment code" do
      expect { described_class.ecpay_payment_code_notification(client, order_no: "ORD1", amount: 500, payment_method: :credit) }
        .to raise_error(ArgumentError)
    end
  end

  describe ".ecpay_trade_query_body" do
    it "has the same shape as a real stage response" do
      real = TaiwanPayments::ECPay::ResponseBody.parse(File.read(File.join(FixtureHelpers::FIXTURES, "ecpay/payment/query_unpaid.txt")))
      built = TaiwanPayments::ECPay::ResponseBody.parse(described_class.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500))

      expect(built.keys).to eq(real.keys - ["d"])
    end

    it "verifies as a raw body for each status" do
      keys = {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}

      %i[paid unpaid failed].each do |status|
        body = described_class.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500, status: status)

        expect(TaiwanPayments::ECPay::CheckMacValue.valid_body?(body, **keys)).to be(true)
      end
    end
  end

  describe "ECPay e-invoice helpers" do
    let(:invoices) { invoice_client }
    let(:invoice) do
      TaiwanPayments::Invoice.new(order_no: "ORD1", buyer: {email: "buyer@example.com"}, items: [{name: "Tea", unit_price: 500}])
    end

    def stub_issue(body)
      stub_request(:post, "#{ECPayHelpers::INVOICE_HOST}/B2CInvoice/Issue").to_return(body: body)
    end

    it "builds a response with the same envelope as a real stage response" do
      real = JSON.parse(invoice_fixture("issue_success"))
      built = JSON.parse(described_class.ecpay_invoice_issued_body(invoices))

      expect(built.keys).to eq(real.keys)
      expect(built.values_at("TransCode", "TransMsg")).to eq(real.values_at("TransCode", "TransMsg"))
    end

    it "builds an issued invoice the client accepts" do
      stub_issue(described_class.ecpay_invoice_issued_body(invoices, invoice_no: "ZZ00000001",
        issued_at: Time.utc(2026, 12, 3, 9, 30, 0), random_number: "0042"))

      expect(invoices.issue(invoice)).to have_attributes(invoice_no: "ZZ00000001", random_number: "0042",
        issued_at: Time.new(2026, 12, 3, 17, 30, 0, "+08:00"))
    end

    it "builds a refusal the client raises as an ApiError" do
      stub_issue(described_class.ecpay_invoice_error_body(invoices, code: 5_070_357, message: "自訂編號重覆"))

      expect { invoices.issue(invoice) }.to raise_error(TaiwanPayments::ApiError, /already has an invoice/)
    end

    it "builds arbitrary payloads, with symbol or string keys" do
      stub_issue(described_class.ecpay_invoice_body(invoices, RtnCode: 1, InvoiceNo: "ZZ00000002", InvoiceDate: "", RandomNumber: "7"))

      expect(invoices.issue(invoice)).to have_attributes(invoice_no: "ZZ00000002", issued_at: nil)
    end

    it "decrypts what the client sent" do
      stub_issue(described_class.ecpay_invoice_issued_body(invoices))
      invoices.issue(invoice)

      expect(a_request(:post, %r{B2CInvoice/Issue}).with { |request|
        described_class.ecpay_invoice_request(invoices, request.body).values_at("RelateNumber", "SalesAmount") == ["ORD1", 500]
      }).to have_been_made
    end

    it "encrypts with the given client's keys, so another merchant cannot read it" do
      other = TaiwanPayments::ECPay::InvoiceClient.new(merchant_id: "9", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)
      stub_issue(described_class.ecpay_invoice_issued_body(other))

      expect { invoices.issue(invoice) }.to raise_error(TaiwanPayments::DecryptionError)
    end
  end

  describe "NewebPay helpers" do
    let(:newebpay) { newebpay_client }
    let(:other) { TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS9", hash_key: "k" * 32, hash_iv: "i" * 16, env: :sandbox) }

    describe ".newebpay_payment_notification" do
      it "builds the envelope NewebPay posts, which the client accepts as a real payment" do
        params = described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500)

        expect(params.keys).to eq(%w[Status MerchantID Version TradeInfo TradeSha])
        expect(params).to include("Status" => "SUCCESS", "MerchantID" => "MS127874575", "Version" => "2.3")
        expect(params.values).to all(be_a(String))
        expect(newebpay.notification(params)).to have_attributes(order_no: "ORD1", amount: 500, paid?: true)
      end

      it "has the fields of the callback in NewebPay's manual" do
        manual = TaiwanPayments::NewebPay::ResponseBody.parse(manual_notification_vector[:plaintext])
        built = newebpay.notification(described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500))

        expect(built.raw.keys).to match_array(manual.keys)
      end

      it "builds a failed payment, whose envelope says so too" do
        params = described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500, paid: false)

        expect(params["Status"]).to eq("MPG03009")
        expect(newebpay.notification(params)).to have_attributes(status: :failed, paid_at: nil)
      end

      it "builds either response format" do
        json = described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500)
        string = described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500, respond_type: "String")

        expect(newebpay.decrypt(json["TradeInfo"])).to start_with('{"Status":"SUCCESS"')
        expect(newebpay.decrypt(string["TradeInfo"])).to start_with("Status=SUCCESS&Message=")
        expect(newebpay.notification(string)).to be_paid
      end

      it "re-signs after applying raw field overrides" do
        params = described_class.newebpay_payment_notification(newebpay, order_no: "ORD1", amount: 500, payment_type: "WEBATM", PayBankCode: "008")

        expect(newebpay.notification(params)).to have_attributes(payment_method: :web_atm, paid?: true)
        expect(newebpay.notification(params).raw).to include("PayBankCode" => "008").and(satisfy { |raw| !raw.key?("Card6No") })
      end

      it "signs with the given client's keys, so another merchant rejects it" do
        params = described_class.newebpay_payment_notification(other, order_no: "ORD1", amount: 500)

        expect(other.notification(params)).to be_paid
        expect { newebpay.notification(params) }.to raise_error(TaiwanPayments::SignatureError)
      end
    end

    describe ".newebpay_payment_code_notification" do
      %i[atm cvs barcode].each do |method|
        it "builds a verifiable #{method} payment code" do
          params = described_class.newebpay_payment_code_notification(newebpay, order_no: "ORD1", amount: 500, payment_method: method)
          notification = newebpay.notification(params)

          expect(notification).to have_attributes(status: :awaiting_payment, payment_method: method)
          expect(notification.payment_instructions.expires_at).to be_within(5).of(Time.now + (7 * 86_400))
        end
      end

      it "is an ATM transfer unless told otherwise" do
        params = described_class.newebpay_payment_code_notification(newebpay, order_no: "ORD1", amount: 500)

        expect(newebpay.notification(params).payment_method).to eq(:atm)
      end

      # The manual says "235959"; what NewebPay sends has colons.
      it "writes the deadline the way recorded callbacks do" do
        params = described_class.newebpay_payment_code_notification(newebpay, order_no: "ORD1", amount: 500,
          expires_at: Time.new(2026, 12, 10, 23, 59, 59, "+08:00"))

        expect(newebpay.notification(params).raw).to include("ExpireDate" => "2026-12-10", "ExpireTime" => "23:59:59")
      end

      it "rejects methods that have no payment code" do
        expect { described_class.newebpay_payment_code_notification(newebpay, order_no: "ORD1", amount: 500, payment_method: :credit) }
          .to raise_error(ArgumentError, "payment_method must be :atm, :cvs or :barcode")
      end
    end

    describe ".newebpay_trade_query_body" do
      let(:url) { "#{NewebPayHelpers::HOST}/API/QueryTradeInfo" }

      it "has the same shape as the response in NewebPay's manual" do
        real = JSON.parse(fixture("newebpay/manual/query_response.json"))
        built = JSON.parse(described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500))

        expect(built.keys).to eq(real.keys)
        expect(built["Result"].keys).to match_array(real["Result"].keys)
        expect(built["Result"]).to include("Amt" => 500, "TradeStatus" => "1", "CloseAmt" => nil)
      end

      it "carries a CheckCode the client verifies, for every status" do
        %i[paid unpaid failed cancelled refunded].each do |status|
          stub_request(:post, url).to_return(body: described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500, status: status))

          expect(newebpay.query(order_no: "ORD1", amount: 500).status).to eq(status)
        end
      end

      # Recorded from NewebPay's test environment: not an empty value.
      it "gives an order nobody paid a zero date" do
        built = JSON.parse(described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500, status: :unpaid))

        expect(built["Result"]["PayTime"]).to eq("0000-00-00 00:00:00")
      end

      it "leaves the card fields out for other payment methods" do
        stub_request(:post, url).to_return(body: described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500, payment_type: "VACC"))

        trade = newebpay.query(order_no: "ORD1", amount: 500)

        expect(trade).to have_attributes(payment_method: :atm, capture_status: nil, refundable_amount: nil)
        expect(trade.raw.keys).not_to include("Card6No", "CloseStatus")
      end

      it "re-signs after applying raw field overrides" do
        stub_request(:post, url).to_return(body: described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500, CloseStatus: "3", TradeNo: "T1"))

        expect(newebpay.query(order_no: "ORD1", amount: 500)).to have_attributes(capture_status: :completed, trade_no: "T1")
      end

      it "rejects a status NewebPay does not have" do
        expect { described_class.newebpay_trade_query_body(newebpay, order_no: "ORD1", amount: 500, status: :simulated) }
          .to raise_error(ArgumentError, "unknown status :simulated")
      end
    end

    describe "bodies for capture, refund and cancellation" do
      let(:url) { "#{NewebPayHelpers::HOST}/API/CreditCard/Close" }

      it "builds a result the client accepts" do
        stub_request(:post, url).to_return(body: described_class.newebpay_credit_action_body(newebpay, order_no: "ORD1", amount: 500))

        expect(newebpay.refund(order_no: "ORD1", amount: 500)).to have_attributes(order_no: "ORD1", amount: 500, pending?: false)
      end

      it "builds a refusal the client raises as an ApiError" do
        stub_request(:post, url).to_return(body: described_class.newebpay_error_body(code: "TRA10035"))

        expect { newebpay.refund(order_no: "ORD1", amount: 500) }.to raise_error(TaiwanPayments::ApiError, /TRA10035/)
      end

      it "decrypts what the client sent" do
        stub_request(:post, url).to_return(body: described_class.newebpay_credit_action_body(newebpay, order_no: "ORD1", amount: 500))
        newebpay.refund(order_no: "ORD1", amount: 500)

        expect(a_request(:post, url).with { |request|
          described_class.newebpay_request(newebpay, request.body).values_at("MerchantOrderNo", "Amt", "CloseType") == %w[ORD1 500 2]
        }).to have_been_made
      end
    end

    describe ".newebpay_wallet_refund_body" do
      let(:url) { "#{NewebPayHelpers::HOST}/API/EWallet/refund" }

      it "builds a refund the client reads, and decrypts the JSON the client sent" do
        stub_request(:post, url).to_return(body: described_class.newebpay_wallet_refund_body(newebpay, order_no: "ORD1", amount: 500))

        result = newebpay.refund_wallet(order_no: "ORD1", amount: 500, payment_method: :line_pay)

        expect(result).to have_attributes(order_no: "ORD1", amount: 500)
        expect(result.refunded_at).to be_within(5).of(Time.now)
        expect(a_request(:post, url).with { |request|
          described_class.newebpay_request(newebpay, request.body).values_at("MerchantOrderNo", "Amount", "PaymentType") == %w[ORD1 500 LINEPAY]
        }).to have_been_made
      end
    end
  end

  describe "ezPay helpers" do
    let(:ezpay) { ezpay_client }
    let(:invoice) do
      TaiwanPayments::Invoice.new(order_no: "ORD1", buyer: {email: "buyer@example.com"}, items: [{name: "Tea", unit_price: 500}])
    end
    let(:url) { "#{EzPayHelpers::HOST}/Api/invoice_issue" }

    it "builds a response of the shape the manual prints: Result is JSON inside a string" do
      real = JSON.parse(ezpay_manual("issue_response.json"))
      built = JSON.parse(described_class.ezpay_invoice_issued_body(ezpay, order_no: "ORD1", amount: 500))

      expect(built.keys).to eq(real.keys)
      expect(built["Result"]).to be_a(String)
      expect(JSON.parse(real["Result"]).keys).to include(*JSON.parse(built["Result"]).keys)
    end

    it "builds an issued invoice the client accepts, CheckCode included" do
      stub_request(:post, url).to_return(body: described_class.ezpay_invoice_issued_body(ezpay, order_no: "ORD1", amount: 500,
        invoice_no: "ZZ00000001", random_number: "0042", issued_at: Time.new(2026, 12, 3, 9, 0, 0, "+08:00")))

      expect(ezpay.issue(invoice)).to have_attributes(invoice_no: "ZZ00000001", random_number: "0042",
        issued_at: Time.new(2026, 12, 3, 9, 0, 0, "+08:00"))
    end

    it "builds a refusal the client raises as an ApiError" do
      stub_request(:post, url).to_return(body: described_class.ezpay_invoice_error_body(code: "LIB10003", message: "商店自訂編號重覆"))

      expect { ezpay.issue(invoice) }.to raise_error(TaiwanPayments::ApiError, /LIB10003/)
      expect(JSON.parse(described_class.ezpay_invoice_error_body(code: "KEY10002"))).to eq("Status" => "KEY10002", "Message" => "", "Result" => "")
    end

    it "builds arbitrary results, with symbol or string keys, and signs them unless told how" do
      search = "#{EzPayHelpers::HOST}/Api/invoice_search"
      stub_request(:post, search).to_return(body: described_class.ezpay_invoice_body(ezpay, :InvoiceNumber => "ZZ00000002", "TotalAmt" => "500",
        :MerchantOrderNo => "ORD1", :InvoiceTransNo => "1", :RandomNum => "7", :InvoiceStatus => "2"))

      expect(ezpay.find(order_no: "ORD1", amount: 500)).to have_attributes(invoice_no: "ZZ00000002", voided?: true)

      stub_request(:post, search).to_return(body: described_class.ezpay_invoice_body(ezpay, "InvoiceNumber" => "ZZ00000002", "CheckCode" => "0" * 64))

      expect { ezpay.find(order_no: "ORD1", amount: 500) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "decrypts what the client sent" do
      stub_request(:post, url).to_return(body: described_class.ezpay_invoice_issued_body(ezpay, order_no: "ORD1", amount: 500))
      ezpay.issue(invoice)

      expect(a_request(:post, url).with { |request|
        described_class.ezpay_invoice_request(ezpay, request.body).values_at("MerchantOrderNo", "TotalAmt", "BuyerName") == %w[ORD1 500 消費者]
      }).to have_been_made
    end

    it "signs with the given client's keys, so another merchant refuses it" do
      other = TaiwanPayments::EzPay::InvoiceClient.new(merchant_id: "3622183", hash_key: "k" * 32, hash_iv: "i" * 16, env: :sandbox)
      stub_request(:post, url).to_return(body: described_class.ezpay_invoice_issued_body(other, order_no: "ORD1", amount: 500))

      expect { ezpay.issue(invoice) }.to raise_error(TaiwanPayments::SignatureError)
    end

    describe ".ezpay_check_body" do
      it "answers a mobile barcode check the way ezPay does" do
        stub_request(:post, "#{EzPayHelpers::HOST}/Api_inv_application/checkBarCode")
          .to_return({body: described_class.ezpay_check_body(ezpay, "/ABC+123")}, {body: described_class.ezpay_check_body(ezpay, "/ABC+123", exists: false)})

        expect([ezpay.mobile_barcode_valid?("/ABC+123"), ezpay.mobile_barcode_valid?("/ABC+123")]).to eq([true, false])
      end

      it "answers a donation code check with ezPay's own spelling of the field" do
        body = JSON.parse(described_class.ezpay_check_body(ezpay, "919"))
        stub_request(:post, "#{EzPayHelpers::HOST}/Api_inv_application/checkLoveCode").to_return(body: JSON.generate(body))

        expect(ezpay.donation_code_valid?("919")).to be(true)
        expect(body).to include("APIID" => "LoveCodeCheck", "MerchantID" => "3622183")
        expect(TaiwanPayments::EzPay::AesCipher.decrypt(body["Result"], **ezpay_keys)).to eq("Lovecode=919&IsExist=Y")
      end

      it "has the keys of the answer the manual prints" do
        built = JSON.parse(described_class.ezpay_check_body(ezpay, "/AAA.CCC", exists: false))

        expect(built.keys).to eq(%w[Status Message APIID Version MerchantID Result CheckCode])
        expect(TaiwanPayments::EzPay::AesCipher.decrypt(built["Result"], **ezpay_keys)).to eq(manual_barcode_check_vector[:result_plaintext])
      end
    end
  end
end
