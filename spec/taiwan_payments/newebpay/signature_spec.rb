# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::Signature do
  let(:keys) { newebpay_keys }
  let(:trade) do
    {"MerchantID" => "MS127874575", "Amt" => 30, "TradeNo" => "23092714215835071", "MerchantOrderNo" => "Vanespl_ec_1695795668"}
  end

  describe ".trade_sha" do
    it "reproduces the TradeSha of the checkout in NewebPay's manual" do
      expect(described_class.trade_sha(manual_checkout_vector[:trade_info], **keys)).to eq(manual_checkout_vector[:trade_sha])
    end

    it "reproduces the TradeSha of the callback in NewebPay's manual" do
      params = manual_notification_vector[:params]

      expect(described_class.trade_sha(params["TradeInfo"], **keys)).to eq(params["TradeSha"])
    end

    it "changes with either key" do
      trade_info = manual_checkout_vector[:trade_info]
      original = described_class.trade_sha(trade_info, **keys)

      expect(described_class.trade_sha(trade_info, **keys, hash_key: "0" * 32)).not_to eq(original)
      expect(described_class.trade_sha(trade_info, **keys, hash_iv: "0" * 16)).not_to eq(original)
    end
  end

  describe ".check_code" do
    it "reproduces the CheckCode of the query response in NewebPay's manual" do
      expected = JSON.parse(fixture("newebpay/manual/query_response.json")).dig("Result", "CheckCode")

      expect(described_class.check_code(trade, **keys)).to eq(expected)
    end

    it "reads the four signed fields whatever else is present, in any order, with symbol or string keys" do
      shuffled = {TradeNo: "23092714215835071", PayTime: "2023-09-27 14:21:59", Amt: "30", MerchantOrderNo: "Vanespl_ec_1695795668",
                  MerchantID: "MS127874575"}

      expect(described_class.check_code(shuffled, **keys)).to eq(described_class.check_code(trade, **keys))
    end

    it "changes with each signed field" do
      original = described_class.check_code(trade, **keys)

      %w[Amt MerchantID MerchantOrderNo TradeNo].each do |field|
        expect(described_class.check_code(trade.merge(field => "1"), **keys)).not_to eq(original), "#{field} is not signed"
      end
    end
  end

  describe ".check_value" do
    # The manual gives the rule and a PHP sample for CheckValue but prints no
    # result, so this pins the rule itself: IV=...&Amt=...&MerchantID=...&MerchantOrderNo=...&Key=...
    it "hashes the three request fields between the IV and the key" do
      text = "IV=C6AcmfqJILwgnhIP&Amt=30&MerchantID=MS127874575&MerchantOrderNo=Vanespl_ec_1695795668&Key=Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn"

      expect(described_class.check_value(trade, **keys)).to eq(Digest::SHA256.hexdigest(text).upcase)
    end

    it "does not sign TradeNo, and differs from the CheckCode of the same trade" do
      expect(described_class.check_value(trade.merge("TradeNo" => "1"), **keys)).to eq(described_class.check_value(trade, **keys))
      expect(described_class.check_value(trade, **keys)).not_to eq(described_class.check_code(trade, **keys))
    end
  end

  describe ".matches?" do
    it "compares without regard to case" do
      expect(described_class.matches?("ABC123", "abc123")).to be(true)
    end

    it "rejects a different, missing or empty value" do
      expect(described_class.matches?("ABC123", "ABC124")).to be(false)
      expect(described_class.matches?("ABC123", nil)).to be(false)
      expect(described_class.matches?("ABC123", "")).to be(false)
    end
  end
end
