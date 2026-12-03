# frozen_string_literal: true

# These examples call ECPay's stage environment with its public test
# merchants. They are skipped unless TAIWAN_PAYMENTS_SANDBOX is set:
#
#   TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox
RSpec.describe "ECPay stage environment", :sandbox do
  let(:order_no) { "TWS#{Time.now.to_i}#{rand(100..999)}" }

  describe "payments" do
    let(:client) { TaiwanPayments::ECPay::PaymentClient.sandbox }

    it "accepts our signature and reports an order it has never seen as missing" do
      expect(client.query(order_no: order_no)).to be_nil
    end

    it "refuses a signature made with the wrong keys" do
      wrong = TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "3002607", hash_key: "0" * 16, hash_iv: "0" * 16, env: :sandbox)

      expect { wrong.query(order_no: order_no) }.to raise_error(TaiwanPayments::ApiError) { |error| expect(error.code).to eq("10200073") }
    end
  end

  describe "e-invoices" do
    let(:client) { TaiwanPayments::ECPay::InvoiceClient.sandbox }
    let(:invoice) do
      TaiwanPayments::Invoice.new(order_no: order_no, buyer: {email: "test@example.com"},
        items: [{name: "測試商品 A & B", quantity: 2, unit_price: 500}, {name: "Shipping", unit_price: 50}])
    end

    it "issues, finds, credits and voids an invoice" do
      result = client.issue(invoice)
      expect(result.invoice_no).to match(/\A[A-Z]{2}\d{8}\z/)
      expect(result.issued_at).to be_within(600).of(Time.now)

      record = client.find(order_no: order_no)
      expect(record).to have_attributes(invoice_no: result.invoice_no, total: 1050, carrier_type: :member, voided?: false)

      credit = client.allowance(invoice_no: result.invoice_no, issued_on: result.issued_at, items: [{name: "Shipping", unit_price: 50}])
      expect(credit.remaining_amount).to eq(1000)
      expect(client.void_allowance(invoice_no: result.invoice_no, allowance_no: credit.allowance_no, reason: "test")).to be(true)

      expect(client.void(invoice_no: result.invoice_no, issued_on: result.issued_at, reason: "test")).to be(true)
      expect(client.find(invoice_no: result.invoice_no, issued_on: result.issued_at)).to be_voided
    end

    it "refuses a second invoice for the same order number" do
      client.issue(invoice)

      expect { client.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error| expect(error.code).to eq("5070357") }
    end

    it "issues a printed business invoice and links to its printable page" do
      business = TaiwanPayments::Invoice.new(order_no: order_no, items: [{name: "Widget", unit_price: 100}],
        buyer: {email: "test@example.com", name: "綠界科技股份有限公司", address: "台北市南港區三重路19-2號", tax_id: "53538851"})

      result = client.issue(business)

      expect(client.print_url(invoice_no: result.invoice_no, issued_on: result.issued_at)).to start_with("https://")
    end

    it "holds an invoice and issues it when triggered" do
      held = client.schedule(invoice)

      expect(client.trigger(held.reference)).to be(true)
      expect(client.find(order_no: order_no)).to have_attributes(total: 1050)
    end

    it "returns nil for an invoice that does not exist" do
      expect(client.find(order_no: "NOPE#{order_no}")).to be_nil
    end

    it "checks donation codes and mobile barcodes" do
      expect(client.donation_code_valid?("168001")).to be(true)
      expect(client.mobile_barcode_valid?("/ABC+123")).to be(true)
    end

    it "explains wrong keys" do
      wrong = TaiwanPayments::ECPay::InvoiceClient.new(merchant_id: "2000132", hash_key: "0" * 16, hash_iv: "0" * 16, env: :sandbox)

      expect { wrong.issue(invoice) }.to raise_error(TaiwanPayments::ApiError) { |error| expect(error.code).to eq("T110") }
    end
  end
end
