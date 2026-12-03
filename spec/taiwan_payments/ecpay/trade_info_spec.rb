# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::TradeInfo do
  def trade(fields)
    described_class.new(TaiwanPayments::ECPay::ResponseBody.parse(fields))
  end

  it "reads a real unpaid trade from the stage environment" do
    unpaid = trade(fixture("ecpay/payment/query_unpaid.txt"))

    expect(unpaid).to have_attributes(
      order_no: "TWP1796291299", trade_no: "2612031748193837", amount: 100, status_code: "0", status: :unpaid,
      unpaid?: true, paid?: false, failed?: false, paid_at: nil, payment_type: "", payment_method: nil, fee: 0,
      item_name: "Test item A#測試商品 B (x2)", ordered_at: Time.new(2026, 12, 3, 17, 48, 19, "+08:00")
    )
  end

  it "reads a paid trade" do
    body = TaiwanPayments::Testing.ecpay_trade_query_body(payment_client, order_no: "ORD1", amount: 500,
      paid_at: Time.new(2026, 12, 3, 18, 0, 0, "+08:00"), PaymentTypeChargeFee: 13, CustomField2: "b")

    expect(trade(body)).to have_attributes(
      status: :paid, paid?: true, amount: 500, payment_method: :credit, fee: 13,
      paid_at: Time.new(2026, 12, 3, 18, 0, 0, "+08:00"), custom_fields: ["", "b", "", ""]
    )
  end

  it "treats any other TradeStatus as failed and keeps the code" do
    abandoned = trade(TaiwanPayments::Testing.ecpay_trade_query_body(payment_client, order_no: "ORD1", amount: 500, status: :failed))

    expect(abandoned).to have_attributes(status: :failed, failed?: true, paid?: false, status_code: "10200095")
  end

  it "exposes raw fields and a compact inspect" do
    unpaid = trade(fixture("ecpay/payment/query_unpaid.txt"))

    expect(unpaid["HandlingCharge"]).to eq("0")
    expect(unpaid.raw).to be_frozen
    expect(unpaid.inspect).to eq('#<TaiwanPayments::ECPay::TradeInfo order_no="TWP1796291299" status=:unpaid amount=100>')
  end
end
