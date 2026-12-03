# frozen_string_literal: true

RSpec.describe TaiwanPayments::Invoice do
  def build(**overrides)
    described_class.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"},
      items: [{name: "Oolong tea", quantity: 2, unit_price: 500}], **overrides)
  end

  def validation_error(field, message = nil)
    raise_error(TaiwanPayments::ValidationError, *[message].compact) { |error| expect(error.field).to eq(field) }
  end

  describe described_class::Buyer do
    it "accepts a hash with string or symbol keys" do
      expect(described_class.coerce("name" => "王小明", :email => "a@example.com"))
        .to have_attributes(name: "王小明", email: "a@example.com", phone: nil, tax_id: nil)
    end

    it "treats blank values as absent, as they arrive from web forms" do
      expect(described_class.new(name: "  ", email: "", tax_id: " 53538851 ")).to have_attributes(name: nil, email: nil, tax_id: "53538851")
    end

    it "passes an existing Buyer through" do
      buyer = described_class.new(email: "a@example.com")

      expect(described_class.coerce(buyer)).to be(buyer)
    end
  end

  describe described_class::Carrier do
    it "builds the vendor member carrier without a number" do
      expect(described_class.member).to have_attributes(type: :member, number: nil)
    end

    it "accepts well-formed mobile barcodes" do
      expect(%w[/ABC+123 /0000000 /A-B.C+1]).to all(satisfy { |number| described_class.mobile_barcode(number).number == number })
    end

    it "rejects malformed mobile barcodes" do
      ["ABC+1234", "/abc+123", "/ABC+12", "/ABC+1234", "/ABC 123", ""].each do |number|
        expect { described_class.mobile_barcode(number) }
          .to raise_error(TaiwanPayments::ValidationError, %r{carrier \(mobile_barcode\) must be '/' followed by 7})
      end
    end

    it "validates citizen digital certificates" do
      expect(described_class.citizen_certificate("AB12345678901234").type).to eq(:citizen_certificate)
      expect { described_class.citizen_certificate("ab12345678901234") }
        .to raise_error(TaiwanPayments::ValidationError, /2 capital letters followed by 14 digits/)
    end

    it "rejects unknown types" do
      expect { described_class.new(type: :easycard) }.to raise_error(TaiwanPayments::ValidationError, /carrier must be one of/)
    end

    describe ".coerce" do
      it "recognises the carrier type from the number's format" do
        expect(described_class.coerce("/ABC+123")).to eq(described_class.mobile_barcode("/ABC+123"))
        expect(described_class.coerce("AB12345678901234")).to eq(described_class.citizen_certificate("AB12345678901234"))
      end

      it "accepts a type symbol, a hash, or a Carrier" do
        carrier = described_class.mobile_barcode("/ABC+123")

        expect(described_class.coerce(:member)).to eq(described_class.member)
        expect(described_class.coerce("type" => "mobile_barcode", "number" => "/ABC+123")).to eq(carrier)
        expect(described_class.coerce(carrier)).to be(carrier)
      end

      it "explains the mobile barcode format when a number matches nothing" do
        expect { described_class.coerce("12345") }.to raise_error(TaiwanPayments::ValidationError, /mobile_barcode/)
      end
    end
  end

  describe described_class::Item do
    it "defaults to one 式 and computes the line amount" do
      expect(described_class.new(name: "Shipping", unit_price: 60))
        .to have_attributes(quantity: 1r, unit: "式", unit_price: 60r, amount: 60r, tax_type: nil, remark: nil)
    end

    it "multiplies decimals exactly" do
      expect(described_class.new(name: "Tea", quantity: 3, unit_price: 34.9).amount).to eq(Rational(1047, 10))
    end

    it "keeps an explicit amount, for lines discounted as a whole" do
      expect(described_class.new(name: "Tea", quantity: 3, unit_price: 100, amount: 250).amount).to eq(250r)
    end

    it "allows a negative price, which is how a discount line is written" do
      expect(described_class.new(name: "Discount", unit_price: -30).amount).to eq(-30r)
    end

    it "accepts a hash with string keys" do
      expect(described_class.coerce("name" => "Tea", "unit_price" => "120").unit_price).to eq(120r)
    end

    it "requires a name" do
      expect { described_class.new(name: " ", unit_price: 1) }.to raise_error(TaiwanPayments::ValidationError, "items.name is required")
    end

    it "requires a positive quantity" do
      expect { described_class.new(name: "Tea", unit_price: 1, quantity: 0) }
        .to raise_error(TaiwanPayments::ValidationError, "items.quantity must be greater than 0 (Tea)")
    end

    it "requires numeric quantity, price and amount" do
      expect { described_class.new(name: "Tea", unit_price: "free") }.to raise_error(TaiwanPayments::ValidationError, /items.unit_price must be a number/)
      expect { described_class.new(name: "Tea", unit_price: 1, quantity: "many") }.to raise_error(TaiwanPayments::ValidationError, /items.quantity must be a number/)
      expect { described_class.new(name: "Tea", unit_price: 1, amount: "lots") }.to raise_error(TaiwanPayments::ValidationError, /items.amount must be a number/)
    end

    it "restricts the item tax type" do
      expect(described_class.new(name: "Tea", unit_price: 1, tax_type: "exempt").tax_type).to eq(:exempt)
      expect { described_class.new(name: "Tea", unit_price: 1, tax_type: :mixed) }
        .to raise_error(TaiwanPayments::ValidationError, /items.tax_type must be one of/)
    end
  end

  describe "totals" do
    it "sums the lines" do
      invoice = build(items: [{name: "Tea", quantity: 2, unit_price: 500}, {name: "Shipping", unit_price: 50}])

      expect(invoice.total).to be(1050)
    end

    it "rounds the sum half up, once, instead of rounding each line" do
      # 10.25 + 10.25 = 20.5. Rounding per line would give 20.
      invoice = build(items: [{name: "A", unit_price: 10.25}, {name: "B", unit_price: 10.25}])

      expect(invoice.total).to be(21)
    end

    it "subtracts discount lines" do
      expect(build(items: [{name: "Tea", quantity: 2, unit_price: 100}, {name: "Discount", unit_price: -30}]).total).to be(170)
    end
  end

  describe "how the buyer receives the invoice" do
    it "defaults a consumer invoice to the vendor's member carrier" do
      expect(build).to have_attributes(carrier: described_class::Carrier.member, print?: false, donation?: false, business?: false)
    end

    it "uses the carrier the buyer gave" do
      expect(build(carrier: "/ABC+123").carrier).to eq(described_class::Carrier.mobile_barcode("/ABC+123"))
    end

    it "has no carrier when told so" do
      expect(build(carrier: false)).to have_attributes(carrier: nil, print?: false)
    end

    it "has no carrier when the invoice is donated" do
      expect(build(donation_code: "168001")).to have_attributes(carrier: nil, donation?: true, donation_code: "168001", print?: false)
    end

    it "has no carrier when the buyer wants paper" do
      expect(build(print: true)).to have_attributes(carrier: nil, print?: true)
    end

    it "prints a business invoice unless it goes to a carrier" do
      buyer = {email: "ap@example.com", tax_id: "53538851"}

      expect(build(buyer: buyer)).to have_attributes(business?: true, carrier: nil, print?: true)
      expect(build(buyer: buyer, carrier: "/ABC+123")).to have_attributes(print?: false)
      expect(build(buyer: buyer, print: false)).to have_attributes(carrier: nil, print?: false)
    end

    it "treats a blank donation code as no donation" do
      expect(build(donation_code: " ")).to have_attributes(donation?: false, carrier: described_class::Carrier.member)
    end
  end

  describe "validation" do
    it "requires an order number" do
      expect { build(order_no: "") }.to validation_error(:order_no, "order_no is required")
    end

    it "requires at least one item" do
      expect { build(items: []) }.to validation_error(:items, "items must contain at least one item")
    end

    it "requires a positive total" do
      expect { build(items: [{name: "Tea", unit_price: 100}, {name: "Discount", unit_price: -100}]) }
        .to validation_error(:items, "invoice total must be greater than 0 (got 0)")
    end

    it "requires an eight-digit tax ID" do
      expect { build(buyer: {email: "a@example.com", tax_id: "1234567"}) }
        .to validation_error(:"buyer.tax_id", 'buyer.tax_id (統一編號) must be 8 digits (got "1234567")')
    end

    it "requires a three to seven digit donation code" do
      expect { build(donation_code: "12") }.to validation_error(:donation_code, /donation_code \(捐贈碼\) must be 3 to 7 digits/)
      expect { build(donation_code: "12345678") }.to validation_error(:donation_code)
    end

    it "refuses to donate a business invoice" do
      expect { build(buyer: {email: "a@example.com", tax_id: "53538851"}, donation_code: "168001", print: false) }
        .to validation_error(:donation_code, "an invoice with a tax ID cannot be donated")
    end

    it "refuses to print a donated invoice" do
      expect { build(donation_code: "168001", print: true) }.to validation_error(:print, "a donated invoice cannot be printed")
    end

    it "requires a tax type on every item of a mixed invoice" do
      items = [{name: "Tea", unit_price: 100, tax_type: :taxable}, {name: "Rice", unit_price: 50}]

      expect { build(tax_type: :mixed, items: items) }.to validation_error(:"items.tax_type", /every item on a :mixed invoice/)
      expect(build(tax_type: :mixed, items: [items.first, {name: "Rice", unit_price: 50, tax_type: :exempt}]).total).to be(150)
    end

    it "restricts the tax type and customs clearance" do
      expect { build(tax_type: :vat) }.to validation_error(:tax_type, /tax_type must be one of :taxable, :zero_rated, :exempt, :mixed/)
      expect { build(customs_clearance: :maybe) }.to validation_error(:customs_clearance)
    end

    it "explains itself in Chinese too" do
      expect { build(items: []) }.to raise_error(TaiwanPayments::ValidationError) { |error|
        expect(error.message_zh).to eq("items 至少需要一個品項")
      }
    end
  end

  it "accepts a single item given as a hash" do
    expect(build(items: {name: "Tea", unit_price: 80}).items.map(&:name)).to eq(["Tea"])
  end

  it "normalises optional attributes" do
    invoice = build(tax_type: "zero_rated", customs_clearance: "customs", zero_tax_rate_reason: 71, remark: :gift)

    expect(invoice).to have_attributes(tax_type: :zero_rated, customs_clearance: :customs, zero_tax_rate_reason: "71", remark: "gift")
  end

  it "is immutable" do
    invoice = build

    expect(invoice).to be_frozen
    expect(invoice.items).to be_frozen
  end

  describe TaiwanPayments::InvoiceRecord do
    it "answers status questions" do
      record = described_class.new(invoice_no: "AB12345678", order_no: "ORD1", total: 100, tax_amount: 0, issued_at: nil,
        random_number: "1234", buyer: nil, carrier_type: nil, carrier_number: nil, donation_code: nil, voided: true,
        uploaded: false, printed: true, remaining_allowance_amount: 0, raw: {})

      expect(record).to have_attributes(voided?: true, uploaded?: false, printed?: true)
    end
  end
end
