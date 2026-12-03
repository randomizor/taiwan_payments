# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::ResponseBody do
  describe ".parse" do
    it "parses a real stage query response" do
      fields = described_class.parse(fixture("ecpay/payment/query_not_found.txt"))

      expect(fields).to include("MerchantID" => "3002607", "TradeStatus" => "10200047", "TradeNo" => "", "TradeAmt" => "0")
      expect(fields["CheckMacValue"]).to match(/\A\h{64}\z/)
    end

    it "keeps an ampersand that belongs to a value" do
      fields = described_class.parse("ItemName=Salt & Pepper#Tea&MerchantID=3002607&TradeStatus=1")

      expect(fields).to eq("ItemName" => "Salt & Pepper#Tea", "MerchantID" => "3002607", "TradeStatus" => "1")
    end

    it "keeps several stray ampersands in one value" do
      expect(described_class.parse("ItemName=A&B&C & D&TradeStatus=0")).to eq("ItemName" => "A&B&C & D", "TradeStatus" => "0")
    end

    it "does not decode, so plus signs and percent signs survive" do
      fields = described_class.parse("ItemName=1+1 at 50%20 off&TradeDate=2026/12/03 17:48:19")

      expect(fields).to eq("ItemName" => "1+1 at 50%20 off", "TradeDate" => "2026/12/03 17:48:19")
    end

    it "keeps equals signs inside a value" do
      expect(described_class.parse("RtnMsg=a=b=c&RtnCode=1")).to eq("RtnMsg" => "a=b=c", "RtnCode" => "1")
    end

    it "accepts fields ECPay may add later" do
      expect(described_class.parse("TradeStatus=1&SomeNewField=x")).to eq("TradeStatus" => "1", "SomeNewField" => "x")
    end

    it "parses the unsigned DoAction response, including Chinese text" do
      fields = described_class.parse(fixture("ecpay/payment/do_action_order_not_found.txt"))

      expect(fields).to include("RtnCode" => "0", "RtnMsg" => "訂單不存在", "MerchantTradeNo" => "TWP1796291299")
    end

    it "returns an empty hash for an empty body" do
      expect(described_class.parse("")).to eq({})
      expect(described_class.parse(nil)).to eq({})
    end

    it "does not raise on an HTML error page" do
      expect(described_class.parse("<html><body>Service Unavailable</body></html>")).not_to have_key("TradeStatus")
    end
  end
end
