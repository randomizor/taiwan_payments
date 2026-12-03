# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::PaymentMethods do
  describe ".to_vendor" do
    it "maps every symbol to ECPay's ChoosePayment spelling" do
      expect(described_class::VENDOR_NAMES.keys.map { |key| described_class.to_vendor(key, :payment_method) })
        .to eq(%w[ALL Credit TWQR WebATM ATM CVS BARCODE ApplePay BNPL WeiXin DigitalPayment])
    end

    it "accepts strings and ECPay's own spelling in any case" do
      expect(described_class.to_vendor("web_atm", :payment_method)).to eq("WebATM")
      expect(described_class.to_vendor("WebATM", :payment_method)).to eq("WebATM")
      expect(described_class.to_vendor("credit", :payment_method)).to eq("Credit")
      expect(described_class.to_vendor("BARCODE", :payment_method)).to eq("BARCODE")
    end

    it "rejects an unknown method and lists the valid ones" do
      expect { described_class.to_vendor(:paypal, :payment_method) }
        .to raise_error(TaiwanPayments::ValidationError, /payment_method \(ChoosePayment\) must be one of :all, :credit/)
    end
  end

  describe ".from_vendor" do
    {
      "Credit_CreditCard" => :credit, "ATM_LAND" => :atm, "WebATM_BOT" => :web_atm, "CVS_CVS" => :cvs,
      "CVS_FAMILY" => :cvs, "BARCODE_BARCODE" => :barcode, "TWQR_OPAY" => :twqr, "BNPL_URICH" => :bnpl,
      "DigitalPayment_Jkopay" => :digital_payment, "ApplePay" => :apple_pay
    }.each do |payment_type, expected|
      it "reads #{payment_type} as #{expected.inspect}" do
        expect(described_class.from_vendor(payment_type)).to eq(expected)
      end
    end

    it "returns nil for blank or unknown types" do
      expect(described_class.from_vendor("")).to be_nil
      expect(described_class.from_vendor(nil)).to be_nil
      expect(described_class.from_vendor("Crypto_BTC")).to be_nil
    end
  end
end
