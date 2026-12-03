# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::InvoiceClient do
  subject(:client) { invoice_client }

  let(:invoice) do
    TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"},
      items: [{name: "Oolong tea", quantity: 2, unit_price: 500}, {name: "Shipping", unit_price: 50}])
  end
  let(:issued_on) { Time.new(2026, 12, 3, 17, 49, 30, "+08:00") }

  def endpoint(name)
    "#{ECPayHelpers::INVOICE_HOST}/B2CInvoice/#{name}"
  end

  def stub_endpoint(name, fixture_name = nil, body: nil, status: 200)
    stub_request(:post, endpoint(name)).to_return(status: status, body: body || invoice_fixture(fixture_name))
  end

  # What ECPay would have read after decrypting the request.
  def sent(name)
    data = nil
    expect(a_request(:post, endpoint(name)).with { |request|
      data = TaiwanPayments::Testing.ecpay_invoice_request(client, request.body)
    }).to have_been_made.once
    data
  end

  def api_error(code, message = nil)
    raise_error(TaiwanPayments::ApiError, *[message].compact) { |error| expect(error.code).to eq(code) }
  end

  describe "construction" do
    it "requires an explicit environment" do
      expect { described_class.new(**described_class::SANDBOX_CREDENTIALS) }.to raise_error(ArgumentError, /env/)
      expect { described_class.new(**described_class::SANDBOX_CREDENTIALS, env: :nope) }.to raise_error(TaiwanPayments::ConfigurationError)
    end

    it "requires all three credentials" do
      expect { described_class.new(merchant_id: "", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "merchant_id is required")
    end

    it "catches keys of the wrong size up front, without echoing them" do
      expect { described_class.new(merchant_id: "1", hash_key: "secret-key", hash_iv: "i" * 16, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "hash_key must be 16 characters for ECPay e-invoices (got 10)")
      expect { described_class.new(merchant_id: "1", hash_key: "k" * 16, hash_iv: "i" * 17, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError) { |error|
          expect(error.message_zh).to eq("綠界電子發票的 hash_iv 必須為 16 個字元（目前 17）")
        }
    end

    it "is immutable and hides keys from inspect" do
      expect(client).to be_frozen
      expect(client.inspect).to eq('#<TaiwanPayments::ECPay::InvoiceClient merchant_id="2000132" env=:sandbox>')
    end

    it "offers ECPay's public e-invoice test merchant, which differs from the payment one" do
      expect(client).to have_attributes(env: :sandbox, platform_id: nil)
      expect(client.credentials.merchant_id).to eq("2000132")
      expect(client.credentials.merchant_id).not_to eq(TaiwanPayments::ECPay::PaymentClient::SANDBOX_CREDENTIALS[:merchant_id])
    end
  end

  describe "the request envelope" do
    before { stub_endpoint("Issue", "issue_success") }

    it "wraps the encrypted data with the merchant and a current timestamp" do
      client.issue(invoice)

      expect(a_request(:post, endpoint("Issue")).with { |request|
        envelope = JSON.parse(request.body)
        expect(request.headers["Content-Type"]).to eq("application/json")
        expect(envelope.keys).to eq(%w[MerchantID RqHeader Data])
        expect(envelope["MerchantID"]).to eq("2000132")
        expect(envelope["RqHeader"]["Timestamp"]).to be_within(5).of(Time.now.to_i)
      }).to have_been_made.once
    end

    it "encrypts the fields ECPay documents, with MerchantID repeated inside" do
      client.issue(invoice)

      expect(sent("Issue")).to eq({"MerchantID" => "2000132"}.merge(TaiwanPayments::ECPay::InvoiceMapper.issue(invoice)))
    end

    it "identifies platform merchants" do
      invoice_client(platform_id: 3_002_599).issue(invoice)

      expect(a_request(:post, endpoint("Issue")).with { |request| JSON.parse(request.body)["PlatformID"] == "3002599" }).to have_been_made
    end

    it "talks to the production host in production" do
      production = described_class.new(**described_class::SANDBOX_CREDENTIALS, env: :production)
      stub = stub_request(:post, "https://einvoice.ecpay.com.tw/B2CInvoice/Issue").to_return(body: invoice_fixture("issue_success"))

      production.issue(invoice)

      expect(stub).to have_been_requested
    end
  end

  describe "#issue" do
    it "returns the invoice ECPay issued" do
      stub_endpoint("Issue", "issue_success")

      result = client.issue(invoice)

      expect(result).to have_attributes(invoice_no: "OQ13570511", random_number: "5248", issued_at: issued_on)
      expect(result.raw).to be_frozen.and include("RtnCode" => 1, "RtnMsg" => "開立發票成功")
    end

    it "passes raw ECPay fields through" do
      stub_endpoint("Issue", "issue_success")

      client.issue(invoice, extra: {"InvType" => "08"})

      expect(sent("Issue")).to include("InvType" => "08")
    end

    it "explains a reused order number in both languages" do
      stub_endpoint("Issue", "issue_duplicate_order_no")

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error).to have_attributes(code: "5070357", provider: "ECPay")
        expect(error.message).to eq("ECPay error 5070357: This order number (RelateNumber) already has an invoice.")
        expect(error.message_zh).to eq("ECPay 錯誤 5070357：B2C開立發票 自訂編號重覆，請重新設定")
        expect(error.raw).to include("InvoiceNo" => "")
      }
    end

    it "reports a tax ID that fails ECPay's checksum" do
      stub_endpoint("Issue", "issue_invalid_tax_id")
      business = TaiwanPayments::Invoice.new(order_no: "ORD1002", items: [{name: "Tea", unit_price: 100}],
        buyer: {email: "ap@example.com", name: "測試公司", address: "台北市", tax_id: "12345678"})

      expect { client.issue(business) }.to api_error("5000034", /The customer tax ID \(統一編號\) is not valid/)
    end

    it "falls back to ECPay's own wording for codes without a translation" do
      stub_endpoint("Issue", body: TaiwanPayments::Testing.ecpay_invoice_error_body(client, code: 1_234_567, message: "系統忙碌中"))

      expect { client.issue(invoice) }.to api_error("1234567", "ECPay error 1234567: 系統忙碌中")
    end

    it "does not call ECPay when the invoice is invalid" do
      nameless = TaiwanPayments::Invoice.new(order_no: "ORD1003", buyer: {name: "王小明"}, items: [{name: "Tea", unit_price: 100}])

      expect { client.issue(nameless) }.to raise_error(TaiwanPayments::ValidationError)
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end
  end

  describe "failures below the invoice itself" do
    it "explains wrong keys, which ECPay reports with HTTP 500" do
      stub_endpoint("Issue", "transport_wrong_key", status: 500)

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error.code).to eq("T110")
        expect(error.message).to include("Check hash_key and hash_iv", "separate from payments")
        expect(error.message_zh).to eq("ECPay 錯誤 T110：The parameter [Data] decrypt fail.")
      }
    end

    it "explains a clock that has drifted" do
      stub_endpoint("Issue", "transport_stale_timestamp", status: 500)

      expect { client.issue(invoice) }.to api_error("T104", /differs from ECPay's clock by more than 10 minutes/)
    end

    it "raises HttpError for a body that is not ECPay's JSON" do
      stub_endpoint("Issue", body: "<!DOCTYPE html><html><body>Server Error</body></html>", status: 500)

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::HttpError, "unexpected response from ECPay e-invoice (HTTP 500)") { |error|
        expect(error).to have_attributes(status: 500, body: a_string_including("Server Error"))
      }
    end

    it "raises HttpError for JSON of the wrong shape" do
      ['["nope"]', '{"message":"maintenance"}'].each do |body|
        stub_endpoint("Issue", body: body)

        expect { client.issue(invoice) }.to raise_error(TaiwanPayments::HttpError)
      end
    end

    it "raises DecryptionError when the answer was encrypted with other keys" do
      other = described_class.new(merchant_id: "2000132", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)
      stub_endpoint("Issue", body: TaiwanPayments::Testing.ecpay_invoice_issued_body(other))

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::DecryptionError)
    end

    it "raises TransportError when ECPay cannot be reached, without retrying" do
      stub = stub_request(:post, endpoint("Issue")).to_timeout

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::TransportError)
      expect(stub).to have_been_requested.once
    end
  end

  describe "#schedule" do
    before { stub_endpoint("DelayIssue", "schedule_success") }

    it "holds the invoice until triggered by default" do
      result = client.schedule(invoice)

      expect(result).to have_attributes(reference: "TSR1796291370")
      expect(result.raw).to include("RtnCode" => 1)
      expect(sent("DelayIssue")).to include("DelayFlag" => "2", "DelayDay" => 0, "Tsr" => "ORD1001", "PayType" => "2",
        "PayAct" => "ECPAY", "RelateNumber" => "ORD1001", "SalesAmount" => 1050)
      expect(sent("DelayIssue")).not_to have_key("NotifyURL")
    end

    it "issues automatically after a number of days" do
      client.schedule(invoice, days: 3, reference: "HOLD-7", notify_url: "https://shop.example/webhooks/ecpay_invoice", extra: {PayAct: "SHOP"})

      expect(sent("DelayIssue")).to include("DelayFlag" => "1", "DelayDay" => 3, "Tsr" => "HOLD-7",
        "NotifyURL" => "https://shop.example/webhooks/ecpay_invoice", "PayAct" => "SHOP")
    end

    it "validates the delay, reference and callback URL" do
      expect { client.schedule(invoice, days: 0) }.to raise_error(TaiwanPayments::ValidationError, /days \(DelayDay\) must be one of 1, 2/)
      expect { client.schedule(invoice, days: 16) }.to raise_error(TaiwanPayments::ValidationError)
      expect { client.schedule(invoice, reference: "") }.to raise_error(TaiwanPayments::ValidationError, "reference (Tsr) is required")
      expect { client.schedule(invoice, reference: "x" * 31) }.to raise_error(TaiwanPayments::ValidationError, /reference \(Tsr\) must be at most 30/)
      expect { client.schedule(invoice, notify_url: "shop.example/hook") }.to raise_error(TaiwanPayments::ValidationError, /notify_url \(NotifyURL\)/)
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end
  end

  describe "#trigger" do
    it "succeeds when ECPay issues the invoice straight away" do
      stub_endpoint("TriggerIssue", "trigger_issued")

      expect(client.trigger("ORD1001")).to be(true)
      expect(sent("TriggerIssue")).to eq("MerchantID" => "2000132", "Tsr" => "ORD1001", "PayType" => "2")
    end

    it "succeeds when the invoice was scheduled with a delay after triggering" do
      stub_endpoint("TriggerIssue", "trigger_delayed")

      expect(client.trigger("ORD1001")).to be(true)
    end

    it "reports an unknown reference" do
      stub_endpoint("TriggerIssue", "trigger_unknown")

      expect { client.trigger("NOPE") }.to api_error("4000001", "ECPay error 4000001: No scheduled invoice has this reference (Tsr).")
    end

    it "requires a reference" do
      expect { client.trigger(nil) }.to raise_error(TaiwanPayments::ValidationError, "reference (Tsr) is required")
    end
  end

  describe "#void" do
    it "voids the invoice issued on the given day" do
      stub_endpoint("Invalid", "void_success")

      expect(client.void(invoice_no: "OQ13570511", issued_on: issued_on, reason: "customer cancelled")).to be(true)
      expect(sent("Invalid")).to eq("MerchantID" => "2000132", "InvoiceNo" => "OQ13570511", "InvoiceDate" => "2026-12-03",
        "Reason" => "customer cancelled")
    end

    it "reports an invoice that is already void" do
      stub_endpoint("Invalid", "void_already_voided")

      expect { client.void(invoice_no: "OQ13570511", issued_on: "2026-12-03", reason: "again") }
        .to api_error("5070453", "ECPay error 5070453: This invoice has already been voided.")
    end

    it "validates before calling ECPay" do
      expect { client.void(invoice_no: "OQ1357051", issued_on: issued_on, reason: "x") }.to raise_error(TaiwanPayments::ValidationError, /invoice_no \(InvoiceNo\)/)
      expect { client.void(invoice_no: "OQ13570511", issued_on: "", reason: "x") }.to raise_error(TaiwanPayments::ValidationError, /issued_on/)
      expect { client.void(invoice_no: "OQ13570511", issued_on: issued_on, reason: "x" * 21) }.to raise_error(TaiwanPayments::ValidationError, /reason/)
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end
  end

  describe "#allowance" do
    it "issues a credit note and reports what can still be credited" do
      stub_endpoint("Allowance", "allowance_success")

      result = client.allowance(invoice_no: "OQ13570511", issued_on: issued_on, items: [{name: "Shipping", unit_price: 50}],
        email: "buyer@example.com")

      expect(result).to have_attributes(allowance_no: "2026120317495568", invoice_no: "OQ13570511", remaining_amount: 1000,
        issued_at: Time.new(2026, 12, 3, 17, 49, 34, "+08:00"))
      expect(result.raw).to be_frozen
      expect(sent("Allowance")).to include("InvoiceNo" => "OQ13570511", "InvoiceDate" => "2026-12-03", "AllowanceNotify" => "E",
        "NotifyMail" => "buyer@example.com", "AllowanceAmount" => 50)
    end

    it "passes every option to the mapper" do
      stub_endpoint("Allowance", "allowance_success")

      client.allowance(invoice_no: "OQ13570511", issued_on: issued_on, items: [{name: "Tea", unit_price: 500}],
        phone: "0912345678", buyer_name: "王小明", extra: {"Reason" => "returned"})

      expect(sent("Allowance")).to include("AllowanceNotify" => "S", "NotifyPhone" => "0912345678", "CustomerName" => "王小明",
        "Reason" => "returned", "AllowanceAmount" => 500)
    end
  end

  describe "#void_allowance" do
    it "voids the credit note" do
      stub_endpoint("AllowanceInvalid", "void_allowance_success")

      expect(client.void_allowance(invoice_no: "OQ13570511", allowance_no: "2026120317495568", reason: "entered twice")).to be(true)
      expect(sent("AllowanceInvalid")).to eq("MerchantID" => "2000132", "InvoiceNo" => "OQ13570511",
        "AllowanceNo" => "2026120317495568", "Reason" => "entered twice")
    end

    it "requires the allowance number" do
      expect { client.void_allowance(invoice_no: "OQ13570511", allowance_no: nil, reason: "x") }
        .to raise_error(TaiwanPayments::ValidationError, "allowance_no (AllowanceNo) is required")
    end
  end

  describe "#find" do
    it "looks an invoice up by order number" do
      stub_endpoint("GetIssue", "find_success")

      record = client.find(order_no: "TWP1796291370A")

      expect(sent("GetIssue")).to eq("MerchantID" => "2000132", "RelateNumber" => "TWP1796291370A")
      expect(record).to have_attributes(
        invoice_no: "OQ13570511", order_no: "TWP1796291370A", total: 1050, tax_amount: 0, random_number: "5248",
        issued_at: issued_on, carrier_type: :member, donation_code: nil, voided?: false, uploaded?: true, printed?: false,
        remaining_allowance_amount: 1050
      )
      expect(record.buyer).to have_attributes(email: "test@example.com", tax_id: nil, name: nil)
      expect(record.raw["Items"].map { |item| item["ItemName"] }).to eq(["測試商品 A & B", "Shipping"])
    end

    it "looks an invoice up by number and issue day" do
      stub_endpoint("GetIssue", "find_success")

      client.find(invoice_no: "OQ13570511", issued_on: issued_on)

      expect(sent("GetIssue")).to eq("MerchantID" => "2000132", "InvoiceNo" => "OQ13570511", "InvoiceDate" => "2026-12-03")
    end

    it "shows that an invoice has been voided" do
      stub_endpoint("GetIssue", "find_voided")

      expect(client.find(order_no: "TWP1796291370A")).to have_attributes(voided?: true, remaining_allowance_amount: 0)
    end

    it "reads a printed business invoice, where ECPay breaks the tax out" do
      stub_endpoint("GetIssue", "find_business")

      record = client.find(order_no: "TWR1796292579M")

      expect(record).to have_attributes(total: 100, tax_amount: 5, carrier_type: nil, carrier_number: nil, printed?: true)
      expect(record.buyer).to have_attributes(tax_id: "53538851", name: "綠界科技股份有限公司", address: "台北市南港區三重路19-2號")
    end

    it "returns nil when ECPay has no such invoice" do
      stub_endpoint("GetIssue", "find_not_found")

      expect(client.find(order_no: "NOPE")).to be_nil
    end

    it "raises for any other failure" do
      stub_endpoint("GetIssue", body: TaiwanPayments::Testing.ecpay_invoice_error_body(client, code: 9_000_001, message: "財政部API呼叫失敗"))

      expect { client.find(order_no: "ORD1001") }.to api_error("9000001")
    end

    it "needs something to search by" do
      expect { client.find }.to raise_error(ArgumentError, "pass order_no:, or invoice_no: together with issued_on:")
      expect { client.find(invoice_no: "OQ13570511") }.to raise_error(ArgumentError)
    end
  end

  describe "#print_url" do
    it "returns ECPay's printable page for a printed invoice" do
      stub_endpoint("InvoicePrint", "print_url_success")

      url = client.print_url(invoice_no: "OQ13570515", issued_on: issued_on)

      expect(url).to start_with("https://vendor-stage.ecpay.com.tw/Einvoice/OfflineAPIInvoicePrint?Data=")
      expect(sent("InvoicePrint")).to eq("MerchantID" => "2000132", "InvoiceNo" => "OQ13570515", "InvoiceDate" => "2026-12-03",
        "PrintStyle" => 1, "IsShowingDetail" => 1)
    end

    it "accepts raw overrides for the print layout" do
      stub_endpoint("InvoicePrint", "print_url_success")

      client.print_url(invoice_no: "OQ13570515", issued_on: issued_on, extra: {PrintStyle: 2})

      expect(sent("InvoicePrint")).to include("PrintStyle" => 2)
    end

    it "explains that only printed invoices have a page" do
      stub_endpoint("InvoicePrint", "print_url_no_data")

      expect { client.print_url(invoice_no: "OQ13570511", issued_on: issued_on) }
        .to api_error("7", /Only invoices issued with print enabled can be printed/)
    end
  end

  describe "#donation_code_valid?" do
    it "is true for a registered charity" do
      stub_endpoint("CheckLoveCode", "check_love_code")

      expect(client.donation_code_valid?(168_001)).to be(true)
      expect(sent("CheckLoveCode")).to eq("MerchantID" => "2000132", "LoveCode" => "168001")
    end

    it "is false when the Ministry of Finance does not know the code" do
      stub_endpoint("CheckLoveCode", body: TaiwanPayments::Testing.ecpay_invoice_body(client, "RtnCode" => 1, "IsExist" => "N"))

      expect(client.donation_code_valid?("7654321")).to be(false)
    end

    it "answers malformed codes without calling ECPay" do
      expect(["12", "12345678", "abc", nil].map { |code| client.donation_code_valid?(code) }).to all(be(false))
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end

    it "raises when the lookup itself fails, so an outage is not mistaken for a bad code" do
      stub_endpoint("CheckLoveCode", body: TaiwanPayments::Testing.ecpay_invoice_error_body(client, code: 9_000_001, message: "財政部API呼叫失敗"))

      expect { client.donation_code_valid?("168001") }.to api_error("9000001", /Ministry of Finance verification service could not be reached/)
    end
  end

  describe "#mobile_barcode_valid?" do
    it "is true for a registered barcode" do
      stub_endpoint("CheckBarcode", "check_barcode")

      expect(client.mobile_barcode_valid?("/ABC+123")).to be(true)
      expect(sent("CheckBarcode")).to eq("MerchantID" => "2000132", "BarCode" => "/ABC+123")
    end

    it "is false for an unregistered barcode" do
      stub_endpoint("CheckBarcode", body: TaiwanPayments::Testing.ecpay_invoice_body(client, "RtnCode" => 1, "IsExist" => "N"))

      expect(client.mobile_barcode_valid?("/ZZZZZZZ")).to be(false)
    end

    it "answers malformed barcodes without calling ECPay" do
      expect(["ABC+1234", "/abc+123", "", nil].map { |number| client.mobile_barcode_valid?(number) }).to all(be(false))
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end

    it "raises when the lookup itself fails" do
      stub_endpoint("CheckBarcode", body: TaiwanPayments::Testing.ecpay_invoice_error_body(client, code: 9_000_001))

      expect { client.mobile_barcode_valid?("/ABC+123") }.to api_error("9000001")
    end
  end

  describe "instrumentation" do
    it "publishes the plaintext request with customer details masked" do
      events = []
      subscriber = TaiwanPayments::Instrumentation.subscribe { |name, payload| events << [name, payload] }
      stub_endpoint("Issue", "issue_success")

      client.issue(invoice)

      name, payload = events.fetch(0)
      expect(name).to eq("request.taiwan_payments")
      expect(payload).to include(provider: "ECPay", operation: "issue", status: 200, url: endpoint("Issue"))
      expect(payload[:params]).to include("RelateNumber" => "ORD1001", "SalesAmount" => 1050, "CustomerEmail" => "[REDACTED]")
      expect(payload.to_s).not_to include("buyer@example.com", "ejCk326UnaZWKisg")
    ensure
      TaiwanPayments::Instrumentation.unsubscribe(subscriber)
    end
  end
end
