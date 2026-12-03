# frozen_string_literal: true

require "taiwan_payments/glossary"

RSpec.describe TaiwanPayments::Glossary do
  # Stands in for the HTTP client, noting every field name that would have
  # gone over the wire and answering with a canned vendor response.
  let(:recorder) do
    Class.new do
      attr_reader :seen

      def initialize(&responder)
        @responder = responder
        @seen = []
      end

      def post_json(url, payload, log: {})
        note(payload)
        note(log[:params])
        TaiwanPayments::HttpClient::Response.new(status: 200, body: @responder.call(url))
      end
      alias_method :post_form, :post_json

      def note(value)
        case value
        when Hash then value.each { |key, inner| @seen << key.to_s and note(inner) }
        when Array then value.each { |inner| note(inner) }
        end
      end
    end
  end

  def terms(table)
    described_class::TABLES.fetch(table).entries.map(&:term)
  end

  def field_names(value)
    case value
    when Hash then value.flat_map { |key, inner| [key.to_s] + field_names(inner) }
    when Array then value.flat_map { |inner| field_names(inner) }
    else []
    end
  end

  describe "coverage of what the gem sends and receives" do
    # The point of these two examples: adding a vendor field to the code
    # without explaining it in the glossary fails the build.
    it "explains every ECPay payment field" do
      client = payment_client
      http = recorder.new do |url|
        if url.end_with?("QueryTradeInfo/V5")
          TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "ORD1", amount: 100)
        else
          "MerchantID=3002607&MerchantTradeNo=ORD1&TradeNo=2312011234567890&RtnCode=1&RtnMsg=OK"
        end
      end
      recording = payment_client(http: http, platform_id: "3002599")
      url = "https://shop.example/hook"

      checkout = recording.checkout(order_no: "ORD1", amount: 100, description: "Order", items: ["Tea"], return_url: url,
        sub_method: "TAISHIN", ignore_methods: [:atm], order_result_url: "#{url}/result", client_back_url: url,
        payment_info_url: "#{url}/info", client_redirect_url: "#{url}/redirect", item_url: url, remark: "note", store_id: "S1",
        language: :en, extra_paid_info: true, custom_fields: %w[a b c d], atm_expire_days: 3, store_expire: 7,
        store_descriptions: %w[a b c d], installments: [3, 6], redeem: true, union_pay: 0)
      recording.query(order_no: "ORD1")
      recording.refund(order_no: "ORD1", trade_no: "2312011234567890", amount: 100)

      callbacks = %i[atm cvs barcode].flat_map do |method|
        TaiwanPayments::Testing.ecpay_payment_code_notification(client, order_no: "ORD1", amount: 100, payment_method: method).keys
      end
      callbacks += TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1", amount: 100).keys
      # "d" is half of a "&" inside a recorded CustomField value, and
      # "Merchant" is an undocumented duplicate ECPay adds to DoAction errors.
      recorded = Dir[File.join(FixtureHelpers::FIXTURES, "ecpay/payment/*.txt")].flat_map do |path|
        TaiwanPayments::ECPay::ResponseBody.parse(File.read(path)).keys
      end - %w[d Merchant]

      expect((checkout.fields.keys + http.seen + callbacks + recorded).uniq - terms(:ecpay_payment)).to eq([])
    end

    it "explains every NewebPay payment field" do
      client = newebpay_client
      testing = TaiwanPayments::Testing
      http = recorder.new do |url|
        case url.split("/").last
        when "QueryTradeInfo" then testing.newebpay_trade_query_body(client, order_no: "ORD1", amount: 100)
        when "refund" then testing.newebpay_wallet_refund_body(client, order_no: "ORD1", amount: 100)
        else testing.newebpay_credit_action_body(client, order_no: "ORD1", amount: 100)
        end
      end
      recording = newebpay_client(http: http)
      url = "https://shop.example/hook"

      checkout = recording.checkout(order_no: "ORD1", amount: 100, description: "Order", notify_url: url, return_url: "#{url}/return",
        customer_url: "#{url}/code", client_back_url: "#{url}/back", payment_methods: TaiwanPayments::NewebPay::PaymentMethods::SWITCHES.keys,
        installments: [3, 6], redeem: true, email: "a@example.com", email_editable: false, language: :en, expires_on: "2026-12-10",
        trade_limit: 300, comment: "note", three_d_secure: true)
      sent = TaiwanPayments::PhpCompat.parse_query(client.decrypt(checkout.fields["TradeInfo"])).keys
      recording.query(order_no: "ORD1", amount: 100)
      recording.cancel_refund(order_no: "ORD1", amount: 100, trade_no: "26120317500000001")
      recording.void_authorization(order_no: "ORD1", amount: 100)
      wallet_refund = recording.refund_wallet(order_no: "ORD1", amount: 100, payment_method: :line_pay)

      callbacks = [testing.newebpay_payment_notification(client, order_no: "ORD1", amount: 100)]
      callbacks += %i[atm cvs barcode].map { |method| testing.newebpay_payment_code_notification(client, order_no: "ORD1", amount: 100, payment_method: method) }
      received = callbacks.flat_map { |callback| callback.keys + client.notification(callback).raw.keys }
      # What NewebPay's manual prints: a callback, and a query result with its nesting.
      recorded = client.notification(manual_notification_vector[:params]).raw.keys + field_names(JSON.parse(fixture("newebpay/manual/query_response.json")))

      expect((checkout.fields.keys + sent + http.seen + wallet_refund.raw.keys + received + recorded).uniq - terms(:newebpay_payment)).to eq([])
    end

    it "explains every ECPay e-invoice field" do
      fixtures = {"Issue" => "issue_success", "DelayIssue" => "schedule_success", "TriggerIssue" => "trigger_issued",
                  "Invalid" => "void_success", "Allowance" => "allowance_success", "AllowanceInvalid" => "void_allowance_success",
                  "GetIssue" => "find_business", "InvoicePrint" => "print_url_success", "CheckLoveCode" => "check_love_code",
                  "CheckBarcode" => "check_barcode"}
      http = recorder.new { |url| invoice_fixture(fixtures.fetch(url.split("/").last)) }
      client = invoice_client(http: http, platform_id: "3002599")
      invoice = TaiwanPayments::Invoice.new(order_no: "ORD1", buyer: {email: "a@example.com"}, tax_type: :zero_rated,
        customs_clearance: :customs, zero_tax_rate_reason: 71, items: [{name: "Tea", unit_price: 100}])
      day = "2026-12-03"

      client.issue(invoice)
      client.schedule(invoice, days: 3, notify_url: "https://shop.example/hook")
      client.trigger("ORD1")
      client.void(invoice_no: "AB12345678", issued_on: day, reason: "x")
      client.allowance(invoice_no: "AB12345678", issued_on: day, items: [{name: "Tea", unit_price: 10}], email: "a@example.com")
      client.void_allowance(invoice_no: "AB12345678", allowance_no: "1", reason: "x")
      client.find(order_no: "ORD1")
      client.print_url(invoice_no: "AB12345678", issued_on: day)
      client.donation_code_valid?("168001")
      client.mobile_barcode_valid?("/ABC+123")

      keys = {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}
      recorded = Dir[File.join(FixtureHelpers::FIXTURES, "ecpay/invoice/*.json")].flat_map do |path|
        envelope = JSON.parse(File.read(path))
        data = envelope["Data"] ? TaiwanPayments::ECPay::AesCipher.decrypt(envelope["Data"], **keys) : {}
        field_names(envelope) + field_names(data)
      end

      expect((http.seen + recorded).uniq - terms(:ecpay_invoice)).to eq([])
    end

    it "explains every ezPay e-invoice field" do
      testing = TaiwanPayments::Testing
      client = ezpay_client
      # What ezPay's manual prints for each call, down to the lines inside ItemDetail.
      printed = Dir[File.join(FixtureHelpers::FIXTURES, "ezpay/manual/*.json")].to_h do |path|
        envelope = JSON.parse(File.read(path))
        result = JSON.parse(envelope.fetch("Result"))
        [File.basename(path, "_response.json"), [envelope, result, JSON.parse(result.fetch("ItemDetail", "[]"))]]
      end
      manual = {"invoice_issue" => "issue", "invoice_touch_issue" => "trigger", "invoice_invalid" => "void", "allowance_issue" => "allowance",
                "allowance_touch_issue" => "allowance", "allowanceInvalid" => "void_allowance", "invoice_search" => "search"}
      http = recorder.new do |url|
        case (api = url.split("/").last)
        when "checkBarCode" then testing.ezpay_check_body(client, "/ABC+123")
        when "checkLoveCode" then testing.ezpay_check_body(client, "168001")
        # The manual's samples were signed with keys it does not print.
        else testing.ezpay_invoice_body(client, printed.fetch(manual.fetch(api))[1].except("MerchantID", "CheckCode"))
        end
      end
      recording = ezpay_client(http: http)
      invoice = TaiwanPayments::Invoice.new(order_no: "ORD1", buyer: {email: "a@example.com"}, tax_type: :mixed, customs_clearance: :customs,
        remark: "note", items: [{name: "Tea", unit_price: 105, tax_type: :taxable}, {name: "Export", unit_price: 100, tax_type: :zero_rated},
          {name: "Rice", unit_price: 100, tax_type: :exempt}])

      recording.issue(invoice)
      recording.schedule(invoice, days: 3)
      recording.trigger("14061313541640927", order_no: "ORD1", amount: 305)
      recording.void(invoice_no: "AB12345678", reason: "x")
      recording.allowance(invoice_no: "AB12345678", order_no: "ORD1", items: [{name: "Tea", unit_price: 105, tax_type: :taxable}], email: "a@example.com")
      recording.confirm_allowance(allowance_no: "A1", order_no: "ORD1", amount: 105)
      recording.void_allowance(allowance_no: "A1", reason: "x")
      recording.find(order_no: "ORD1", amount: 305)
      recording.find(invoice_no: "AB12345678", random_number: "1234")
      recording.donation_code_valid?("168001")
      recording.mobile_barcode_valid?("/ABC+123")

      checks = ["/ABC+123", "168001"].flat_map do |value|
        answer = JSON.parse(testing.ezpay_check_body(client, value))
        answer.keys + TaiwanPayments::PhpCompat.parse_query(TaiwanPayments::EzPay::AesCipher.decrypt(answer.fetch("Result"), **ezpay_keys)).keys
      end

      expect((http.seen + field_names(printed.values) + checks).uniq - terms(:ezpay_invoice)).to eq([])
    end
  end

  describe "the tables" do
    it "gives every entry a Chinese name, a meaning in English and Japanese, and a place in the gem" do
      described_class.entries.each do |entry|
        expect([entry.zh, entry.en, entry.ja, entry.gem]).to all(match(/\S/)), "incomplete entry: #{entry.term}"
        expect(entry.zh).to match(/\p{Han}/), "#{entry.term} has no Chinese name"
        expect(entry.ja).to match(/[\p{Hiragana}\p{Katakana}]/), "#{entry.term} has no Japanese meaning"
      end
    end

    # A translator must not turn a field name or a value into prose.
    it "keeps the code in a Japanese meaning that its English has" do
      described_class.entries.each do |entry|
        entry.en.scan(/\b[A-Z][a-z]+[A-Z]\w*\b|\b\w+_\w+\b|:\w+/).uniq.each do |identifier|
          expect(entry.ja).to include(identifier), "#{entry.term}: Japanese meaning lost #{identifier}"
        end
      end
    end

    it "keeps every entry on one line, as a Markdown table row must be" do
      described_class.entries.each do |entry|
        expect([entry.term, entry.zh, entry.en, entry.ja, entry.gem].join).not_to include("\n"), "line break in #{entry.term}"
      end
    end

    it "matches the committed docs; run `rake docs:glossary` after editing the YAML" do
      described_class::TABLES.keys.product(%i[en ja]).each do |name, locale|
        path = File.expand_path("../../docs/glossary/#{described_class.file_name(name, locale)}", __dir__)

        expect(File.read(path)).to eq(described_class.markdown(name, locale)), "#{path} is out of date"
      end
    end
  end

  describe ".markdown" do
    it "renders one row per entry under a bilingual heading" do
      page = described_class.markdown(:ecpay_invoice)

      expect(page).to include("# ECPay e-invoice fields / 綠界 B2C 電子發票欄位對照表")
      expect(page).to include("| `RelateNumber` | 特店自訂編號 | Your unique reference for the invoice, up to 50 characters. Usually the order number. | `order_no:` |")
      expect(page.lines.count { |line| line.start_with?("| `") }).to eq(terms(:ecpay_invoice).size)
    end

    it "escapes pipes, which would otherwise end a table cell early" do
      expect(described_class.markdown(:ecpay_payment)).to include(%q(Answer it with "1\|OK".))
    end

    it "sets concept terms as words, not code" do
      expect(described_class.markdown(:concepts)).to include("| **Carrier** | 載具 |")
    end

    it "renders a Japanese page with Japanese meanings" do
      page = described_class.markdown(:ecpay_invoice, :ja)
      entry = described_class.search("RelateNumber").first

      expect(page).to include("# ECPay 電子発票のフィールド一覧", "| 用語 | 中国語 | 意味 | この gem での書き方 |")
      expect(page).to include("| `RelateNumber` | 特店自訂編號 | #{entry.ja} | `order_no:` |")
      expect(page).not_to include(entry.en)
    end

    it "names the Japanese page after its language" do
      expect(described_class.file_name(:ecpay_invoice)).to eq("ecpay-invoice.md")
      expect(described_class.file_name(:ecpay_invoice, :ja)).to eq("ecpay-invoice.ja.md")
    end
  end

  describe ".search" do
    it "finds a vendor field by exact name, in every table that has it" do
      expect(described_class.search("itemname").map { |entry| [entry.table, entry.term] })
        .to eq([[:ecpay_invoice, "ItemName"], [:ecpay_payment, "ItemName"], [:ezpay_invoice, "ItemName"]])
      expect(described_class.search("TradeNo").map(&:table)).to eq(%i[ecpay_payment newebpay_payment])
    end

    it "finds NewebPay's fields, which share few names with ECPay's" do
      expect(described_class.search("TradeSha").map { |entry| [entry.table, entry.gem] }).to eq([[:newebpay_payment, "`client.trade_sha`"]])
      expect(described_class.search("商店取號網址").map(&:term)).to eq(["CustomerURL"])
    end

    it "finds ezPay's fields, and tells its spellings apart" do
      expect(described_class.search("PostData_").map(&:table)).to eq(%i[ezpay_invoice newebpay_payment])
      expect(described_class.search("InvoiceTransNo").map { |entry| [entry.table, entry.gem] })
        .to eq([[:ezpay_invoice, "`ScheduledInvoice#reference`; `trigger`"]])
      expect(described_class.search("折讓課稅別").map(&:term)).to eq(["TaxTypeForMixed"])
    end

    it "finds entries by Chinese name" do
      expect(described_class.search("載具").map(&:term)).to include("Carrier", "CarrierType", "CarrierNum")
    end

    it "finds entries by English meaning or gem attribute" do
      expect(described_class.search("lottery").map(&:term)).to include("Uniform invoice", "IIS_Award_Flag")
      expect(described_class.search("donation_code:").map(&:term)).to include("LoveCode", "Donation code")
    end

    it "finds entries by Japanese meaning" do
      expect(described_class.search("宝くじ").map(&:term)).to include("Uniform invoice")
    end

    it "returns nothing for a blank or unknown query" do
      expect(described_class.search(" ")).to eq([])
      expect(described_class.search("zzzz-not-a-term")).to eq([])
    end
  end
end
