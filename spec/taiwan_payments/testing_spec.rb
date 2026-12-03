# frozen_string_literal: true

RSpec.describe TaiwanPayments::Testing do
  let(:client) { payment_client }

  # The value of these builders is that their output passes the same
  # verification as a real vendor payload, so every example round-trips
  # through the production parser.
  describe ".ecpay_payment_notification" do
    it "builds a payload the client accepts as a real payment" do
      params = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500)

      expect(params).to all(satisfy { |name, value| name.is_a?(String) && value.is_a?(String) })
      expect(client.notification(params)).to have_attributes(order_no: "ORD1", amount: 500, paid?: true)
    end

    it "builds failed and simulated payments" do
      failed = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, paid: false)
      simulated = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, simulated: true)

      expect(client.notification(failed).status).to eq(:failed)
      expect(client.notification(simulated).status).to eq(:simulated)
    end

    it "re-signs after applying raw field overrides" do
      params = described_class.ecpay_payment_notification(client, order_no: "ORD1", amount: 500, PaymentType: "WebATM_BOT", CustomField1: "x")

      expect(client.notification(params)).to have_attributes(payment_method: :web_atm, custom_fields: ["x", "", "", ""])
    end

    it "signs with the given client's keys, so another merchant rejects it" do
      other = TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "9", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)
      params = described_class.ecpay_payment_notification(other, order_no: "ORD1", amount: 500)

      expect(other.notification(params)).to be_paid
      expect { client.notification(params) }.to raise_error(TaiwanPayments::SignatureError)
    end
  end

  describe ".ecpay_payment_code_notification" do
    %i[atm cvs barcode].each do |method|
      it "builds a verifiable #{method} payment code" do
        params = described_class.ecpay_payment_code_notification(client, order_no: "ORD1", amount: 500, payment_method: method)

        expect(client.notification(params)).to have_attributes(status: :awaiting_payment, payment_method: method)
      end
    end

    it "rejects methods that have no payment code" do
      expect { described_class.ecpay_payment_code_notification(client, order_no: "ORD1", amount: 500, payment_method: :credit) }
        .to raise_error(ArgumentError)
    end
  end

  describe ".ecpay_trade_query_body" do
    it "has the same shape as a real stage response" do
      real = TaiwanPayments::ECPay::ResponseBody.parse(File.read(File.join(FixtureHelpers::FIXTURES, "ecpay/payment/query_unpaid.txt")))
      built = TaiwanPayments::ECPay::ResponseBody.parse(described_class.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500))

      expect(built.keys).to eq(real.keys - ["d"])
    end

    it "verifies as a raw body for each status" do
      keys = {hash_key: client.credentials.hash_key, hash_iv: client.credentials.hash_iv}

      %i[paid unpaid failed].each do |status|
        body = described_class.ecpay_trade_query_body(client, order_no: "ORD1", amount: 500, status: status)

        expect(TaiwanPayments::ECPay::CheckMacValue.valid_body?(body, **keys)).to be(true)
      end
    end
  end
end
