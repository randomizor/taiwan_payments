# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::Trade do
  def trade(**fields)
    described_class.new(fields.transform_keys(&:to_s))
  end

  describe "the query result in NewebPay's manual" do
    subject(:paid) { described_class.new(TaiwanPayments::NewebPay::ResponseBody.parse(fixture("newebpay/manual/query_response.json"))) }

    it "reads as a paid card payment that has not been captured yet" do
      expect(paid).to have_attributes(
        order_no: "Vanespl_ec_1695795668", trade_no: "23092714215835071", amount: 30, status_code: "1", status: :paid,
        payment_type: "CREDIT", payment_method: :credit, capture_status: :none, refund_status: :none, refundable_amount: 30,
        paid_at: Time.new(2023, 9, 27, 14, 21, 59, "+08:00"), ordered_at: Time.new(2023, 9, 27, 14, 21, 59, "+08:00")
      )
    end

    it "answers each status question" do
      expect(paid).to have_attributes(paid?: true, unpaid?: false, failed?: false, cancelled?: false, refunded?: false)
    end

    it "keeps every raw vendor field reachable by its documented name" do
      expect(paid["RespondMsg"]).to eq("授權成功")
      expect(paid[:AuthBank]).to eq("KGI")
      expect(paid.raw).to be_frozen
    end

    it "shows the order and status in inspect" do
      expect(paid.inspect).to eq('#<TaiwanPayments::NewebPay::Trade order_no="Vanespl_ec_1695795668" status=:paid amount=30>')
    end
  end

  describe "#status" do
    {"0" => :unpaid, "1" => :paid, "2" => :failed, "3" => :cancelled, "6" => :refunded}.each do |code, status|
      it "reads TradeStatus #{code} as #{status}" do
        expect(trade(TradeStatus: code)).to have_attributes(status: status, status_code: code, "#{status}?": true)
      end
    end

    it "reads a code this version does not know as failed, so nothing ships on it" do
      expect(trade(TradeStatus: "9")).to have_attributes(status: :failed, paid?: false)
      expect(trade.status).to eq(:failed)
    end
  end

  describe "capture and refund progress" do
    it "names the steps NewebPay counts" do
      steps = %w[0 1 2 3 4].map { |code| trade(CloseStatus: code, BackStatus: code) }

      expect(steps.map(&:capture_status)).to eq(%i[none pending processing completed failed])
      expect(steps.map(&:refund_status)).to eq(%i[none pending processing completed failed])
    end

    it "is nil for payments that are not by card" do
      atm = trade(TradeStatus: "1", PaymentType: "VACC")

      expect(atm).to have_attributes(capture_status: nil, refund_status: nil, refundable_amount: nil, payment_method: :atm)
    end

    it "reads a wallet payment by its PaymentType, whatever PaymentMethod repeats" do
      expect(trade(PaymentType: "LINEPAY", PaymentMethod: "LINEPAY").payment_method).to eq(:line_pay)
      expect(trade(PaymentType: "EZPALIPAY", PaymentMethod: "EZALIPAY").payment_method).to eq(:alipay)
    end
  end

  describe "times" do
    it "is nil where NewebPay sends none" do
      expect(trade(PayTime: "", CreateTime: nil)).to have_attributes(paid_at: nil, ordered_at: nil)
      expect(trade(PayTime: "0000-00-00 00:00:00").paid_at).to be_nil
    end

    # The manual documents this field without the space its own sample has.
    it "reads a payment time written without a space" do
      expect(trade(PayTime: "2014-06-2516:43:49").paid_at).to eq(Time.new(2014, 6, 25, 16, 43, 49, "+08:00"))
    end
  end
end

RSpec.describe TaiwanPayments::NewebPay::CreditActionResult do
  def result(status_code)
    described_class.new(order_no: "ORD1", trade_no: "1", amount: 30, status_code: status_code, message: "", raw: {})
  end

  it "is pending when the bank will process it in a later batch" do
    expect(result("SUCCESS").pending?).to be(false)
    expect(result("TRA20001").pending?).to be(true)
  end
end
