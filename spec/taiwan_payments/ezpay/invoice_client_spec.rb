# frozen_string_literal: true

RSpec.describe TaiwanPayments::EzPay::InvoiceClient do
  subject(:client) { ezpay_client }

  let(:invoice) do
    TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {name: "王小明", email: "buyer@example.com"},
      items: [{name: "Oolong tea", quantity: 2, unit_price: 500}, {name: "Shipping", unit_price: 50}])
  end
  let(:issued_at) { Time.new(2026, 12, 3, 17, 49, 30, "+08:00") }

  def endpoint(path)
    "#{EzPayHelpers::HOST}#{path}"
  end

  def stub_endpoint(path, body, status: 200)
    stub_request(:post, endpoint(path)).to_return(status: status, body: body)
  end

  def issued_body(**options)
    TaiwanPayments::Testing.ezpay_invoice_issued_body(client, order_no: "ORD1001", amount: 1050, issued_at: issued_at, **options)
  end

  def error_body(code, message = "")
    TaiwanPayments::Testing.ezpay_invoice_error_body(code: code, message: message)
  end

  # What ezPay would have read after decrypting the request.
  def sent(path)
    fields = nil
    expect(a_request(:post, endpoint(path)).with { |request|
      fields = TaiwanPayments::Testing.ezpay_invoice_request(client, request.body)
    }).to have_been_made.once
    fields
  end

  def api_error(code, message = nil)
    raise_error(TaiwanPayments::ApiError, *[message].compact) { |error| expect(error.code).to eq(code) }
  end

  describe "construction" do
    let(:keys) { EzPayHelpers::MANUAL_CREDENTIALS }

    it "requires an explicit environment" do
      expect { described_class.new(**keys) }.to raise_error(ArgumentError, /env/)
      expect { described_class.new(**keys, env: :nope) }.to raise_error(TaiwanPayments::ConfigurationError)
    end

    it "requires all three credentials" do
      expect { described_class.new(**keys, merchant_id: "", env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "merchant_id is required")
    end

    it "catches keys of the wrong size up front, without echoing them" do
      expect { described_class.new(**keys, hash_key: "secret-key", env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError, "hash_key must be 32 characters for ezPay (got 10)")
      expect { described_class.new(**keys, hash_iv: "i" * 17, env: :sandbox) }
        .to raise_error(TaiwanPayments::ConfigurationError) { |error|
          expect(error.message_zh).to eq("ezPay 的 hash_iv 必須為 16 個字元（目前 17）")
          expect(error.message_ja).to eq("ezPay の hash_iv は 16 文字である必要があります（現在 17 文字）")
        }
    end

    it "is immutable and hides keys from inspect" do
      expect(client).to be_frozen
      expect(client.inspect).to eq('#<TaiwanPayments::EzPay::InvoiceClient merchant_id="3622183" env=:sandbox>')
    end

    # ezPay reviews each test merchant before switching it on, so there is
    # no shared one to offer.
    it "has no public test merchant" do
      expect(described_class).not_to respond_to(:sandbox)
    end
  end

  describe "the request" do
    before { stub_endpoint("/Api/invoice_issue", issued_body) }

    it "is a form post of the merchant and the encrypted fields, both named with a trailing underscore" do
      client.issue(invoice)

      expect(a_request(:post, endpoint("/Api/invoice_issue")).with { |request|
        form = TaiwanPayments::PhpCompat.parse_query(request.body)
        expect(request.headers["Content-Type"]).to eq("application/x-www-form-urlencoded")
        expect(form.keys).to eq(%w[MerchantID_ PostData_])
        expect(form["MerchantID_"]).to eq("3622183")
        expect(form["PostData_"]).to match(/\A(\h{64})+\z/)
      }).to have_been_made.once
    end

    it "asks for JSON, names the API's version and stamps the time" do
      client.issue(invoice)

      fields = sent("/Api/invoice_issue")
      expect(fields.keys.first(3)).to eq(%w[RespondType Version TimeStamp])
      expect(fields).to include("RespondType" => "JSON", "Version" => "1.5")
      expect(fields["TimeStamp"].to_i).to be_within(5).of(Time.now.to_i)
    end

    it "encrypts the fields the mapper builds" do
      client.issue(invoice)

      expect(sent("/Api/invoice_issue").except("RespondType", "Version", "TimeStamp"))
        .to eq(TaiwanPayments::EzPay::InvoiceMapper.issue(invoice).transform_values(&:to_s))
    end

    it "talks to the production host in production" do
      production = described_class.new(**EzPayHelpers::MANUAL_CREDENTIALS, env: :production)
      stub = stub_request(:post, "https://inv.ezpay.com.tw/Api/invoice_issue").to_return(body: issued_body)

      production.issue(invoice)

      expect(stub).to have_been_requested
    end

    # Appendix 1 of the manual prints a request and the PostData_ it becomes.
    # Its amounts do not follow from its items, so they are passed as given.
    it "reproduces the manual's sample request byte for byte" do
      vector = manual_issue_vector
      sample = TaiwanPayments::Invoice.new(order_no: "201409170000001", remark: "備註",
        buyer: {name: "王大品", tax_id: "54352706", address: "台北市南港區南港路二段97號8樓", email: "54352706@pay2go.com"},
        items: [{name: "商品一", unit: "個", unit_price: 300}, {name: "商品二", quantity: 2, unit: "個", unit_price: 100}])
      allow(Time).to receive(:now).and_return(Time.at(1_444_963_784))

      client.issue(sample, extra: vector[:params].slice("Version", "Amt", "TaxAmt", "ItemPrice", "ItemAmt"))

      expect(sent("/Api/invoice_issue")).to eq(vector[:params])
      expect(a_request(:post, endpoint("/Api/invoice_issue"))
        .with(body: {"MerchantID_" => "3622183", "PostData_" => vector[:post_data]})).to have_been_made.once
    end
  end

  describe "#issue" do
    it "returns the invoice ezPay issued" do
      stub_endpoint("/Api/invoice_issue", issued_body(invoice_no: "DS12223139", random_number: "4253"))

      result = client.issue(invoice)

      expect(result).to have_attributes(invoice_no: "DS12223139", random_number: "4253", issued_at: issued_at)
      expect(result.raw).to be_frozen.and include("Status" => "SUCCESS", "Message" => "電子發票開立成功", "MerchantOrderNo" => "ORD1001")
    end

    # The manual's sample was signed with a key it does not print, so its
    # fields are signed again here with the client's.
    it "reads a response of the shape printed in the manual" do
      printed = JSON.parse(JSON.parse(ezpay_manual("issue_response.json")).fetch("Result")).except("CheckCode", "MerchantID")
      stub_endpoint("/Api/invoice_issue", TaiwanPayments::Testing.ezpay_invoice_body(client, printed))

      result = client.issue(invoice)

      expect(result).to have_attributes(invoice_no: "DS12223139", random_number: "4253", issued_at: Time.new(2015, 11, 3, 17, 58, 36, "+08:00"))
      expect(result.raw).to include("TotalAmt" => 348, "BarCode" => "10412DS122231394253", "InvoiceTransNo" => "15110317583641325")
    end

    it "refuses an answer whose CheckCode does not match" do
      stub_endpoint("/Api/invoice_issue", ezpay_manual("issue_response.json"))

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::SignatureError, "ezPay response failed CheckCode verification")
    end

    it "refuses a success that carries no CheckCode at all" do
      ['"not json"', "[]", "null", '"[1]"', '"{}"'].each do |result|
        stub_endpoint("/Api/invoice_issue", %({"Status":"SUCCESS","Message":"","Result":#{result}}))

        expect { client.issue(invoice) }.to raise_error(TaiwanPayments::SignatureError)
      end
    end

    it "passes raw ezPay fields through" do
      stub_endpoint("/Api/invoice_issue", issued_body)

      client.issue(invoice, extra: {"KioskPrintFlag" => "1", :TransNum => "23092714215835071"})

      expect(sent("/Api/invoice_issue")).to include("KioskPrintFlag" => "1", "TransNum" => "23092714215835071")
    end

    it "explains a reused order number in every language" do
      stub_endpoint("/Api/invoice_issue", error_body("LIB10003", "商店自訂編號重覆"))

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error|
        expect(error).to have_attributes(code: "LIB10003", provider: "ezPay")
        expect(error.message).to eq("ezPay error LIB10003: This MerchantOrderNo already has an invoice.")
        expect(error.message_zh).to eq("ezPay 錯誤 LIB10003：商店自訂編號重覆")
        expect(error.message_ja).to eq("ezPay エラー LIB10003：この MerchantOrderNo の発票はすでに存在します。")
        expect(error.raw).to include("Status" => "LIB10003")
      }
    end

    it "falls back to ezPay's own wording for codes without a translation" do
      stub_endpoint("/Api/invoice_issue", error_body("XYZ99999", "系統忙碌中"))

      expect { client.issue(invoice) }.to api_error("XYZ99999", "ezPay error XYZ99999: 系統忙碌中")
    end

    it "does not call ezPay when the invoice is invalid" do
      long_order = TaiwanPayments::Invoice.new(order_no: "ORD-1003", buyer: {email: "buyer@example.com"}, items: [{name: "Tea", unit_price: 100}])

      expect { client.issue(long_order) }.to raise_error(TaiwanPayments::ValidationError, /order_no \(MerchantOrderNo\)/)
      expect(a_request(:any, /ezpay/)).not_to have_been_made
    end
  end

  describe "failures below the invoice itself" do
    it "explains wrong keys" do
      stub_endpoint("/Api/invoice_issue", error_body("KEY10002", "資料解密錯誤"))

      expect { client.issue(invoice) }.to api_error("KEY10002", /could not decrypt PostData_.*padded to a 32-byte block/)
    end

    it "raises HttpError for a body that is not ezPay's JSON" do
      stub_endpoint("/Api/invoice_issue", "<!DOCTYPE html><html><body>Server Error</body></html>", status: 500)

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::HttpError, "unexpected response from ezPay (HTTP 500)") { |error|
        expect(error).to have_attributes(status: 500, body: a_string_including("Server Error"))
        expect(error.message_zh).to eq("ezPay 回應格式不符預期（HTTP 500）")
      }
    end

    it "raises HttpError for JSON of the wrong shape" do
      ['["nope"]', '{"message":"maintenance"}', "null"].each do |body|
        stub_endpoint("/Api/invoice_issue", body)

        expect { client.issue(invoice) }.to raise_error(TaiwanPayments::HttpError)
      end
    end

    # ezPay fills Result only on success. Integrators have seen an empty
    # string, an empty list and no Result at all beside an error code.
    it "reads a refusal whatever stands in for its Result" do
      ['"Result":""', '"Result":[]', '"Result":null', '"Extra":1'].each do |result|
        stub_endpoint("/Api/invoice_issue", %({"Status":"INV10013","Message":"欄位資料格式錯誤-Version",#{result}}))

        expect { client.issue(invoice) }.to api_error("INV10013")
      end
    end

    it "raises TransportError when ezPay cannot be reached, without retrying" do
      stub = stub_request(:post, endpoint("/Api/invoice_issue")).to_timeout

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::TransportError)
      expect(stub).to have_been_requested.once
    end
  end

  describe "#schedule" do
    let(:held_body) do
      TaiwanPayments::Testing.ezpay_invoice_body(client, "InvoiceTransNo" => "26120317493000001", "MerchantOrderNo" => "ORD1001",
        "TotalAmt" => 1050, "RandomNum" => "", "CreateTime" => "")
    end

    before { stub_endpoint("/Api/invoice_issue", held_body) }

    it "holds the invoice until triggered by default" do
      result = client.schedule(invoice)

      expect(result).to have_attributes(reference: "26120317493000001")
      expect(result.raw).to be_frozen.and include("MerchantOrderNo" => "ORD1001")
      expect(sent("/Api/invoice_issue")).to include("Status" => "0", "CreateStatusTime" => "", "TotalAmt" => "1050")
    end

    it "has ezPay issue it on a given day" do
      client.schedule(invoice, on: Date.new(2026, 12, 24))

      expect(sent("/Api/invoice_issue")).to include("Status" => "3", "CreateStatusTime" => "2026-12-24")
    end

    it "counts days from today in Taiwan" do
      allow(Time).to receive(:now).and_return(Time.utc(2026, 12, 3, 17, 30))

      client.schedule(invoice, days: 7, extra: {"Comment" => "after the return period"})

      expect(sent("/Api/invoice_issue")).to include("Status" => "3", "CreateStatusTime" => "2026-12-11", "Comment" => "after the return period")
    end

    it "refuses an answer whose CheckCode does not match" do
      stub_endpoint("/Api/invoice_issue", held_body.sub(/[0-9A-F]{64}/) { |code| code.reverse })

      expect { client.schedule(invoice) }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "takes a day or a number of days, not both" do
      expect { client.schedule(invoice, on: "2026-12-24", days: 7) }.to raise_error(ArgumentError, "pass on: or days:, not both")
    end
  end

  describe "#trigger" do
    it "issues the held invoice and returns it" do
      stub_endpoint("/Api/invoice_touch_issue", issued_body)

      result = client.trigger("26120317493000001", order_no: "ORD1001", amount: 1050)

      expect(result).to have_attributes(invoice_no: "AB12345678", random_number: "1234", issued_at: issued_at)
      expect(sent("/Api/invoice_touch_issue")).to include("Version" => "1.0", "TransNum" => "", "InvoiceTransNo" => "26120317493000001",
        "MerchantOrderNo" => "ORD1001", "TotalAmt" => "1050")
    end

    it "reads a response of the shape printed in the manual" do
      printed = JSON.parse(JSON.parse(ezpay_manual("trigger_response.json")).fetch("Result")).except("CheckCode")
      stub_endpoint("/Api/invoice_touch_issue", TaiwanPayments::Testing.ezpay_invoice_body(client, printed))

      expect(client.trigger("14092217121396096", order_no: "201409221711472316", amount: 500))
        .to have_attributes(invoice_no: "AB10000001", random_number: "0142", issued_at: Time.new(2014, 9, 22, 17, 12, 13, "+08:00"))
    end

    it "refuses an answer whose CheckCode does not match" do
      stub_endpoint("/Api/invoice_touch_issue", ezpay_manual("trigger_response.json"))

      expect { client.trigger("14092217121396096", order_no: "201409221711472316", amount: 500) }
        .to raise_error(TaiwanPayments::SignatureError)
    end

    it "validates before calling ezPay" do
      expect { client.trigger(nil, order_no: "ORD1001", amount: 1050) }
        .to raise_error(TaiwanPayments::ValidationError, "reference (InvoiceTransNo) is required")
      expect { client.trigger("1", order_no: "", amount: 1050) }.to raise_error(TaiwanPayments::ValidationError, /order_no \(MerchantOrderNo\)/)
      expect { client.trigger("1", order_no: "ORD1001", amount: 10.5) }.to raise_error(TaiwanPayments::ValidationError, /amount \(TotalAmt\)/)
      expect(a_request(:any, /ezpay/)).not_to have_been_made
    end
  end

  describe "#void" do
    it "voids the invoice" do
      stub_endpoint("/Api/invoice_invalid", ezpay_manual("void_response.json"))

      expect(client.void(invoice_no: "OU00122220", reason: "customer cancelled")).to be(true)
      expect(sent("/Api/invoice_invalid").except("TimeStamp")).to eq("RespondType" => "JSON", "Version" => "1.0",
        "InvoiceNumber" => "OU00122220", "InvalidReason" => "customer cancelled")
    end

    it "reports an invoice that is already void" do
      stub_endpoint("/Api/invoice_invalid", error_body("LIB10005", "發票已作廢過"))

      expect { client.void(invoice_no: "OU00122220", reason: "again") }
        .to api_error("LIB10005", "ezPay error LIB10005: The invoice has already been voided.")
    end

    it "validates before calling ezPay" do
      expect { client.void(invoice_no: "OU0012222", reason: "x") }.to raise_error(TaiwanPayments::ValidationError, /invoice_no \(InvoiceNumber\)/)
      expect { client.void(invoice_no: "OU00122220", reason: " ") }.to raise_error(TaiwanPayments::ValidationError, "reason (InvalidReason) is required")
      expect { client.void(invoice_no: "OU00122220", reason: "x" * 21) }.to raise_error(TaiwanPayments::ValidationError, /reason \(InvalidReason\) must be at most 20/)
      expect { client.void(invoice_no: "OU00122220", reason: "客人取消了訂單") }.to raise_error(TaiwanPayments::ValidationError, /reason \(InvalidReason\) must be at most 6/)
      expect(a_request(:any, /ezpay/)).not_to have_been_made
    end
  end

  describe "#allowance" do
    it "issues a credit note and reports what is left of the invoice" do
      stub_endpoint("/Api/allowance_issue", ezpay_manual("allowance_response.json"))

      result = client.allowance(invoice_no: "AB10000001", order_no: "202E19", items: [{name: "Shipping", unit_price: 500}],
        email: "buyer@example.com")

      # The manual's sample answer leaves the invoice number out.
      expect(result).to have_attributes(allowance_no: "A151015111705007", invoice_no: "AB10000001", remaining_amount: 0, issued_at: nil)
      expect(result.raw).to be_frozen.and include("AllowanceAmt" => "500")
      expect(sent("/Api/allowance_issue")).to include("Version" => "1.3", "InvoiceNo" => "AB10000001", "MerchantOrderNo" => "202E19",
        "BuyerEmail" => "buyer@example.com", "TotalAmt" => "500", "Status" => "1")
    end

    it "prefers the invoice number ezPay answers with" do
      stub_endpoint("/Api/allowance_issue", TaiwanPayments::Testing.ezpay_invoice_body(client, "AllowanceNo" => "A1", "InvoiceNumber" => "ZZ00000001"))

      expect(client.allowance(invoice_no: "AB10000001", order_no: "ORD1", items: [{name: "Tea", unit_price: 105}]))
        .to have_attributes(invoice_no: "ZZ00000001", remaining_amount: nil)
    end

    it "can wait for the buyer to agree" do
      stub_endpoint("/Api/allowance_issue", ezpay_manual("allowance_response.json"))

      client.allowance(invoice_no: "AB10000001", order_no: "202E19", items: [{name: "Tea", unit_price: 500}], confirm: false,
        extra: {"TaxTypeForMixed" => "1"})

      expect(sent("/Api/allowance_issue")).to include("Status" => "0", "TaxTypeForMixed" => "1")
    end
  end

  describe "#confirm_allowance and #cancel_allowance" do
    before { stub_endpoint("/Api/allowance_touch_issue", ezpay_manual("allowance_response.json")) }

    it "confirms an allowance the buyer agreed to" do
      expect(client.confirm_allowance(allowance_no: "A151015111705007", order_no: "202E19", amount: 500)).to be(true)
      expect(sent("/Api/allowance_touch_issue").except("TimeStamp")).to eq("RespondType" => "JSON", "Version" => "1.0",
        "AllowanceStatus" => "C", "AllowanceNo" => "A151015111705007", "MerchantOrderNo" => "202E19", "TotalAmt" => "500")
    end

    it "withdraws one the buyer did not" do
      expect(client.cancel_allowance(allowance_no: "A151015111705007", order_no: "202E19", amount: 500)).to be(true)
      expect(sent("/Api/allowance_touch_issue")).to include("AllowanceStatus" => "D")
    end

    it "requires the allowance number" do
      expect { client.confirm_allowance(allowance_no: nil, order_no: "202E19", amount: 500) }
        .to raise_error(TaiwanPayments::ValidationError, "allowance_no (AllowanceNo) is required")
    end
  end

  describe "#void_allowance" do
    it "voids the credit note" do
      stub_endpoint("/Api/allowanceInvalid", ezpay_manual("void_allowance_response.json"))

      expect(client.void_allowance(allowance_no: "A180528095517632", reason: "輸入錯誤")).to be(true)
      expect(sent("/Api/allowanceInvalid").except("TimeStamp")).to eq("RespondType" => "JSON", "Version" => "1.0",
        "AllowanceNo" => "A180528095517632", "InvalidReason" => "輸入錯誤")
    end

    it "requires the allowance number" do
      expect { client.void_allowance(allowance_no: "", reason: "x") }
        .to raise_error(TaiwanPayments::ValidationError, "allowance_no (AllowanceNo) is required")
    end
  end

  describe "#find" do
    let(:found) do
      JSON.parse(JSON.parse(ezpay_manual("search_response.json")).fetch("Result")).except("CheckCode", "MerchantID")
    end

    it "looks an invoice up by order number and total" do
      stub_endpoint("/Api/invoice_search", TaiwanPayments::Testing.ezpay_invoice_body(client, found))

      record = client.find(order_no: "1580696208", amount: 1400)

      expect(sent("/Api/invoice_search").except("TimeStamp")).to eq("RespondType" => "JSON", "Version" => "1.3", "SearchType" => "1",
        "MerchantOrderNo" => "1580696208", "TotalAmt" => "1400")
      expect(record).to have_attributes(
        invoice_no: "BA00000007", order_no: "1580696208", total: 1400, tax_amount: 67, random_number: "4234",
        issued_at: Time.new(2020, 2, 3, 10, 23, 25, "+08:00"), carrier_type: nil, carrier_number: nil, donation_code: nil,
        voided?: false, uploaded?: true, printed?: true, remaining_allowance_amount: nil
      )
      expect(record.buyer).to have_attributes(name: "許功蓋", tax_id: nil, email: nil)
      expect(record.raw).to be_frozen.and include("Status" => "SUCCESS", "Category" => "B2C", "InvoiceStatus" => "1")
      expect(JSON.parse(record.raw["ItemDetail"]).map { |item| item["ItemAmount"] }).to eq([100, 400, 900])
    end

    it "looks an invoice up by its number and random number" do
      stub_endpoint("/Api/invoice_search", TaiwanPayments::Testing.ezpay_invoice_body(client,
        found.merge("InvoiceStatus" => "2", "UploadStatus" => "0", "PrintFlag" => "N", "CarrierType" => "0", "CarrierNum" => "/ABC+123",
          "LoveCode" => "", "BuyerUBN" => "54352706")))

      record = client.find(invoice_no: "BA00000007", random_number: "4234")

      expect(sent("/Api/invoice_search")).to include("SearchType" => "0", "InvoiceNumber" => "BA00000007", "RandomNum" => "4234")
      expect(record).to have_attributes(voided?: true, uploaded?: false, printed?: false, carrier_type: :mobile_barcode,
        carrier_number: "/ABC+123")
      expect(record.buyer.tax_id).to eq("54352706")
    end

    it "returns nil when ezPay has no such invoice" do
      stub_endpoint("/Api/invoice_search", error_body("INV20006", "查無發票資料"))

      expect(client.find(order_no: "NOPE", amount: 1)).to be_nil
    end

    it "raises other refusals" do
      stub_endpoint("/Api/invoice_search", error_body("KEY10002", "資料解密錯誤"))

      expect { client.find(order_no: "ORD1", amount: 1) }.to api_error("KEY10002")
    end

    # The manual's sample was signed with a key it does not print, so it
    # stands in for an answer that is not ezPay's.
    it "refuses an answer whose CheckCode does not match" do
      stub_endpoint("/Api/invoice_search", ezpay_manual("search_response.json"))

      expect { client.find(order_no: "1580696208", amount: 1400) }
        .to raise_error(TaiwanPayments::SignatureError, "ezPay response failed CheckCode verification") { |error|
          expect(error.message_zh).to eq("ezPay 回應的 CheckCode 驗證失敗")
        }
    end

    it "needs one complete pair of search terms" do
      [{}, {order_no: "ORD1"}, {invoice_no: "BA00000007"}, {amount: 100, random_number: "4234"}].each do |terms|
        expect { client.find(**terms) }.to raise_error(ArgumentError, "pass order_no: with amount:, or invoice_no: with random_number:")
      end
      expect { client.find(invoice_no: "nope", random_number: "4234") }.to raise_error(TaiwanPayments::ValidationError, /invoice_no/)
    end
  end

  describe "#mobile_barcode_valid?" do
    subject(:client) { ezpay_check_client }

    let(:path) { "/Api_inv_application/checkBarCode" }

    it "asks ezPay whether the Ministry of Finance knows the barcode" do
      stub_endpoint(path, TaiwanPayments::Testing.ezpay_check_body(client, "/ABC+123"))

      expect(client.mobile_barcode_valid?("/ABC+123")).to be(true)
    end

    it "is false for one that is not registered" do
      stub_endpoint(path, TaiwanPayments::Testing.ezpay_check_body(client, "/ABC+123", exists: false))

      expect(client.mobile_barcode_valid?("/ABC+123")).to be(false)
    end

    # EZP_BDV_1.0.1 prints one exchange in full, made with the keys it prints.
    it "sends the manual's sample request and reads the manual's sample answer" do
      vector = manual_barcode_check_vector
      allow(Time).to receive(:now).and_return(Time.at(1_589_261_733))
      stub_endpoint(path, JSON.generate("Status" => "SUCCESS", "Message" => "查詢成功", "APIID" => "barCodeCheck", "Version" => "1.0",
        "MerchantID" => "3883991", "Result" => vector[:result], "CheckCode" => vector[:check_code]))

      expect(client.mobile_barcode_valid?("/AAA.CCC")).to be(false)
      expect(a_request(:post, endpoint(path)).with(body: {"MerchantID_" => "3883991", "Version" => "1.0", "RespondType" => "JSON",
                                                          "PostData_" => vector[:post_data], "CheckValue" => vector[:check_value]})).to have_been_made.once
    end

    it "answers a malformed barcode without calling ezPay" do
      expect(["ABC+1234", "/abc+123", "", nil].map { |number| client.mobile_barcode_valid?(number) }).to all(be(false))
      expect(a_request(:any, /ezpay/)).not_to have_been_made
    end

    it "refuses an answer that was not signed with the merchant's keys" do
      stub_endpoint(path, TaiwanPayments::Testing.ezpay_check_body(ezpay_client, "/ABC+123"))

      expect { client.mobile_barcode_valid?("/ABC+123") }.to raise_error(TaiwanPayments::SignatureError)
    end

    it "raises when the Ministry of Finance cannot be reached" do
      stub_endpoint(path, error_body("CBC10004", "財政部大平台網路連線異常"))

      expect { client.mobile_barcode_valid?("/ABC+123") }
        .to api_error("CBC10004", /could not reach the Ministry of Finance's e-invoice platform/)
    end
  end

  describe "#donation_code_valid?" do
    subject(:client) { ezpay_check_client }

    let(:path) { "/Api_inv_application/checkLoveCode" }

    it "asks ezPay whether the code belongs to a charity" do
      stub_endpoint(path, TaiwanPayments::Testing.ezpay_check_body(client, "919"))

      expect(client.donation_code_valid?("919")).to be(true)
    end

    it "sends the manual's sample request and reads the manual's sample answer" do
      vector = manual_donation_code_check_vector
      allow(Time).to receive(:now).and_return(Time.at(1_589_511_440))
      stub_endpoint(path, JSON.generate("Status" => "SUCCESS", "Message" => "查詢成功", "APIID" => "LoveCodeCheck", "Version" => "1.0",
        "MerchantID" => "3883991", "Result" => vector[:result], "CheckCode" => vector[:check_code]))

      expect(client.donation_code_valid?("01234")).to be(false)
      expect(a_request(:post, endpoint(path)).with(body: hash_including("PostData_" => vector[:post_data], "CheckValue" => vector[:check_value])))
        .to have_been_made.once
    end

    it "answers a malformed code without calling ezPay" do
      expect(["12", "12345678", "abc", nil].map { |code| client.donation_code_valid?(code) }).to all(be(false))
      expect(a_request(:any, /ezpay/)).not_to have_been_made
    end
  end
end
