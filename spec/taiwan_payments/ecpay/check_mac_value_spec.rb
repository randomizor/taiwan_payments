# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::CheckMacValue do
  let(:vector) { official_check_mac_vector }
  let(:keys) { {hash_key: vector[:hash_key], hash_iv: vector[:hash_iv]} }

  describe ".generate" do
    it "reproduces the value in ECPay's documentation" do
      expect(described_class.generate(vector[:params], **keys)).to eq(vector[:expected])
    end

    it "does not depend on the order parameters are given in" do
      shuffled = vector[:params].to_a.reverse.to_h

      expect(described_class.generate(shuffled, **keys)).to eq(vector[:expected])
    end

    it "accepts symbol keys and non-string values" do
      params = vector[:params].transform_keys(&:to_sym).merge(TotalAmount: 30_000, EncryptType: 1)

      expect(described_class.generate(params, **keys)).to eq(vector[:expected])
    end

    it "ignores a CheckMacValue already present in the parameters" do
      params = vector[:params].merge("CheckMacValue" => "anything")

      expect(described_class.generate(params, **keys)).to eq(vector[:expected])
    end

    it "sorts case-insensitively, as ECPay's strcasecmp-based SDKs do" do
      # With NeedExtraPaidInfo=Y ECPay mixes lowercase names (card4no, gwsr)
      # with capitalised ones; byte order would put every lowercase name last.
      params = {"TradeNo" => "1", "card4no" => "2222", "CustomField1" => "x", "amount" => "100", "MerchantID" => "3002607"}
      expected_order = "amount=100&card4no=2222&CustomField1=x&MerchantID=3002607&TradeNo=1"

      expect(described_class.generate(params, **keys)).to eq(described_class.sign(expected_order, **keys))
    end

    it "changes when any value changes" do
      tampered = vector[:params].merge("TotalAmount" => "1")

      expect(described_class.generate(tampered, **keys)).not_to eq(vector[:expected])
    end

    it "changes with the key or the IV" do
      expect(described_class.generate(vector[:params], hash_key: "x" * 16, hash_iv: keys[:hash_iv])).not_to eq(vector[:expected])
      expect(described_class.generate(vector[:params], hash_key: keys[:hash_key], hash_iv: "x" * 16)).not_to eq(vector[:expected])
    end
  end

  describe ".sign" do
    # Each expectation is SHA256 over the string ECPay's .NET servers would
    # build, so these pin the encoding rules independently of our encoder.
    def dotnet_digest(encoded_query)
      Digest::SHA256.hexdigest("hashkey%3dk%26#{encoded_query}%26hashiv%3di").upcase
    end

    it "leaves the characters .NET's UrlEncode leaves bare" do
      expect(described_class.sign("A=-_.!*()", hash_key: "k", hash_iv: "i")).to eq(dotnet_digest("a%3d-_.!*()"))
    end

    it "encodes spaces as plus and other punctuation as lowercase percent escapes" do
      expect(described_class.sign("A=a b~'/:+", hash_key: "k", hash_iv: "i")).to eq(dotnet_digest("a%3da+b%7e%27%2f%3a%2b"))
    end

    it "encodes Chinese text as lowercase UTF-8 escapes" do
      expect(described_class.sign("A=中", hash_key: "k", hash_iv: "i")).to eq(dotnet_digest("a%3d%e4%b8%ad"))
    end
  end

  describe ".valid?" do
    let(:signed) { vector[:params].merge("CheckMacValue" => vector[:expected]) }

    it "accepts a correctly signed payload" do
      expect(described_class.valid?(signed, **keys)).to be(true)
    end

    it "accepts a lowercase signature" do
      expect(described_class.valid?(signed.merge("CheckMacValue" => vector[:expected].downcase), **keys)).to be(true)
    end

    it "rejects a tampered field" do
      expect(described_class.valid?(signed.merge("TotalAmount" => "1"), **keys)).to be(false)
    end

    it "rejects an added field" do
      expect(described_class.valid?(signed.merge("Extra" => "1"), **keys)).to be(false)
    end

    it "rejects a missing, empty or truncated signature" do
      expect(described_class.valid?(vector[:params], **keys)).to be(false)
      expect(described_class.valid?(signed.merge("CheckMacValue" => ""), **keys)).to be(false)
      expect(described_class.valid?(signed.merge("CheckMacValue" => vector[:expected][0, 32]), **keys)).to be(false)
    end

    it "rejects the right signature under the wrong keys" do
      expect(described_class.valid?(signed, hash_key: "wrongwrongwrong1", hash_iv: keys[:hash_iv])).to be(false)
    end
  end

  describe ".valid_body?" do
    it "verifies a real stage response whose values contain unescaped & and =" do
      body = fixture("ecpay/payment/query_unpaid.txt")

      expect(body).to include("CustomField1=a b c&d=e&")
      expect(described_class.valid_body?(body, **keys)).to be(true)
    end

    it "verifies a real stage error response" do
      expect(described_class.valid_body?(fixture("ecpay/payment/query_not_found.txt"), **keys)).to be(true)
    end

    it "rejects a body changed after signing" do
      body = fixture("ecpay/payment/query_unpaid.txt").sub("TradeStatus=0", "TradeStatus=1")

      expect(described_class.valid_body?(body, **keys)).to be(false)
    end

    it "rejects a body without a signature" do
      expect(described_class.valid_body?("TradeStatus=1&TradeNo=1", **keys)).to be(false)
      expect(described_class.valid_body?("", **keys)).to be(false)
      expect(described_class.valid_body?(nil, **keys)).to be(false)
    end
  end
end
