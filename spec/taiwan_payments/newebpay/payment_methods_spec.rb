# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::PaymentMethods do
  describe ".to_switch" do
    it "maps our symbols to NewebPay's checkout parameters" do
      expect(described_class.to_switch(:credit, :payment_methods)).to eq("CREDIT")
      expect(described_class.to_switch(:atm, :payment_methods)).to eq("VACC")
      expect(described_class.to_switch(:wechat_pay, :payment_methods)).to eq("EZPWECHAT")
    end

    it "uses NewebPay's old name for Google Pay" do
      expect(described_class.to_switch(:google_pay, :payment_methods)).to eq("ANDROIDPAY")
    end

    it "accepts strings and NewebPay's own spelling in any case" do
      expect(described_class.to_switch("web_atm", :payment_methods)).to eq("WEBATM")
      expect(described_class.to_switch("VACC", :payment_methods)).to eq("VACC")
      expect(described_class.to_switch("linepay", :payment_methods)).to eq("LINEPAY")
    end

    it "rejects a method it does not know, naming the ones it does" do
      expect { described_class.to_switch(:paypal, :payment_methods) }
        .to raise_error(TaiwanPayments::ValidationError, /payment_methods must be one of :credit, :apple_pay.*got :paypal/)
    end

    it "does not offer switches for methods that need more than on or off" do
      %i[store_pickup aftee oppay].each do |method|
        expect { described_class.to_switch(method, :payment_methods) }.to raise_error(TaiwanPayments::ValidationError)
      end
    end
  end

  describe ".from_vendor" do
    it "reads every PaymentType in NewebPay's manual" do
      expected = {
        "CREDIT" => :credit, "VACC" => :atm, "WEBATM" => :web_atm, "BARCODE" => :barcode, "CVS" => :cvs, "LINEPAY" => :line_pay,
        "ESUNWALLET" => :esun_wallet, "TAIWANPAY" => :taiwan_pay, "CVSCOM" => :store_pickup, "AFTEE" => :aftee, "OPPAY" => :oppay,
        "TWQR" => :twqr, "EZPALIPAY" => :alipay, "EZPWECHAT" => :wechat_pay, "BITOPRO" => :bitopro
      }

      expect(expected.to_h { |vendor, _| [vendor, described_class.from_vendor(vendor)] }).to eq(expected)
    end

    it "tells card wallets apart by PaymentMethod, since they all arrive as CREDIT" do
      expect(described_class.from_vendor("CREDIT", "APPLEPAY")).to eq(:apple_pay)
      expect(described_class.from_vendor("CREDIT", "GOOGLEPAY")).to eq(:google_pay)
      expect(described_class.from_vendor("CREDIT", "SAMSUNGPAY")).to eq(:samsung_pay)
      expect(described_class.from_vendor("CREDIT", "UNIONPAY")).to eq(:union_pay)
    end

    it "treats a wallet holding a foreign card as the same wallet" do
      expect(described_class.from_vendor("CREDIT", "APPLEPAY_FOREIGN")).to eq(:apple_pay)
      expect(described_class.from_vendor("CREDIT", "GOOGLEPAY_FOREIGN")).to eq(:google_pay)
    end

    it "reads plain, foreign and currency-converted cards as credit" do
      %w[CREDIT FOREIGN DCC NTCB].each do |card_method|
        expect(described_class.from_vendor("CREDIT", card_method)).to eq(:credit)
      end
      expect(described_class.from_vendor("CREDIT", "")).to eq(:credit)
      expect(described_class.from_vendor("CREDIT", nil)).to eq(:credit)
    end

    # The manual's query section drops the P from both names.
    it "reads both spellings of the ezPay wallets" do
      expect(described_class.from_vendor("EZALIPAY")).to eq(:alipay)
      expect(described_class.from_vendor("EZWECHAT")).to eq(:wechat_pay)
    end

    it "ignores case" do
      expect(described_class.from_vendor("credit", "applepay")).to eq(:apple_pay)
      expect(described_class.from_vendor("vacc")).to eq(:atm)
    end

    it "returns nil for a method this version does not know, and for nothing" do
      expect(described_class.from_vendor("FUTUREPAY")).to be_nil
      expect(described_class.from_vendor(nil)).to be_nil
      expect(described_class.from_vendor("")).to be_nil
    end
  end

  it "can refund every wallet the e-wallet refund API names" do
    wallets = described_class::REFUNDABLE_WALLETS.map { |wallet| described_class::SWITCHES.fetch(wallet) }

    expect(wallets).to contain_exactly("ESUNWALLET", "LINEPAY", "TAIWANPAY", "TWQR", "EZPALIPAY", "EZPWECHAT")
  end
end
