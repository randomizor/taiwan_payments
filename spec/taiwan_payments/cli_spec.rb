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
      expect(err.string).to include('unknown ecpay command: "teleport"', "unknown ecpay command: nil")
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
