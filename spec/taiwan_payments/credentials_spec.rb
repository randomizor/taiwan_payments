# frozen_string_literal: true

RSpec.describe TaiwanPayments::Credentials do
  subject(:credentials) { described_class.new(merchant_id: 3002607, hash_key: " secretkey ", hash_iv: "secretiv") }

  it "normalises values to stripped strings" do
    expect(credentials.merchant_id).to eq("3002607")
    expect(credentials.hash_key).to eq("secretkey")
  end

  it "never reveals keys through inspect or to_s" do
    [credentials.inspect, credentials.to_s, "id: #{credentials}"].each do |text|
      expect(text).to include("3002607")
      expect(text).not_to include("secretkey")
      expect(text).not_to include("secretiv")
    end
  end

  it "is immutable" do
    expect(credentials).to be_frozen
  end

  %i[merchant_id hash_key hash_iv].each do |name|
    it "requires #{name}" do
      values = {merchant_id: "1", hash_key: "k", hash_iv: "i"}.merge(name => "  ")

      expect { described_class.new(**values) }
        .to raise_error(TaiwanPayments::ConfigurationError, "#{name} is required")
    end
  end
end

RSpec.describe TaiwanPayments::Environment do
  it "accepts each vendor's name for the test environment" do
    %i[sandbox stage staging test development].each do |name|
      expect(described_class.normalize(name)).to eq(:sandbox)
    end
  end

  it "accepts production spellings and strings" do
    expect(described_class.normalize("production")).to eq(:production)
    expect(described_class.normalize(:live)).to eq(:production)
    expect(described_class.normalize("PROD")).to eq(:production)
  end

  it "rejects anything else rather than guessing" do
    expect { described_class.normalize(:prd) }.to raise_error(TaiwanPayments::ConfigurationError, /unknown env :prd/)
    expect { described_class.normalize(nil) }.to raise_error(TaiwanPayments::ConfigurationError)
  end
end
