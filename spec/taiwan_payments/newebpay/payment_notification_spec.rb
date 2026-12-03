# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::PaymentNotification do
  let(:client) { newebpay_client }
  let(:paid_at) { Time.new(2026, 12, 3, 17, 50, 0, "+08:00") }
  let(:expires_at) { Time.new(2026, 12, 10, 23, 59, 59, "+08:00") }

  def notification(**options)
    client.notification(TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200, paid_at: paid_at, **options))
  end

  def code_notification(method, **options)
    client.notification(TaiwanPayments::Testing.newebpay_payment_code_notification(client, order_no: "ORD1001", amount: 1200,
      payment_method: method, expires_at: expires_at, **options))
  end

  describe "the callback in NewebPay's manual" do
    subject(:paid) { client.notification(manual_notification_vector[:params]) }

    it "reads as a paid card payment" do
      expect(paid).to have_attributes(
        merchant_id: "MS127874575", order_no: "Vanespl_ec_1695795668", trade_no: "23092714215835071", amount: 30,
        status_code: "SUCCESS", message: "授權成功", payment_type: "CREDIT", payment_method: :credit,
        paid_at: Time.new(2023, 9, 27, 14, 21, 59, "+08:00"), status: :paid
      )
    end
  end

  describe "a completed payment" do
    subject(:paid) { notification }

    it "exposes typed, English-named readers" do
      expect(paid).to have_attributes(merchant_id: "MS127874575", order_no: "ORD1001", amount: 1200, status_code: "SUCCESS",
        message: "授權成功", payment_type: "CREDIT", payment_method: :credit, paid_at: paid_at)
      expect(paid.trade_no).to match(/\A\d{17}\z/)
    end

    it "is paid" do
      expect(paid).to have_attributes(paid?: true, awaiting_payment?: false, failed?: false, status: :paid, store_pickup?: false)
      expect(paid.payment_instructions).to be_nil
    end

    it "is never simulated, because NewebPay has no such marker" do
      expect(paid.simulated?).to be(false)
    end

    it "keeps every raw vendor field reachable by its documented name" do
      expect(paid["MerchantOrderNo"]).to eq("ORD1001")
      expect(paid[:Amt]).to eq("1200")
      expect(paid.raw).to include("Card6No" => "400022", "Card4No" => "1111", "Auth" => "115468", "EscrowBank" => "HNCB")
      expect(paid.raw).to be_frozen
    end

    it "knows what to answer with" do
      expect(paid.ack).to eq("OK")
    end

    it "reads the same from the String format" do
      string = notification(respond_type: "String")

      expect(string).to have_attributes(order_no: "ORD1001", amount: 1200, paid_at: paid_at, status: :paid, payment_method: :credit)
      expect(string.raw).to eq(paid.raw.merge("RespondType" => "String"))
    end

    it "shows the order and status in inspect, and nothing of the card" do
      expect(paid.inspect).to eq('#<TaiwanPayments::NewebPay::PaymentNotification order_no="ORD1001" status=:paid amount=1200>')
    end

    it "accepts symbol keys, as a hand-built Hash would have" do
      expect(described_class.new(Status: "SUCCESS", PayTime: "2026-12-03 17:50:00", Amt: "5")).to have_attributes(paid?: true, amount: 5)
    end
  end

  describe "card wallets" do
    it "tells them apart by PaymentMethod" do
      expect(notification(PaymentMethod: "APPLEPAY").payment_method).to eq(:apple_pay)
      expect(notification(PaymentMethod: "GOOGLEPAY").payment_method).to eq(:google_pay)
      expect(notification(PaymentMethod: "UNIONPAY").payment_method).to eq(:union_pay)
    end
  end

  describe "a failed payment" do
    subject(:failed) { notification(paid: false) }

    it "is failed with the vendor's code and no payment time" do
      expect(failed).to have_attributes(paid?: false, awaiting_payment?: false, failed?: true, status: :failed,
        status_code: "MPG03009", message: "交易失敗", paid_at: nil)
      expect(failed.payment_instructions).to be_nil
    end
  end

  # NewebPay's own WooCommerce plugin and others refuse to mark an order paid
  # on Status alone, and so does this.
  describe "SUCCESS without a payment time" do
    it "is not paid" do
      unpaid = notification(PayTime: "")

      expect(unpaid.status_code).to eq("SUCCESS")
      expect(unpaid).to have_attributes(paid?: false, awaiting_payment?: true, failed?: false, status: :awaiting_payment)
    end

    it "is not paid when PayTime is missing or unreadable" do
      expect(described_class.new("Status" => "SUCCESS").paid?).to be(false)
      expect(notification(PayTime: "0000-00-00 00:00:00").paid?).to be(false)
    end
  end

  describe "a virtual account issued for an ATM transfer" do
    subject(:issued) { code_notification(:atm) }

    it "is awaiting payment, not paid" do
      expect(issued).to have_attributes(paid?: false, awaiting_payment?: true, failed?: false, status: :awaiting_payment,
        payment_method: :atm, paid_at: nil, message: "取號成功")
    end

    it "carries where to send the money and until when" do
      expect(issued.payment_instructions).to have_attributes(payment_method: :atm, bank_code: "008",
        virtual_account: "9103522175887271", payment_no: nil, barcodes: [], expires_at: expires_at)
    end

    # 0.1 defined the type under ECPay; that name still resolves.
    it "shares its instruction type with ECPay, so one view can render both" do
      expect(issued.payment_instructions).to be_a(TaiwanPayments::PaymentInstructions)
      expect(TaiwanPayments::ECPay::PaymentInstructions).to equal(TaiwanPayments::PaymentInstructions)
    end
  end

  describe "a convenience store code" do
    subject(:issued) { code_notification(:cvs) }

    it "carries the code to type into the kiosk" do
      expect(issued.payment_instructions).to have_attributes(payment_method: :cvs, bank_code: nil, virtual_account: nil,
        payment_no: "CAT16412345678", barcodes: [], expires_at: expires_at)
    end
  end

  describe "a convenience store barcode" do
    subject(:issued) { code_notification(:barcode) }

    it "carries the three barcode segments" do
      expect(issued.payment_instructions).to have_attributes(payment_method: :barcode, payment_no: nil, virtual_account: nil,
        barcodes: %w[1511236EA 3453011539919158 151123000000100], expires_at: expires_at)
    end
  end

  describe "the payment deadline" do
    it "combines ExpireDate with ExpireTime" do
      issued = code_notification(:atm, ExpireDate: "2026-12-10", ExpireTime: "153000")

      expect(issued.payment_instructions.expires_at).to eq(Time.new(2026, 12, 10, 15, 30, 0, "+08:00"))
    end

    it "accepts ExpireTime written with colons" do
      issued = code_notification(:atm, ExpireDate: "2026-12-10", ExpireTime: "15:30:00")

      expect(issued.payment_instructions.expires_at).to eq(Time.new(2026, 12, 10, 15, 30, 0, "+08:00"))
    end

    it "runs to the end of the day when only a date is sent" do
      issued = code_notification(:atm, ExpireDate: "2026-12-10", ExpireTime: "")

      expect(issued.payment_instructions.expires_at).to eq(Time.new(2026, 12, 10, 23, 59, 59, "+08:00"))
    end

    it "is nil when NewebPay sends none" do
      expect(code_notification(:atm, ExpireDate: "", ExpireTime: "").payment_instructions.expires_at).to be_nil
    end
  end

  # Not in the manual; NewebPay's own WooCommerce plugin handles both.
  describe "the undocumented statuses for an issued payment code" do
    %w[CUSTOM GETTING].each do |status|
      it "reads #{status} as awaiting payment, never as failure" do
        fields = {"Status" => status, "PaymentType" => "VACC", "BankCode" => "008", "CodeNo" => "9103522175887271", "Amt" => "1200"}
        issued = described_class.new(fields)

        expect(issued).to have_attributes(paid?: false, awaiting_payment?: true, failed?: false, status: :awaiting_payment)
        expect(issued.payment_instructions).to have_attributes(virtual_account: "9103522175887271", expires_at: nil)
      end
    end

    it "does not read them as paid even with a payment time" do
      expect(described_class.new("Status" => "CUSTOM", "PayTime" => "2026-12-03 17:50:00")).to have_attributes(paid?: false, status: :awaiting_payment)
    end
  end

  describe "buy now, pay later" do
    def bnpl(trade_status)
      notification(payment_type: "AFTEE", TradeStatus: trade_status)
    end

    it "is paid when TradeStatus is 1" do
      expect(bnpl("1")).to have_attributes(paid?: true, status: :paid, payment_method: :aftee)
      expect(bnpl(1).paid?).to be(true)
    end

    it "is awaiting payment while the lender reviews it" do
      expect(bnpl("0")).to have_attributes(paid?: false, awaiting_payment?: true, status: :awaiting_payment)
      expect(bnpl("0").payment_instructions).to be_nil
    end

    it "is failed when the lender turns it down, although Status says SUCCESS" do
      expect(bnpl("2")).to have_attributes(status_code: "SUCCESS", paid?: false, awaiting_payment?: false, failed?: true, status: :failed)
    end
  end

  describe "a store pickup order" do
    subject(:pickup) do
      notification(payment_type: "CVSCOM", PayTime: "", StoreCode: "016868", StoreName: "統一超商 測試門市", StoreType: "7-ELEVEN",
        TradeType: "1", CVSCOMName: "王小明", CVSCOMPhone: "0912345678", LgsNo: "F00000001", LgsType: "C2C")
    end

    it "is awaiting payment: the customer pays at the counter on collection" do
      expect(pickup).to have_attributes(store_pickup?: true, payment_method: :store_pickup, paid?: false, status: :awaiting_payment, paid_at: nil)
    end

    it "has no payment code to show" do
      expect(pickup.payment_instructions).to be_nil
    end

    it "keeps the pickup details as raw fields" do
      expect(pickup.raw).to include("StoreCode" => "016868", "TradeType" => "1", "LgsNo" => "F00000001")
    end
  end

  describe "a payment method this version does not know" do
    it "still reports whether it was paid" do
      expect(notification(payment_type: "FUTUREPAY")).to have_attributes(payment_method: nil, payment_type: "FUTUREPAY", paid?: true)
    end
  end
end
