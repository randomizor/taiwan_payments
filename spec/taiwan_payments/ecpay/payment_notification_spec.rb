# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::PaymentNotification do
  let(:client) { payment_client }
  let(:paid_at) { Time.new(2026, 12, 3, 17, 50, 0, "+08:00") }

  def notification(**options)
    described_class.new(TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200, paid_at: paid_at, **options))
  end

  def code_notification(method)
    described_class.new(TaiwanPayments::Testing.ecpay_payment_code_notification(client, order_no: "ORD1001", amount: 1200,
      payment_method: method, expires_at: Time.new(2026, 12, 6, 10, 30, 0, "+08:00")))
  end

  describe "a completed payment" do
    subject(:paid) { notification(PaymentTypeChargeFee: 25, CustomField1: "user-42", StoreID: "S01") }

    it "exposes typed, English-named readers" do
      expect(paid).to have_attributes(
        merchant_id: "3002607", order_no: "ORD1001", amount: 1200, status_code: "1", message: "交易成功",
        payment_type: "Credit_CreditCard", payment_method: :credit, fee: 25, store_id: "S01",
        custom_fields: ["user-42", "", "", ""], paid_at: paid_at, ordered_at: paid_at - 60
      )
      expect(paid.trade_no).to match(/\A\d{16}\z/)
    end

    it "is paid" do
      expect(paid).to have_attributes(paid?: true, simulated?: false, awaiting_payment?: false, failed?: false, status: :paid)
      expect(paid.payment_instructions).to be_nil
    end

    it "keeps every raw vendor field reachable by its documented name" do
      expect(paid["MerchantTradeNo"]).to eq("ORD1001")
      expect(paid[:TradeAmt]).to eq("1200")
      expect(paid.raw).to include("SimulatePaid" => "0", "CheckMacValue" => a_string_matching(/\A\h{64}\z/))
      expect(paid.raw).to be_frozen
    end

    it "knows the acknowledgement ECPay requires" do
      expect(paid.ack).to eq("1|OK")
      expect(described_class::ACK).to eq("1|OK")
    end
  end

  describe "a simulated payment" do
    subject(:simulated) { notification(simulated: true) }

    it "is never reported as paid, because ECPay pays nothing out for it" do
      expect(simulated.status_code).to eq("1")
      expect(simulated).to have_attributes(paid?: false, simulated?: true, failed?: false, status: :simulated)
    end
  end

  describe "a failed payment" do
    subject(:failed) { notification(paid: false) }

    it "is failed with the vendor's code and no payment time" do
      expect(failed).to have_attributes(paid?: false, failed?: true, status: :failed, status_code: "10100058", paid_at: nil)
    end
  end

  describe "an ATM virtual account" do
    subject(:atm) { code_notification(:atm) }

    it "is awaiting payment, not paid and not failed" do
      expect(atm).to have_attributes(paid?: false, failed?: false, awaiting_payment?: true, status: :awaiting_payment, payment_method: :atm)
    end

    it "gives the transfer details with a deadline at the end of the expiry day" do
      expect(atm.payment_instructions).to have_attributes(
        payment_method: :atm, bank_code: "005", virtual_account: "5219111811417485", payment_no: nil, barcodes: [],
        expires_at: Time.new(2026, 12, 6, 23, 59, 59, "+08:00")
      )
    end
  end

  describe "a convenience store payment code" do
    it "gives the kiosk code and exact deadline" do
      cvs = code_notification(:cvs)

      expect(cvs).to have_attributes(status: :awaiting_payment, status_code: "10100073", payment_method: :cvs)
      expect(cvs.payment_instructions).to have_attributes(
        payment_method: :cvs, payment_no: "LLL22251222", bank_code: nil, virtual_account: nil, barcodes: [],
        expires_at: Time.new(2026, 12, 6, 10, 30, 0, "+08:00")
      )
    end
  end

  describe "a convenience store barcode" do
    it "gives the three barcode segments" do
      barcode = code_notification(:barcode)

      expect(barcode).to have_attributes(status: :awaiting_payment, payment_method: :barcode)
      expect(barcode.payment_instructions).to have_attributes(
        payment_no: nil, barcodes: %w[1511236EA 3453011539919158 151123000000100]
      )
    end
  end

  it "tolerates fields ECPay leaves out" do
    sparse = described_class.new("RtnCode" => "1", "MerchantTradeNo" => "ORD1")

    expect(sparse).to have_attributes(amount: 0, fee: 0, paid_at: nil, ordered_at: nil, payment_method: nil, custom_fields: ["", "", "", ""], paid?: true)
  end

  it "has a compact inspect that does not dump the payload" do
    expect(notification.inspect).to eq('#<TaiwanPayments::ECPay::PaymentNotification order_no="ORD1001" status=:paid amount=1200>')
  end
end
