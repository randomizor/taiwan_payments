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
