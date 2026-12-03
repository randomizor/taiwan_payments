# frozen_string_literal: true

RSpec.describe TaiwanPayments::EzPay::InvoiceMapper do
  let(:company) { {email: "ap@example.com", name: "簡單行動支付股份有限公司", address: "台北市南港區南港路二段97號8樓", tax_id: "54352706"} }

  def invoice(**overrides)
    TaiwanPayments::Invoice.new(order_no: "ORD1001", buyer: {email: "buyer@example.com"},
      items: [{name: "Oolong tea", quantity: 2, unit_price: 500}], **overrides)
  end

  def issue(**overrides)
    described_class.issue(invoice(**overrides))
  end

  def validation_error(field, message = nil)
    raise_error(TaiwanPayments::ValidationError, *[message].compact) { |error| expect(error.field).to eq(field) }
  end

  describe ".issue" do
    it "maps a consumer invoice to every field ezPay expects, in the order of the manual's sample" do
      params = described_class.issue(invoice(
        buyer: {name: "王小明", email: "buyer@example.com", address: "台北市信義區市府路1號", customer_id: "user_42"},
        items: [{name: "Oolong tea", quantity: 2, unit: "罐", unit_price: 500}, {name: "Shipping", unit_price: 50}],
        remark: "Thanks"
      ))

      expect(params.to_a).to eq([
        ["TransNum", ""],
        ["MerchantOrderNo", "ORD1001"],
        ["BuyerName", "王小明"],
        ["BuyerUBN", ""],
        ["BuyerAddress", "台北市信義區市府路1號"],
        ["BuyerEmail", "buyer@example.com"],
        ["Category", "B2C"],
        ["TaxType", "1"],
        ["TaxRate", 5],
        ["Amt", 1000],
        ["TaxAmt", 50],
        ["TotalAmt", 1050],
        ["CarrierType", "2"],
        ["CarrierNum", "user_42"],
        ["LoveCode", ""],
        ["PrintFlag", "N"],
        ["ItemName", "Oolong tea|Shipping"],
        ["ItemCount", "2|1"],
        ["ItemUnit", "罐|式"],
        ["ItemPrice", "500|50"],
        ["ItemAmt", "1000|50"],
        ["Comment", "Thanks"],
        ["CreateStatusTime", ""],
        ["Status", "1"]
      ])
    end

    # ezPay answers 資料不可空白BuyerName to an empty name, consumers included.
    it "calls a consumer who gave no name 消費者, as ezPay's integrators do" do
      expect(issue).to include("BuyerName" => "消費者", "BuyerUBN" => "")
    end

    it "works the sale and its tax back from what the buyer pays, rounding half up" do
      expect(issue(items: [{name: "Tea", unit_price: 100}])).to include("Amt" => 95, "TaxAmt" => 5, "TotalAmt" => 100)
      expect(issue(items: [{name: "Tea", unit_price: 10}])).to include("Amt" => 10, "TaxAmt" => 0, "TotalAmt" => 10)
      expect(issue(items: [{name: "Tea", unit_price: 21}])).to include("Amt" => 20, "TaxAmt" => 1, "TotalAmt" => 21)
      expect(issue(items: [{name: "Tea", quantity: 3, unit_price: 3333}])).to include("Amt" => 9523, "TaxAmt" => 476, "TotalAmt" => 9999)
    end

    describe "each way of receiving the invoice" do
      it "names the buyer as ezPay's own carrier, by customer id or else by email" do
        expect(issue).to include("CarrierType" => "2", "CarrierNum" => "buyer@example.com", "PrintFlag" => "N")
        expect(issue(buyer: {email: "buyer@example.com", customer_id: "user_42"})).to include("CarrierNum" => "user_42")
      end

      it "maps a mobile barcode and a citizen certificate" do
        expect(issue(carrier: "/ABC+123")).to include("CarrierType" => "0", "CarrierNum" => "/ABC+123", "PrintFlag" => "N")
        expect(issue(carrier: "AB12345678901234")).to include("CarrierType" => "1", "CarrierNum" => "AB12345678901234")
      end

      # The manual says to rawurlencode() CarrierNum before the request is
      # built. The request's own encoding already does that once, which is
      # what ezPay's WooCommerce plugin sends.
      it "leaves the barcode as it is, to be encoded once with the rest of the request" do
        params = issue(carrier: "/ABC+123")

        expect(TaiwanPayments::PhpCompat.http_build_query(params.slice("CarrierNum"))).to eq("CarrierNum=%2FABC%2B123")
      end

      it "maps a donated invoice" do
        expect(issue(donation_code: "919")).to include("LoveCode" => "919", "CarrierType" => "", "CarrierNum" => "", "PrintFlag" => "N")
      end

      it "maps a printed consumer invoice" do
        expect(issue(print: true)).to include("PrintFlag" => "Y", "CarrierType" => "", "CarrierNum" => "", "LoveCode" => "")
      end
    end

    describe "a business invoice" do
      it "is a printed B2B invoice in the buyer's name" do
        expect(issue(buyer: company)).to include("Category" => "B2B", "BuyerName" => "簡單行動支付股份有限公司", "BuyerUBN" => "54352706",
          "PrintFlag" => "Y", "CarrierType" => "", "CarrierNum" => "")
      end

      it "falls back to the tax ID for the name, as the manual suggests" do
        expect(issue(buyer: {tax_id: "54352706"})).to include("BuyerName" => "54352706")
      end

      it "prices its lines before tax while the totals stay what the buyer pays" do
        params = issue(buyer: company, items: [{name: "Tea", quantity: 2, unit_price: 525}, {name: "Shipping", unit_price: 105}])

        expect(params).to include("Amt" => 1100, "TaxAmt" => 55, "TotalAmt" => 1155, "ItemPrice" => "500|100", "ItemAmt" => "1000|100")
      end

      # ezPay checks that ItemAmt is ItemCount times ItemPrice, so a price
      # that does not divide evenly keeps its decimals instead of being
      # rounded into a subtotal that no longer matches.
      it "keeps the decimals of a price before tax, so each subtotal is still quantity times price" do
        params = issue(buyer: company, items: [{name: "Tea", quantity: 3, unit_price: 100}])

        expect(params).to include("Amt" => 286, "TaxAmt" => 14, "TotalAmt" => 300, "ItemCount" => "3",
          "ItemPrice" => "95.2380952", "ItemAmt" => "285.7142856")
        expect(Rational(params["ItemPrice"]) * 3).to eq(Rational(params["ItemAmt"]))
      end

      it "has no tax to take out of exempt or zero-rated lines" do
        expect(issue(buyer: company, tax_type: :exempt)).to include("ItemPrice" => "500", "ItemAmt" => "1000", "Amt" => 1000, "TaxAmt" => 0)
        expect(issue(buyer: company, tax_type: :zero_rated, customs_clearance: :customs))
          .to include("ItemPrice" => "500", "ItemAmt" => "1000", "Amt" => 1000, "TaxAmt" => 0)
      end
    end

    it "writes decimal quantities and prices out in full" do
      params = issue(items: [{name: "Tea leaves", quantity: "1.5", unit: "kg", unit_price: "33.4"}, {name: "Discount", unit_price: -0.1}])

      expect(params).to include("ItemCount" => "1.5|1", "ItemPrice" => "33.4|-0.1", "ItemAmt" => "50.1|-0.1", "TotalAmt" => 50,
        "Amt" => 48, "TaxAmt" => 2)
    end

    it "maps zero-rated sales with their customs mark" do
      params = issue(tax_type: :zero_rated, customs_clearance: :non_customs)

      expect(params).to include("TaxType" => "2", "TaxRate" => 0, "CustomsClearance" => "1", "Amt" => 1000, "TaxAmt" => 0, "TotalAmt" => 1000)
      expect(issue(tax_type: :zero_rated, customs_clearance: :customs)).to include("CustomsClearance" => "2")
      expect(params.keys.each_cons(3)).to include(%w[TaxRate CustomsClearance Amt])
    end

    it "maps exempt sales" do
      expect(issue(tax_type: :exempt)).to include("TaxType" => "3", "TaxRate" => 0, "Amt" => 1000, "TaxAmt" => 0)
      expect(issue(tax_type: :exempt)).not_to include("CustomsClearance", "AmtSales", "ItemTaxType")
    end

    it "splits a mixed invoice by tax type" do
      params = issue(tax_type: :mixed, customs_clearance: :customs, items: [
        {name: "Tea", unit_price: 105, tax_type: :taxable}, {name: "Rice", quantity: 2, unit_price: 100, tax_type: :exempt},
        {name: "Export", unit_price: 300, tax_type: :zero_rated}
      ])

      expect(params).to include("TaxType" => "9", "TaxRate" => 5, "Amt" => 600, "AmtSales" => 100, "AmtZero" => 300, "AmtFree" => 200,
        "TaxAmt" => 5, "TotalAmt" => 605, "ItemTaxType" => "1|3|2", "ItemPrice" => "105|100|300", "CustomsClearance" => "2")
      expect(params.keys.each_cons(2)).to include(%w[ItemAmt ItemTaxType])
    end

    # ezPay has a tax type per item on a mixed invoice only.
    it "ignores an item's own tax type unless the invoice is mixed" do
      params = issue(items: [{name: "Tea", unit_price: 105, tax_type: :exempt}])

      expect(params).to include("TaxType" => "1", "Amt" => 100, "TaxAmt" => 5)
      expect(params).not_to include("ItemTaxType")
    end

    it "holds an invoice, or names the day to issue it" do
      expect(described_class.issue(invoice, hold: true)).to include("Status" => "0", "CreateStatusTime" => "")
      expect(described_class.issue(invoice, hold: true, issue_on: Time.new(2026, 12, 24, 23, 30, 0, "+08:00")))
        .to include("Status" => "3", "CreateStatusTime" => "2026-12-24")
      expect(described_class.issue(invoice, hold: true, issue_on: "2027/1/5")).to include("CreateStatusTime" => "2027-01-05")
      expect(described_class.issue(invoice, issue_on: "2026-12-24")).to include("Status" => "1")
    end

    it "lets raw ezPay fields be added or overridden, keeping their place" do
      params = described_class.issue(invoice, extra: {"TransNum" => "23092714215835071", :KioskPrintFlag => "1", "TaxRate" => "18"})

      expect(params).to include("TransNum" => "23092714215835071", "KioskPrintFlag" => "1", "TaxRate" => "18")
      expect(params.keys.first).to eq("TransNum")
    end

    describe "ezPay's rules" do
      it "takes order numbers of up to 20 letters, digits and underscores" do
        expect(issue(order_no: "A" * 20)).to include("MerchantOrderNo" => "A" * 20)
        expect(issue(order_no: "ORD_1001")).to include("MerchantOrderNo" => "ORD_1001")
        ["ORD-1001", "A" * 21, "訂單1001", "ORD 1001"].each do |order_no|
          expect { issue(order_no: order_no) }
            .to validation_error(:order_no, /order_no \(MerchantOrderNo\) must be 1 to 20 letters, digits or underscores/)
        end
      end

      it "needs an email for its own carrier, the only way it tells the buyer" do
        expect { issue(buyer: {phone: "0912345678"}) }
          .to validation_error(:"buyer.email", "buyer.email (BuyerEmail) is required for ezPay's member carrier")
        expect(issue(buyer: {phone: "0912345678"}, carrier: "/ABC+123")).to include("BuyerEmail" => "")
      end

      it "refuses a carrier on a business invoice instead of dropping it" do
        expect { issue(buyer: company, carrier: "/ABC+123") }
          .to validation_error(:carrier, /ezPay cannot save an invoice with a tax ID to a carrier \(CarrierType\)/)
      end

      it "needs a business invoice to be printed" do
        expect { issue(buyer: company, carrier: false, print: false) }
          .to validation_error(:print, "ezPay needs print: true on an invoice with a tax ID (PrintFlag)")
      end

      it "keeps mixed tax types to consumer invoices" do
        expect { issue(buyer: company, tax_type: :mixed, items: [{name: "Tea", unit_price: 105, tax_type: :taxable}]) }
          .to validation_error(:tax_type, /mixed tax types \(TaxType 9\) on consumer invoices only/)
      end

      it "sends a consumer invoice to one place only" do
        expect { issue(carrier: "/ABC+123", donation_code: "919") }
          .to validation_error(:donation_code, /cannot also be saved to a carrier \(LoveCode \/ CarrierType\)/)
        expect { issue(carrier: "/ABC+123", print: true) }
          .to validation_error(:print, /a printed invoice cannot use a :mobile_barcode carrier \(PrintFlag \/ CarrierType\)/)
        expect { issue(carrier: false) }
          .to validation_error(:print, "an invoice with no carrier and no donation code needs print: true (PrintFlag)")
      end

      it "needs a customs mark for zero-rated sales, on a mixed invoice too" do
        expect { issue(tax_type: :zero_rated) }
          .to validation_error(:customs_clearance, /customs_clearance \(CustomsClearance\) is required for zero-rated sales/)
        expect { issue(tax_type: :mixed, items: [{name: "Export", unit_price: 300, tax_type: :zero_rated}]) }
          .to validation_error(:customs_clearance)
        expect(issue(tax_type: :mixed, items: [{name: "Rice", unit_price: 300, tax_type: :exempt}])).not_to include("CustomsClearance")
      end

      it "needs each subtotal to be its quantity times its price, which ezPay checks" do
        expect { issue(items: [{name: "Tea", quantity: 2, unit_price: 500, amount: 900}]) }
          .to validation_error(:"items.amount", "items.amount (ItemAmt) must equal quantity x unit_price for ezPay (Tea)")
      end

      it "keeps the item separator out of names and units" do
        expect { issue(items: [{name: "Tea|Cup", unit_price: 100}]) }
          .to validation_error(:"items.name", /items.name \(ItemName\) cannot contain "\|", which ezPay uses to separate items/)
        expect { issue(items: [{name: "Tea", unit: "a|b", unit_price: 100}]) }.to validation_error(:"items.unit")
      end

      {
        "buyer.name" => [{buyer: {name: "x" * 31, email: "a@example.com"}}, 30],
        "buyer.address" => [{buyer: {address: "x" * 101, email: "a@example.com"}}, 100],
        "buyer.email" => [{buyer: {email: "#{"x" * 39}@example.com"}}, 50],
        "remark" => [{remark: "x" * 201}, 200],
        "items.name" => [{items: [{name: "x" * 31, unit_price: 1}]}, 30],
        "items.unit" => [{items: [{name: "Tea", unit: "x" * 7, unit_price: 1}]}, 6]
      }.each do |field, (overrides, max)|
        it "limits #{field} to #{max} characters" do
          expect { issue(**overrides) }.to validation_error(field.to_sym, /must be at most #{max} characters/)
        end
      end

      it "gives a business twice the room for its name" do
        expect(issue(buyer: company.merge(name: "股" * 60))).to include("BuyerName" => "股" * 60)
        expect { issue(buyer: company.merge(name: "股" * 61)) }.to validation_error(:"buyer.name", /at most 60 characters/)
      end

      it "limits a carrier name to 50 characters" do
        expect { issue(buyer: {email: "a@example.com", customer_id: "x" * 51}) }.to validation_error(:carrier, /carrier \(CarrierNum\) must be at most 50/)
      end

      it "counts a unit in Chinese characters, or in letters when it has none" do
        expect(issue(items: [{name: "Tea", unit: "公斤", unit_price: 1}])).to include("ItemUnit" => "公斤")
        expect(issue(items: [{name: "Tea", unit: "bottle", unit_price: 1}])).to include("ItemUnit" => "bottle")
        expect { issue(items: [{name: "Tea", unit: "一公斤", unit_price: 1}]) }.to validation_error(:"items.unit", /at most 2 characters/)
      end
    end
  end

  describe ".allowance" do
    def allowance(**overrides)
      described_class.allowance(invoice_no: "AB12345678", order_no: "ORD1001", items: [{name: "Shipping", unit_price: 105}], **overrides)
    end

    # The one shape an integrator has run against ezPay's test host: a line
    # before tax, its tax beside it, and the two together as the total.
    it "credits a line as its sale before tax plus the tax" do
      expect(allowance(email: "buyer@example.com").to_a).to eq([
        ["InvoiceNo", "AB12345678"],
        ["MerchantOrderNo", "ORD1001"],
        ["ItemName", "Shipping"],
        ["ItemCount", "1"],
        ["ItemUnit", "式"],
        ["ItemPrice", "100"],
        ["ItemAmt", "100"],
        ["ItemTaxAmt", "5"],
        ["TotalAmt", 105],
        ["BuyerEmail", "buyer@example.com"],
        ["Status", "1"]
      ])
    end

    it "credits exactly what was refunded, whatever the rounding" do
      params = allowance(items: [{name: "Tea", quantity: 3, unit_price: 100}, {name: "Cup", unit_price: 105}])

      expect(params).to include("ItemCount" => "3|1", "ItemPrice" => "95.3333333|100", "ItemAmt" => "286|100", "ItemTaxAmt" => "14|5",
        "TotalAmt" => 405)
    end

    # Three lines of 10 are 9.52 each before tax. Rounded one by one they
    # would credit a sale of 30 and no tax against an invoice whose own sale
    # was 29 and tax 1.
    it "rounds the lines as a whole, so a full credit undoes the invoice to the dollar" do
      lines = [{name: "a", unit_price: 10}, {name: "b", unit_price: 10}, {name: "c", unit_price: 10}]
      issued = described_class.issue(invoice(items: lines))

      params = allowance(items: lines)

      expect(params).to include("ItemAmt" => "10|9|10", "ItemTaxAmt" => "0|1|0", "TotalAmt" => 30)
      expect(params["ItemAmt"].split("|").sum(&:to_i)).to eq(issued["Amt"])
      expect(params["ItemTaxAmt"].split("|").sum(&:to_i)).to eq(issued["TaxAmt"])
    end

    it "always totals its subtotals and taxes, the one sum ezPay checks" do
      [[{name: "a", quantity: 7, unit_price: 33}], [{name: "a", unit_price: 1}, {name: "b", unit_price: 2}, {name: "c", quantity: "2.5", unit_price: "19.9"}],
        [{name: "a", quantity: 2, unit_price: 500, amount: 900}]].each do |lines|
        params = allowance(items: lines)

        expect(params["ItemAmt"].split("|").sum(&:to_i) + params["ItemTaxAmt"].split("|").sum(&:to_i)).to eq(params["TotalAmt"])
      end
    end

    it "credits exempt and zero-rated lines whole, naming their tax type" do
      expect(allowance(items: [{name: "Rice", quantity: 2, unit_price: 100, tax_type: :exempt}]))
        .to include("ItemPrice" => "100", "ItemAmt" => "200", "ItemTaxAmt" => "0", "TotalAmt" => 200, "TaxTypeForMixed" => "3")
      expect(allowance(items: [{name: "Export", unit_price: 300, tax_type: :zero_rated}])).to include("TaxTypeForMixed" => "2", "ItemTaxAmt" => "0")
    end

    it "names the tax type of taxable lines only when they say so, as a mixed invoice's do" do
      expect(allowance).not_to include("TaxTypeForMixed")
      expect(allowance(items: [{name: "Tea", unit_price: 105, tax_type: :taxable}])).to include("TaxTypeForMixed" => "1", "ItemTaxAmt" => "5")
    end

    it "takes one tax type at a time" do
      lines = [{name: "Tea", unit_price: 105, tax_type: :taxable}, {name: "Rice", unit_price: 100, tax_type: :exempt}]

      expect { allowance(items: lines) }.to validation_error(:"items.tax_type", /ezPay takes one tax type per allowance \(TaxTypeForMixed\)/)
    end

    it "can leave the allowance unconfirmed" do
      expect(allowance(confirm: false)).to include("Status" => "0", "BuyerEmail" => "")
    end

    it "accepts a single item, existing Item objects and raw overrides" do
      item = TaiwanPayments::Invoice::Item.new(name: "Tea", unit_price: 84)

      expect(allowance(items: {name: "Tea", unit_price: 84})).to include("ItemAmt" => "80", "ItemTaxAmt" => "4")
      expect(allowance(items: [item], extra: {:ItemTaxAmt => "0", "ItemAmt" => "84"})).to include("ItemTaxAmt" => "0", "ItemAmt" => "84")
    end

    it "validates its inputs" do
      expect { allowance(items: []) }.to validation_error(:items, "items must contain at least one item")
      expect { allowance(invoice_no: "AB1234567") }.to validation_error(:invoice_no, /invoice_no \(InvoiceNumber\)/)
      expect { allowance(order_no: "ORD-1") }.to validation_error(:order_no)
      expect { allowance(email: "#{"x" * 39}@example.com") }.to validation_error(:email, /email \(BuyerEmail\) must be at most 50/)
      expect { allowance(items: [{name: "x" * 31, unit_price: 1}]) }.to validation_error(:"items.name")
    end
  end

  describe ".reason!" do
    it "takes 6 Chinese characters or 20 English ones, as ezPay counts them" do
      expect(described_class.reason!("客戶取消訂單")).to eq("客戶取消訂單")
      expect(described_class.reason!("x" * 20)).to eq("x" * 20)
      expect { described_class.reason!("客戶取消了訂單") }.to validation_error(:reason, /reason \(InvalidReason\) must be at most 6 characters/)
      expect { described_class.reason!("x" * 21) }.to validation_error(:reason, /at most 20 characters/)
      expect { described_class.reason!(nil) }.to validation_error(:reason, "reason (InvalidReason) is required")
    end
  end

  describe ".record" do
    let(:fields) do
      JSON.parse(JSON.parse(ezpay_manual("search_response.json")).fetch("Result"))
    end

    it "translates ezPay's record into the neutral one" do
      record = described_class.record(fields)

      expect(record).to have_attributes(
        invoice_no: "BA00000007", order_no: "1580696208", total: 1400, tax_amount: 67, random_number: "4234",
        issued_at: Time.new(2020, 2, 3, 10, 23, 25, "+08:00"), carrier_type: nil, carrier_number: nil, donation_code: nil,
        voided?: false, uploaded?: true, printed?: true, remaining_allowance_amount: nil
      )
      expect(record.buyer).to have_attributes(name: "許功蓋", email: nil, phone: nil, address: nil, tax_id: nil, customer_id: nil)
      expect(record.raw).to be_frozen.and include("TaxRate" => "0.05000", "InvoiceTransNo" => "20020310232543048")
    end

    it "reads a donated, voided business record that is still uploading" do
      record = described_class.record(fields.merge("InvoiceStatus" => "2", "UploadStatus" => "2", "PrintFlag" => "N", "LoveCode" => "919",
        "BuyerUBN" => "54352706", "BuyerEmail" => "ap@example.com", "BuyerPhone" => "0912345678", "TotalAmt" => 1400))

      expect(record).to have_attributes(voided?: true, uploaded?: false, printed?: false, donation_code: "919", total: 1400)
      expect(record.buyer).to have_attributes(tax_id: "54352706", email: "ap@example.com", phone: "0912345678")
    end

    it "names each carrier" do
      {"0" => :mobile_barcode, "1" => :citizen_certificate, "2" => :member, "" => nil}.each do |code, type|
        expect(described_class.record(fields.merge("CarrierType" => code, "CarrierNum" => "x")).carrier_type).to eq(type)
      end
    end

    it "copes with fields ezPay leaves out" do
      expect(described_class.record({})).to have_attributes(invoice_no: nil, total: 0, issued_at: nil, carrier_number: nil, voided?: false)
    end
  end
end
