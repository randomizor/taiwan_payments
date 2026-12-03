# frozen_string_literal: true

RSpec.describe TaiwanPayments::Configuration do
  after { TaiwanPayments.reset_configuration! }

  let(:keys) { {merchant_id: "1234567", hash_key: "k" * 16, hash_iv: "i" * 16} }

  it "builds each client from its credentials and the shared environment" do
    TaiwanPayments.configure do |config|
      config.env = :production
      config.ecpay_payments = keys
      config.ecpay_invoices = keys.merge(merchant_id: "7654321")
    end

    expect(TaiwanPayments.ecpay_payments).to be_a(TaiwanPayments::ECPay::PaymentClient).and have_attributes(env: :production)
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("1234567")
    expect(TaiwanPayments.ecpay_invoices).to be_a(TaiwanPayments::ECPay::InvoiceClient).and have_attributes(env: :production)
    expect(TaiwanPayments.ecpay_invoices.credentials.merchant_id).to eq("7654321")
  end

  it "accepts :sandbox for the vendor's public test merchant, whatever the environment" do
    TaiwanPayments.configure do |config|
      config.env = :production
      config.ecpay_payments = :sandbox
      config.ecpay_invoices = "sandbox"
    end

    expect(TaiwanPayments.ecpay_payments).to have_attributes(env: :sandbox)
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("3002607")
    expect(TaiwanPayments.ecpay_invoices.credentials.merchant_id).to eq("2000132")
  end

  it "accepts string keys, as loaded from YAML or JSON, and per-client options" do
    TaiwanPayments.configure do |config|
      config.env = :production
      config.ecpay_payments = keys.transform_keys(&:to_s).merge("env" => "sandbox", "platform_id" => "3002599")
    end

    expect(TaiwanPayments.ecpay_payments).to have_attributes(env: :sandbox, platform_id: "3002599")
  end

  it "returns the same client until reconfigured" do
    TaiwanPayments.configure { |config| config.ecpay_payments = :sandbox }
    first = TaiwanPayments.ecpay_payments

    expect(TaiwanPayments.ecpay_payments).to be(first)

    TaiwanPayments.configure { |config| config.ecpay_payments = keys.merge(env: :sandbox) }

    expect(TaiwanPayments.ecpay_payments).not_to be(first)
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("1234567")
  end

  it "keeps earlier settings when configured again" do
    TaiwanPayments.configure { |config| config.env = :sandbox }
    TaiwanPayments.configure { |config| config.ecpay_invoices = keys }

    expect(TaiwanPayments.ecpay_invoices).to have_attributes(env: :sandbox)
  end

  it "keeps the previous configuration when the block raises" do
    TaiwanPayments.configure { |config| config.ecpay_payments = :sandbox }

    expect {
      TaiwanPayments.configure do |config|
        config.ecpay_payments = nil
        raise "boom"
      end
    }.to raise_error("boom")
    expect(TaiwanPayments.ecpay_payments.credentials.merchant_id).to eq("3002607")
  end

  describe "NewebPay" do
    let(:newebpay_keys) { {merchant_id: "MS12345678", hash_key: "k" * 32, hash_iv: "i" * 16} }

    it "builds the payment client from its credentials and the shared environment" do
      TaiwanPayments.configure do |config|
        config.env = :sandbox
        config.newebpay_payments = newebpay_keys
      end

      expect(TaiwanPayments.newebpay_payments).to be_a(TaiwanPayments::NewebPay::PaymentClient).and have_attributes(env: :sandbox)
      expect(TaiwanPayments.newebpay_payments.credentials.merchant_id).to eq("MS12345678")
    end

    it "passes per-client options through, such as an HTTP client with another name" do
      http = TaiwanPayments::HttpClient.new(user_agent: "ExampleShop/1.0")
      TaiwanPayments.configure { |config| config.newebpay_payments = newebpay_keys.merge(env: :production, http: http) }
      stub = stub_request(:post, "https://core.newebpay.com/API/QueryTradeInfo").with(headers: {"User-Agent" => "ExampleShop/1.0"})
        .to_return(body: TaiwanPayments::Testing.newebpay_error_body(code: "TRA10021"))

      TaiwanPayments.newebpay_payments.query(order_no: "ORD1", amount: 1)

      expect(stub).to have_been_requested
    end

    # ECPay publishes a test merchant anyone may use. NewebPay does not.
    it "explains that there is no public test merchant when asked for :sandbox" do
      TaiwanPayments.configure { |config| config.newebpay_payments = :sandbox }

      expect { TaiwanPayments.newebpay_payments }.to raise_error(TaiwanPayments::ConfigurationError) { |error|
        expect(error.message).to start_with("config.newebpay_payments = :sandbox is not available: this vendor has no public test merchant")
        expect(error.message_zh).to include("沒有公開的測試商店")
        expect(error.message_ja).to include("公開のテスト加盟店がありません")
      }
    end

    it "says how to fix it when it was never configured" do
      expect { TaiwanPayments.newebpay_payments }.to raise_error(TaiwanPayments::ConfigurationError, /newebpay_payments is not configured/)
    end
  end

  describe "ezPay" do
    let(:ezpay_keys) { {merchant_id: "3622183", hash_key: "k" * 32, hash_iv: "i" * 16} }

    it "builds the invoice client from its credentials and the shared environment" do
      TaiwanPayments.configure do |config|
        config.env = :production
        config.ezpay_invoices = ezpay_keys
      end

      expect(TaiwanPayments.ezpay_invoices).to be_a(TaiwanPayments::EzPay::InvoiceClient).and have_attributes(env: :production)
      expect(TaiwanPayments.ezpay_invoices.credentials.merchant_id).to eq("3622183")
      expect(TaiwanPayments.ezpay_invoices).to be(TaiwanPayments.ezpay_invoices)
    end

    # ezPay reviews each test merchant before switching it on.
    it "explains that there is no public test merchant when asked for :sandbox" do
      TaiwanPayments.configure { |config| config.ezpay_invoices = :sandbox }

      expect { TaiwanPayments.ezpay_invoices }.to raise_error(TaiwanPayments::ConfigurationError,
        /config.ezpay_invoices = :sandbox is not available: this vendor has no public test merchant/)
    end

    it "says how to fix it when it was never configured" do
      expect { TaiwanPayments.ezpay_invoices }.to raise_error(TaiwanPayments::ConfigurationError, /ezpay_invoices is not configured/)
    end
  end

  it "says how to fix a client that was never configured, only when it is used" do
    TaiwanPayments.configure { |config| config.ecpay_payments = nil }

    expect { TaiwanPayments.ecpay_payments }.to raise_error(TaiwanPayments::ConfigurationError) { |error|
      expect(error.message).to eq("TaiwanPayments.ecpay_payments is not configured; set config.ecpay_payments inside TaiwanPayments.configure")
      expect(error.message_zh).to include("尚未設定")
    }
    expect { TaiwanPayments.ecpay_invoices }.to raise_error(TaiwanPayments::ConfigurationError, /ecpay_invoices is not configured/)
  end

  it "requires an environment for real credentials" do
    TaiwanPayments.configure { |config| config.ecpay_payments = keys }

    expect { TaiwanPayments.ecpay_payments }.to raise_error(TaiwanPayments::ConfigurationError, /unknown env nil/)
  end

  it "reports missing credentials when the client is first used" do
    TaiwanPayments.configure do |config|
      config.env = :production
      config.ecpay_payments = keys.merge(hash_key: nil)
    end

    expect { TaiwanPayments.ecpay_payments }.to raise_error(TaiwanPayments::ConfigurationError, "hash_key is required")
  end
end
