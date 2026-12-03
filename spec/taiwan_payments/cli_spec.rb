# frozen_string_literal: true

require "taiwan_payments/cli"
require "tmpdir"

RSpec.describe TaiwanPayments::CLI do
  let(:out) { StringIO.new }
  let(:err) { StringIO.new }
  let(:env) { {} }
  let(:opened) { [] }

  def run(*argv, stdin: "")
    described_class.new(argv, out: out, err: err, stdin: StringIO.new(stdin), env: env, opener: ->(path) { opened << path }).run
  end

  describe "help and version" do
    it "prints usage when given nothing, or asked" do
      [[], ["help"], ["-h"], ["--help"]].each do |argv|
        out.truncate(out.rewind)

        expect(run(*argv)).to eq(0)
        expect(out.string).to start_with("Usage: taiwan_payments COMMAND [options]").and include("ecpay checkout", "ECPAY_INVOICE_HASH_KEY")
      end
    end

    it "prints the version" do
      expect(run("version")).to eq(0)
      expect(run("--version")).to eq(0)
      expect(run("-v")).to eq(0)
      expect(out.string).to eq("#{TaiwanPayments::VERSION}\n" * 3)
    end

    it "rejects unknown commands with usage and exit status 2" do
      expect(run("refund-everything")).to eq(2)
      expect(err.string).to start_with("unknown command: refund-everything\n\nUsage:")
      expect(run("ecpay", "teleport")).to eq(2)
      expect(run("ecpay")).to eq(2)
      expect(run("newebpay", "teleport")).to eq(2)
      expect(run("ezpay", "teleport")).to eq(2)
      expect(err.string).to include('unknown ecpay command: "teleport"', "unknown ecpay command: nil", 'unknown newebpay command: "teleport"',
        'unknown ezpay command: "teleport"')
      expect(out.string).to be_empty
    end

    it "rejects unknown options and missing arguments" do
      expect(run("ecpay", "checkout", "--bogus")).to eq(2)
      expect(run("glossary")).to eq(2)
      expect(run("ecpay", "query")).to eq(2)
      expect(err.string).to include("invalid option: --bogus", "missing TERM", "missing ORDER_NO")
    end
  end

  describe "glossary" do
    it "explains a vendor field with its Chinese name and where it lives in the gem" do
      expect(run("glossary", "RelateNumber")).to eq(0)
      expect(out.string).to eq(<<~TEXT)
        RelateNumber  特店自訂編號  [ECPay e-invoice fields]
          Your unique reference for the invoice, up to 50 characters. Usually the order number.
          In this gem: order_no:

      TEXT
    end

    it "explains it in Japanese with --ja" do
      entry = TaiwanPayments::Glossary.search("RelateNumber").first

      expect(run("--ja", "glossary", "RelateNumber")).to eq(0)
      expect(out.string).to eq(<<~TEXT)
        RelateNumber  特店自訂編號  [ECPay 電子発票のフィールド一覧]
          #{entry.ja}
          この gem では: order_no:

      TEXT
    end

    it "searches by Chinese term" do
      expect(run("glossary", "載具")).to eq(0)
      expect(out.string).to include("Carrier  載具  [Taiwan payment and invoice terms]", "CarrierType  載具類別  [ECPay e-invoice fields]")
    end

    it "fails when nothing matches" do
      expect(run("glossary", "blockchain")).to eq(1)
      expect(err.string).to eq(%(No glossary entry matches "blockchain".\n))
    end
  end

  describe "tax-id" do
    it "accepts a valid tax ID" do
      expect(run("tax-id", "53538851")).to eq(0)
      expect(out.string).to eq("53538851 is a valid tax ID (統一編號).\n")
    end

    it "fails for an invalid one" do
      expect(run("tax-id", "12345678")).to eq(1)
      expect(err.string).to include("12345678 is not a valid tax ID")
    end
  end

  describe "ecpay mac" do
    let(:vector) { official_check_mac_vector }
    let(:form_body) { TaiwanPayments::PhpCompat.http_build_query(vector[:params]) }

    it "computes the documented signature from a URL-encoded form body" do
      expect(run("ecpay", "mac", form_body)).to eq(0)
      expect(out.string).to eq("#{vector[:expected]}\n")
    end

    it "computes it from JSON" do
      expect(run("ecpay", "mac", JSON.generate(vector[:params].merge("TotalAmount" => 30_000)))).to eq(0)
      expect(out.string).to eq("#{vector[:expected]}\n")
    end

    it "reads the parameters from standard input" do
      expect(run("ecpay", "mac", "-", stdin: "#{form_body}\n")).to eq(0)
      expect(out.string).to eq("#{vector[:expected]}\n")
    end

    it "verifies a signature that is included, ignoring its letter case" do
      expect(run("ecpay", "mac", "#{form_body}&CheckMacValue=#{vector[:expected].downcase}")).to eq(0)
      expect(out.string).to eq("CheckMacValue is valid.\n")
    end

    it "shows the expected value when the signature does not match" do
      expect(run("ecpay", "mac", "#{form_body}&CheckMacValue=ABC")).to eq(1)
      expect(err.string).to include("CheckMacValue does NOT match.", "given:    ABC", "expected: #{vector[:expected]}")
    end

    it "verifies a recorded query response with --raw, even with an ampersand inside a value" do
      body = fixture("ecpay/payment/query_unpaid.txt").strip

      expect(body).to include("CustomField1=").and include("&d")
      expect(run("ecpay", "mac", "--raw", body)).to eq(0)
      expect(out.string).to eq("CheckMacValue is valid.\n")
    end

    it "takes values as typed with --raw, where the default would URL-decode them" do
      signature = TaiwanPayments::ECPay::CheckMacValue.generate({"a" => "50%+off"}, hash_key: "pwFHCqoQZGmho4w6", hash_iv: "EkRm7iFT261dpevs")

      expect(run("ecpay", "mac", "--raw", "a=50%+off")).to eq(0)
      expect(run("ecpay", "mac", "--raw", "a=50%+off&CheckMacValue=#{signature}")).to eq(0)
      expect(run("ecpay", "mac", "--raw", "a=50%+off&CheckMacValue=ABC")).to eq(1)
      expect(out.string).to eq("#{signature}\nCheckMacValue is valid.\n")
    end

    it "signs with keys from the environment" do
      env.merge!("ECPAY_MERCHANT_ID" => "1", "ECPAY_HASH_KEY" => "k" * 16, "ECPAY_HASH_IV" => "i" * 16)

      expect(run("ecpay", "mac", "a=1")).to eq(0)
      expect(out.string.strip).to eq(TaiwanPayments::ECPay::CheckMacValue.generate({"a" => "1"}, hash_key: "k" * 16, hash_iv: "i" * 16))
    end

    it "rejects malformed JSON" do
      expect(run("ecpay", "mac", "{nope")).to eq(2)
      expect(err.string).to start_with("PARAMS looks like JSON but could not be parsed")
    end
  end

  describe "ecpay decrypt" do
    let(:official_ciphertext) { "uvI4yrErM37XNQkXGAgRgJAgHn2t72jahaMZzYhWL1HmvH4WV18VJDP2i9pTbC+tby5nxVExLLFyAkbjbS2Dvg==" }

    it "decrypts ECPay's documented example" do
      expect(run("ecpay", "decrypt", official_ciphertext)).to eq(0)
      expect(JSON.parse(out.string)).to eq("Name" => "Test", "ID" => "A123456789")
    end

    it "accepts a whole response body, from an argument or standard input" do
      expect(run("ecpay", "decrypt", invoice_fixture("issue_success").strip)).to eq(0)
      expect(run("ecpay", "decrypt", "-", stdin: invoice_fixture("void_success"))).to eq(0)
      expect(out.string).to include('"InvoiceNo": "OQ13570511"', '"RtnMsg": "開立發票成功"', '"RtnMsg": "作廢發票成功"')
    end

    it "explains that the keys are wrong when the data will not decrypt" do
      env.merge!("ECPAY_INVOICE_MERCHANT_ID" => "1", "ECPAY_INVOICE_HASH_KEY" => "k" * 16, "ECPAY_INVOICE_HASH_IV" => "i" * 16)

      expect(run("ecpay", "decrypt", official_ciphertext)).to eq(1)
      expect(err.string).to start_with("Error: could not decrypt ECPay data").and include("check hash_key and hash_iv")
    end

    it "rejects malformed JSON" do
      expect(run("ecpay", "decrypt", "{nope")).to eq(2)
      expect(err.string).to start_with("DATA looks like JSON but could not be parsed")
    end
  end

  describe "ecpay checkout" do
    around do |example|
      Dir.mktmpdir("taiwan_payments_cli") do |directory|
        @directory = directory
        example.run
      end
    end

    let(:path) { File.join(@directory, "checkout.html") }

    it "writes a self-submitting page for a test payment and says how to pay" do
      expect(run("ecpay", "checkout", "--order-no", "CLI1001", "--amount", "250", "--item", "Oolong tea", "--output", path)).to eq(0)

      page = File.read(path)
      expect(page).to start_with("<!doctype html>\n<meta charset=\"utf-8\">")
      expect(page).to include('action="https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"', 'name="MerchantTradeNo" value="CLI1001"',
        'name="TotalAmount" value="250"', 'name="ItemName" value="Oolong tea"', 'name="ChoosePayment" value="ALL"', "<script>")
      expect(out.string).to include("Order CLI1001 for NT$250: checkout page written to #{path}", "Test card: 4311-9522-2222-2222",
        "taiwan_payments ecpay query CLI1001")
      expect(opened).to be_empty
    end

    it "opens the page in a browser on request" do
      expect(run("ecpay", "checkout", "--output", path, "--open")).to eq(0)
      expect(opened).to eq([path])
    end

    it "accepts a payment method and a callback URL" do
      run("ecpay", "checkout", "--output", path, "--method", "atm", "--return-url", "https://shop.example/hook")

      expect(File.read(path)).to include('name="ChoosePayment" value="ATM"', 'name="ReturnURL" value="https://shop.example/hook"')
    end

    it "writes to the temporary directory by default" do
      allow(Dir).to receive(:tmpdir).and_return(@directory)

      expect(run("ecpay", "checkout", "--order-no", "CLI1002")).to eq(0)
      expect(File).to exist(File.join(@directory, "taiwan_payments_checkout_CLI1002.html"))
    end

    it "reports invalid input without writing anything" do
      expect(run("ecpay", "checkout", "--output", path, "--method", "bitcoin")).to eq(1)
      expect(err.string).to start_with("Error: payment_method")
      expect(File).not_to exist(path)
    end

    it "targets production with keys from the environment, without advertising the test card" do
      env.merge!("ECPAY_MERCHANT_ID" => "1234567", "ECPAY_HASH_KEY" => "k" * 16, "ECPAY_HASH_IV" => "i" * 16)

      expect(run("--production", "ecpay", "checkout", "--output", path)).to eq(0)
      expect(File.read(path)).to include('action="https://payment.ecpay.com.tw/Cashier/AioCheckOut/V5"', 'name="MerchantID" value="1234567"')
      expect(out.string).not_to include("Test card")
    end
  end

  describe "ecpay query" do
    let(:client) { payment_client }
    let(:url) { "#{ECPayHelpers::PAYMENT_HOST}/Cashier/QueryTradeInfo/V5" }

    it "prints the state of a paid order" do
      stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "CLI1001",
        amount: 250, trade_no: "2612031825460001", paid_at: Time.new(2026, 12, 3, 18, 30, 0, "+08:00")))

      expect(run("ecpay", "query", "CLI1001")).to eq(0)
      expect(out.string).to eq("CLI1001: paid (TradeStatus 1), NT$250, ECPay trade no 2612031825460001, paid at 2026-12-03 18:30:00 +0800\n")
    end

    it "prints an unpaid order without a payment time" do
      stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "CLI1001", amount: 250, status: :unpaid))

      expect(run("ecpay", "query", "CLI1001")).to eq(0)
      expect(out.string).to include("CLI1001: unpaid (TradeStatus 0)", "paid at -")
    end

    it "fails when ECPay has no such order" do
      stub_request(:post, url).to_return(body: fixture("ecpay/payment/query_not_found.txt"))

      expect(run("ecpay", "query", "NOPE")).to eq(1)
      expect(err.string).to start_with("ECPay has no trade for NOPE.")
    end

    it "refuses production without real keys, instead of sending the public test keys there" do
      expect(run("--production", "ecpay", "query", "CLI1001")).to eq(1)
      expect(err.string).to eq("Error: --production needs ECPAY_MERCHANT_ID, ECPAY_HASH_KEY and ECPAY_HASH_IV in the environment\n")
      expect(a_request(:any, /ecpay/)).not_to have_been_made
    end

    it "reports missing environment keys by name" do
      env["ECPAY_MERCHANT_ID"] = "1234567"

      expect(run("ecpay", "query", "CLI1001")).to eq(1)
      expect(err.string).to eq("Error: hash_key is required\n")
    end
  end

  describe "ecpay invoice" do
    let(:url) { "#{ECPayHelpers::INVOICE_HOST}/B2CInvoice/Issue" }

    it "issues a test invoice and prints its number" do
      stub_request(:post, url).to_return(body: invoice_fixture("issue_success"))

      expect(run("ecpay", "invoice", "--order-no", "CLI1001", "--amount", "120", "--email", "me@example.com", "--item", "Oolong tea")).to eq(0)
      expect(out.string).to eq("Issued invoice OQ13570511 (random number 5248) for NT$120, order CLI1001, at 2026-12-03 17:49:30 +0800\n")
      expect(a_request(:post, url).with { |request|
        sent = TaiwanPayments::Testing.ecpay_invoice_request(invoice_client, request.body)
        sent.values_at("RelateNumber", "SalesAmount", "CustomerEmail") == ["CLI1001", 120, "me@example.com"] && sent["Items"][0]["ItemName"] == "Oolong tea"
      }).to have_been_made
    end

    it "has defaults for everything" do
      stub_request(:post, url).to_return(body: invoice_fixture("issue_success"))

      expect(run("ecpay", "invoice")).to eq(0)
      expect(out.string).to match(/for NT\$100, order TWP\d+,/)
    end

    it "reports ECPay's refusal in English, or in Chinese with --zh" do
      stub_request(:post, url).to_return(body: invoice_fixture("issue_duplicate_order_no"))

      expect(run("ecpay", "invoice")).to eq(1)
      expect(run("--zh", "ecpay", "invoice")).to eq(1)
      expect(err.string).to eq("Error: ECPay error 5070357: This order number (RelateNumber) already has an invoice.\n" \
        "Error: ECPay 錯誤 5070357：B2C開立發票 自訂編號重覆，請重新設定\n")
    end

    it "reports ECPay's refusal in Japanese with --ja" do
      stub_request(:post, url).to_return(body: invoice_fixture("issue_duplicate_order_no"))

      expect(run("--ja", "ecpay", "invoice")).to eq(1)
      expect(err.string).to eq("Error: ECPay エラー 5070357：この注文番号（RelateNumber）の発票はすでに発行されています。\n")
    end

    it "leaves the process locale as it found it" do
      stub_request(:post, url).to_return(body: invoice_fixture("issue_success"))

      run("--zh", "ecpay", "invoice")
      run("--ja", "ecpay", "invoice")

      expect(TaiwanPayments.locale).to eq(:en)
    end
  end

  describe "NewebPay" do
    let(:client) { newebpay_client }
    let(:env) do
      {"NEWEBPAY_MERCHANT_ID" => "MS127874575", "NEWEBPAY_HASH_KEY" => "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn", "NEWEBPAY_HASH_IV" => "C6AcmfqJILwgnhIP"}
    end
    let(:callback) { manual_notification_vector[:params] }

    it "is in the usage text, marked experimental" do
      run("help")

      expect(out.string).to include("NewebPay (experimental", "newebpay decrypt DATA", "newebpay checkout", "NEWEBPAY_HASH_KEY")
    end

    describe "newebpay decrypt" do
      it "decrypts the TradeInfo in NewebPay's manual" do
        expect(run("newebpay", "decrypt", callback["TradeInfo"])).to eq(0)
        expect(JSON.parse(out.string)).to include("Status" => "SUCCESS", "MerchantOrderNo" => "Vanespl_ec_1695795668", "Amt" => "30", "PayTime" => "2023-09-27 14:21:59")
      end

      it "picks the value out of a whole callback, as a form body, as JSON or from standard input" do
        expect(run("newebpay", "decrypt", TaiwanPayments::PhpCompat.http_build_query(callback))).to eq(0)
        expect(run("newebpay", "decrypt", JSON.generate(callback))).to eq(0)
        expect(run("newebpay", "decrypt", "-", stdin: "#{callback["TradeInfo"]}\n")).to eq(0)
        expect(out.string.scan('"TradeNo": "23092714215835071"').size).to eq(3)
      end

      it "decrypts what the gem itself sends to the refund APIs" do
        post_data = client.encrypt("Amt" => 500, "MerchantOrderNo" => "ORD1", "CloseType" => 2)
        wallet = client.encrypt(JSON.generate("MerchantOrderNo" => "ORD1", "Amount" => "300"))

        expect(run("newebpay", "decrypt", "MerchantID_=MS127874575&PostData_=#{post_data}")).to eq(0)
        expect(run("newebpay", "decrypt", "UID_=MS127874575&EncryptData_=#{wallet}")).to eq(0)
        expect(out.string).to include('"CloseType": "2"', '"Amount": "300"')
      end

      it "prints text that is neither JSON nor a form as it is" do
        expect(run("newebpay", "decrypt", client.encrypt("{half a response"))).to eq(0)
        expect(out.string).to eq("{half a response\n")
      end

      it "explains that the keys are wrong when the data will not decrypt" do
        env["NEWEBPAY_HASH_KEY"] = "k" * 32

        expect(run("newebpay", "decrypt", callback["TradeInfo"])).to eq(1)
        expect(err.string).to start_with("Error: could not decrypt NewebPay data").and include("check hash_key and hash_iv")
      end

      it "rejects input with nothing to decrypt, and malformed JSON" do
        expect(run("newebpay", "decrypt", "Status=SUCCESS&MerchantID=MS127874575")).to eq(2)
        expect(run("newebpay", "decrypt", "{nope")).to eq(2)
        expect(err.string).to include("DATA has none of TradeInfo, PostData_, EncryptData_, EncryptData to decrypt", "DATA looks like JSON but could not be parsed")
      end
    end

    describe "newebpay sha" do
      it "computes the TradeSha in NewebPay's manual" do
        expect(run("newebpay", "sha", manual_checkout_vector[:trade_info])).to eq(0)
        expect(out.string).to eq("#{manual_checkout_vector[:trade_sha]}\n")
      end

      it "verifies a TradeSha that is included, ignoring its letter case" do
        expect(run("newebpay", "sha", JSON.generate(callback.merge("TradeSha" => callback["TradeSha"].downcase)))).to eq(0)
        expect(out.string).to eq("TradeSha is valid.\n")
      end

      it "shows the expected value when the TradeSha does not match" do
        expect(run("newebpay", "sha", "TradeInfo=#{callback["TradeInfo"]}&TradeSha=#{"0" * 64}")).to eq(1)
        expect(err.string).to include("TradeSha does NOT match.", "given:    #{"0" * 64}", "expected: #{callback["TradeSha"]}")
      end

      it "rejects input without a TradeInfo" do
        expect(run("newebpay", "sha", "Status=SUCCESS&TradeSha=ABC")).to eq(2)
        expect(err.string).to start_with("DATA has no TradeInfo")
      end
    end

    describe "newebpay checkout" do
      around do |example|
        Dir.mktmpdir("taiwan_payments_cli") do |directory|
          @directory = directory
          example.run
        end
      end

      let(:path) { File.join(@directory, "checkout.html") }

      def sent_params
        trade_info = File.read(path)[/name="TradeInfo" value="(\h+)"/, 1]
        TaiwanPayments::PhpCompat.parse_query(client.decrypt(trade_info))
      end

      it "writes a self-submitting page for a test payment and says how to pay" do
        expect(run("newebpay", "checkout", "--order-no", "CLI1001", "--amount", "250", "--item", "Oolong tea", "--output", path)).to eq(0)

        page = File.read(path)
        expect(page).to start_with("<!doctype html>\n<meta charset=\"utf-8\">\n<title>NewebPay checkout CLI1001</title>")
        expect(page).to include('action="https://ccore.newebpay.com/MPG/mpg_gateway"', 'name="MerchantID" value="MS127874575"',
          'name="Version" value="2.3"', 'name="TradeSha"', "<script>")
        expect(sent_params).to include("MerchantOrderNo" => "CLI1001", "Amt" => "250", "ItemDesc" => "Oolong tea")
        expect(sent_params).not_to have_key("NotifyURL")
        expect(out.string).to include("Order CLI1001 for NT$250: checkout page written to #{path}", "Test card: 4000-2211-1111-1111",
          "taiwan_payments newebpay query CLI1001 --amount 250")
        expect(opened).to be_empty
      end

      it "opens the page in a browser on request, and accepts a callback URL" do
        expect(run("newebpay", "checkout", "--output", path, "--open", "--notify-url", "https://shop.example/hook")).to eq(0)
        expect(opened).to eq([path])
        expect(sent_params).to include("NotifyURL" => "https://shop.example/hook", "Amt" => "100", "ItemDesc" => "Test item")
      end

      it "writes to the temporary directory by default" do
        allow(Dir).to receive(:tmpdir).and_return(@directory)

        expect(run("newebpay", "checkout", "--order-no", "CLI1002")).to eq(0)
        expect(File).to exist(File.join(@directory, "taiwan_payments_checkout_CLI1002.html"))
      end

      it "reports invalid input without writing anything" do
        expect(run("newebpay", "checkout", "--output", path, "--order-no", "CLI-1001")).to eq(1)
        expect(err.string).to start_with("Error: order_no (MerchantOrderNo)")
        expect(File).not_to exist(path)
      end

      it "targets production without advertising the test card" do
        expect(run("--production", "newebpay", "checkout", "--output", path)).to eq(0)
        expect(File.read(path)).to include('action="https://core.newebpay.com/MPG/mpg_gateway"')
        expect(out.string).not_to include("Test card")
      end

      # ECPay commands fall back to its public test merchant. NewebPay has none.
      it "says which keys it needs when there are none, in the test environment too" do
        env.clear

        expect(run("newebpay", "checkout", "--output", path)).to eq(1)
        expect(err.string).to eq("Error: this command needs NEWEBPAY_MERCHANT_ID, NEWEBPAY_HASH_KEY and NEWEBPAY_HASH_IV in the environment\n")
        expect(run("--production", "newebpay", "checkout", "--output", path)).to eq(1)
        expect(err.string).to include("Error: --production needs NEWEBPAY_MERCHANT_ID")
        expect(File).not_to exist(path)
      end

      it "names a key that is the wrong size" do
        env["NEWEBPAY_HASH_IV"] = "short"

        expect(run("newebpay", "checkout", "--output", path)).to eq(1)
        expect(err.string).to eq("Error: hash_iv must be 16 characters for NewebPay (got 5)\n")
      end
    end

    describe "newebpay query" do
      let(:url) { "#{NewebPayHelpers::HOST}/API/QueryTradeInfo" }

      it "prints the state of a paid order" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.newebpay_trade_query_body(client, order_no: "CLI1001",
          amount: 250, trade_no: "26120318300000001", paid_at: Time.new(2026, 12, 3, 18, 30, 0, "+08:00")))

        expect(run("newebpay", "query", "CLI1001", "--amount", "250")).to eq(0)
        expect(out.string).to eq("CLI1001: paid (TradeStatus 1), NT$250, NewebPay trade no 26120318300000001, paid at 2026-12-03 18:30:00 +0800\n")
      end

      it "prints an unpaid order without a payment time" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.newebpay_trade_query_body(client, order_no: "CLI1001", amount: 250, status: :unpaid))

        expect(run("newebpay", "query", "--amount", "250", "CLI1001")).to eq(0)
        expect(out.string).to include("CLI1001: unpaid (TradeStatus 0)", "paid at -")
      end

      it "fails when NewebPay has no such order, and warns against retrying in a loop" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.newebpay_error_body(code: "TRA10021", message: "查無交易資料"))

        expect(run("newebpay", "query", "NOPE", "--amount", "1")).to eq(1)
        expect(err.string).to start_with("NewebPay has no trade for NOPE.").and include("locks queries for four hours")
      end

      it "needs the amount, which NewebPay signs the query with" do
        expect(run("newebpay", "query", "CLI1001")).to eq(2)
        expect(run("newebpay", "query", "--amount", "250")).to eq(2)
        expect(err.string).to include("newebpay query needs --amount N", "missing ORDER_NO")
        expect(a_request(:any, /newebpay/)).not_to have_been_made
      end

      it "reports NewebPay's refusal in English, or in Chinese with --zh" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.newebpay_error_body(code: "TRA10071", message: "查詢次數過多"))

        expect(run("newebpay", "query", "CLI1001", "--amount", "250")).to eq(1)
        expect(run("--zh", "newebpay", "query", "CLI1001", "--amount", "250")).to eq(1)
        expect(err.string).to include("Error: NewebPay error TRA10071: Too many queries", "NewebPay 錯誤 TRA10071：")
      end
    end
  end

  describe "ezPay" do
    let(:client) { ezpay_client }
    let(:env) do
      {"EZPAY_MERCHANT_ID" => EzPayHelpers::MANUAL_CREDENTIALS[:merchant_id], "EZPAY_HASH_KEY" => EzPayHelpers::MANUAL_CREDENTIALS[:hash_key],
       "EZPAY_HASH_IV" => EzPayHelpers::MANUAL_CREDENTIALS[:hash_iv]}
    end

    it "is in the usage text, marked experimental" do
      run("help")

      expect(out.string).to include("ezPay (experimental", "ezpay decrypt DATA", "ezpay invoice", "ezpay find ORDER_NO --amount N", "EZPAY_HASH_KEY")
    end

    describe "ezpay decrypt" do
      let(:post_data) { manual_issue_vector[:post_data] }

      it "decrypts the PostData_ in ezPay's manual" do
        expect(run("ezpay", "decrypt", post_data)).to eq(0)
        expect(JSON.parse(out.string)).to eq(manual_issue_vector[:params])
      end

      it "picks the value out of a whole request, as a form body, as JSON or from standard input" do
        expect(run("ezpay", "decrypt", "MerchantID_=3622183&PostData_=#{post_data}")).to eq(0)
        expect(run("ezpay", "decrypt", JSON.generate("MerchantID_" => "3622183", "PostData_" => post_data))).to eq(0)
        expect(run("ezpay", "decrypt", "-", stdin: "#{post_data}\n")).to eq(0)
        expect(out.string.scan('"MerchantOrderNo": "201409170000001"').size).to eq(3)
      end

      it "decrypts the answer to a mobile barcode or donation code check" do
        env.replace("EZPAY_MERCHANT_ID" => EzPayHelpers::CHECK_CREDENTIALS[:merchant_id], "EZPAY_HASH_KEY" => EzPayHelpers::CHECK_CREDENTIALS[:hash_key],
          "EZPAY_HASH_IV" => EzPayHelpers::CHECK_CREDENTIALS[:hash_iv])
        answer = JSON.generate("Status" => "SUCCESS", "Message" => "查詢成功", "Result" => manual_barcode_check_vector[:result],
          "CheckCode" => manual_barcode_check_vector[:check_code])

        expect(run("ezpay", "decrypt", answer)).to eq(0)
        expect(JSON.parse(out.string)).to eq("CellphoneBarcode" => "/AAA.CCC", "IsExist" => "N")
      end

      it "explains that the keys are wrong when the data will not decrypt" do
        env["EZPAY_HASH_KEY"] = "k" * 32

        expect(run("ezpay", "decrypt", post_data)).to eq(1)
        expect(err.string).to start_with("Error: could not decrypt ezPay data").and include("check hash_key and hash_iv")
      end

      # The Result of an issued invoice is JSON inside a string, readable as it is.
      it "rejects input with nothing to decrypt, and malformed JSON" do
        expect(run("ezpay", "decrypt", ezpay_manual("issue_response.json"))).to eq(2)
        expect(run("ezpay", "decrypt", "Status=SUCCESS&MerchantID=3622183")).to eq(2)
        expect(run("ezpay", "decrypt", "{nope")).to eq(2)
        expect(err.string.scan("DATA has no PostData_ or encrypted Result to decrypt").size).to eq(2)
        expect(err.string).to include("DATA looks like JSON but could not be parsed")
      end
    end

    describe "ezpay invoice" do
      let(:url) { "#{EzPayHelpers::HOST}/Api/invoice_issue" }
      let(:issued_at) { Time.new(2026, 12, 3, 17, 49, 30, "+08:00") }

      it "issues a test invoice and prints its number" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ezpay_invoice_issued_body(client, order_no: "CLI1001", amount: 120,
          issued_at: issued_at))

        expect(run("ezpay", "invoice", "--order-no", "CLI1001", "--amount", "120", "--email", "me@example.com", "--item", "Oolong tea")).to eq(0)
        expect(out.string).to eq("Issued invoice AB12345678 (random number 1234) for NT$120, order CLI1001, at 2026-12-03 17:49:30 +0800\n")
        expect(a_request(:post, url).with { |request|
          sent = TaiwanPayments::Testing.ezpay_invoice_request(client, request.body)
          sent.values_at("MerchantOrderNo", "TotalAmt", "BuyerEmail", "ItemName", "CarrierType", "CarrierNum") ==
            ["CLI1001", "120", "me@example.com", "Oolong tea", "2", "me@example.com"]
        }).to have_been_made
      end

      it "has defaults for everything" do
        stub_request(:post, url).to_return { |request|
          sent = TaiwanPayments::Testing.ezpay_invoice_request(client, request.body)
          {body: TaiwanPayments::Testing.ezpay_invoice_issued_body(client, order_no: sent["MerchantOrderNo"], amount: sent["TotalAmt"].to_i)}
        }

        expect(run("ezpay", "invoice")).to eq(0)
        expect(out.string).to match(/for NT\$100, order TWP\d+,/)
      end

      it "reports ezPay's refusal in English, in Chinese with --zh and in Japanese with --ja" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ezpay_invoice_error_body(code: "LIB10003", message: "商店自訂編號重覆"))

        expect(run("ezpay", "invoice")).to eq(1)
        expect(run("--zh", "ezpay", "invoice")).to eq(1)
        expect(run("--ja", "ezpay", "invoice")).to eq(1)
        expect(err.string).to eq("Error: ezPay error LIB10003: This MerchantOrderNo already has an invoice.\n" \
          "Error: ezPay 錯誤 LIB10003：商店自訂編號重覆\n" \
          "Error: ezPay エラー LIB10003：この MerchantOrderNo の発票はすでに存在します。\n")
      end

      it "targets production on request" do
        production = "https://inv.ezpay.com.tw/Api/invoice_issue"
        stub_request(:post, production).to_return(body: TaiwanPayments::Testing.ezpay_invoice_issued_body(client, order_no: "CLI1001", amount: 100))

        expect(run("--production", "ezpay", "invoice", "--order-no", "CLI1001")).to eq(0)
        expect(a_request(:post, production)).to have_been_made
      end

      # ECPay commands fall back to its public test merchant. ezPay has none.
      it "says which keys it needs when there are none, in the test environment too" do
        env.clear

        expect(run("ezpay", "invoice")).to eq(1)
        expect(err.string).to eq("Error: this command needs EZPAY_MERCHANT_ID, EZPAY_HASH_KEY and EZPAY_HASH_IV in the environment\n")
        expect(run("--production", "ezpay", "invoice")).to eq(1)
        expect(err.string).to include("Error: --production needs EZPAY_MERCHANT_ID")
        expect(a_request(:any, /ezpay/)).not_to have_been_made
      end

      it "names a key that is the wrong size" do
        env["EZPAY_HASH_KEY"] = "short"

        expect(run("ezpay", "invoice")).to eq(1)
        expect(err.string).to eq("Error: hash_key must be 32 characters for ezPay (got 5)\n")
      end
    end

    describe "ezpay find" do
      let(:url) { "#{EzPayHelpers::HOST}/Api/invoice_search" }
      let(:found) do
        {"InvoiceTransNo" => "26120317493000001", "MerchantOrderNo" => "CLI1001", "InvoiceNumber" => "AB12345678", "RandomNum" => "1234",
         "TotalAmt" => "120", "TaxAmt" => "6", "CreateTime" => "2026-12-03 17:49:30", "InvoiceStatus" => "1", "UploadStatus" => "1"}
      end

      it "prints an invoice as ezPay has it on record" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ezpay_invoice_body(client, found))

        expect(run("ezpay", "find", "CLI1001", "--amount", "120")).to eq(0)
        expect(out.string).to eq("CLI1001: invoice AB12345678 (random number 1234), NT$120, issued at 2026-12-03 17:49:30 +0800, " \
          "not voided, uploaded to the Ministry of Finance\n")
        expect(a_request(:post, url).with { |request|
          TaiwanPayments::Testing.ezpay_invoice_request(client, request.body).values_at("SearchType", "MerchantOrderNo", "TotalAmt") == %w[1 CLI1001 120]
        }).to have_been_made
      end

      it "says when the invoice was voided, and when it has yet to be uploaded" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ezpay_invoice_body(client, found.merge("InvoiceStatus" => "2", "UploadStatus" => "0")))

        expect(run("ezpay", "find", "--amount", "120", "CLI1001")).to eq(0)
        expect(out.string).to end_with("+0800, voided, not yet uploaded to the Ministry of Finance\n")
      end

      it "fails when ezPay has no such invoice" do
        stub_request(:post, url).to_return(body: TaiwanPayments::Testing.ezpay_invoice_error_body(code: "INV20006", message: "查無發票資料"))

        expect(run("ezpay", "find", "NOPE", "--amount", "1")).to eq(1)
        expect(err.string).to eq("ezPay has no invoice for order NOPE with a total of NT$1.\n")
      end

      it "needs the amount, which ezPay matches along with the order number" do
        expect(run("ezpay", "find", "CLI1001")).to eq(2)
        expect(run("ezpay", "find", "--amount", "120")).to eq(2)
        expect(err.string).to include("ezpay find needs --amount N", "missing ORDER_NO")
        expect(a_request(:any, /ezpay/)).not_to have_been_made
      end
    end
  end

  describe "opening a browser" do
    around do |example|
      Dir.mktmpdir("taiwan_payments_cli") do |directory|
        @path = File.join(directory, "checkout.html")
        example.run
      end
    end

    def cli_with_system(result)
      described_class.new(["ecpay", "checkout", "--output", @path, "--open"], out: out, err: err, env: env).tap do |cli|
        allow(cli).to receive(:system).and_return(result)
      end
    end

    it "uses the platform's opener" do
      stub_const("RUBY_PLATFORM", "arm64-darwin25")
      cli = cli_with_system(true)

      expect(cli.run).to eq(0)
      expect(cli).to have_received(:system).with("open", @path)
      expect(err.string).to be_empty
    end

    it "asks Windows to use the default browser" do
      stub_const("RUBY_PLATFORM", "x64-mingw-ucrt")
      cli = cli_with_system(true)

      cli.run

      expect(cli).to have_received(:system).with("cmd", "/c", "start", "", @path)
    end

    it "says where the file is when the opener fails or the platform is unknown" do
      stub_const("RUBY_PLATFORM", "x86_64-linux")
      expect(cli_with_system(false).run).to eq(0)

      stub_const("RUBY_PLATFORM", "wasm32-wasi")
      cli = cli_with_system(true)
      expect(cli.run).to eq(0)

      expect(cli).not_to have_received(:system)
      expect(err.string).to eq("Could not open a browser. Open this file yourself: #{@path}\n" * 2)
    end
  end

  describe "the executable" do
    it "runs" do
      output = `#{RbConfig.ruby} -I#{File.expand_path("../../lib", __dir__)} #{File.expand_path("../../exe/taiwan_payments", __dir__)} tax-id 53538851`

      expect(output).to eq("53538851 is a valid tax ID (統一編號).\n")
      expect($?).to be_success
    end
  end
end
