# frozen_string_literal: true

RSpec.describe TaiwanPayments::ECPay::InvoiceMapper do
  let(:company) { {email: "ap@example.com", name: "綠界科技股份有限公司", address: "台北市南港區三重路19-2號", tax_id: "53538851"} }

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
    it "maps a consumer invoice to every field ECPay expects" do
      params = described_class.issue(invoice(
        buyer: {email: "buyer@example.com", phone: "0912345678", customer_id: "user_42"},
        items: [{name: "Oolong tea", quantity: 2, unit: "罐", unit_price: 500, remark: "gift"}, {name: "Shipping", unit_price: 50}],
        remark: "Thanks"
      ))

      expect(params).to eq(
        "RelateNumber" => "ORD1001",
        "CustomerID" => "user_42",
        "CustomerIdentifier" => "",
        "CustomerName" => "",
        "CustomerAddr" => "",
        "CustomerPhone" => "0912345678",
        "CustomerEmail" => "buyer@example.com",
        "ClearanceMark" => "",
        "Print" => "0",
        "Donation" => "0",
        "LoveCode" => "",
        "CarrierType" => "1",
        "CarrierNum" => "",
        "TaxType" => "1",
        "SalesAmount" => 1050,
        "InvoiceRemark" => "Thanks",
        "Items" => [
          {"ItemSeq" => 1, "ItemName" => "Oolong tea", "ItemCount" => 2, "ItemWord" => "罐", "ItemPrice" => 500,
           "ItemTaxType" => "1", "ItemAmount" => 1000, "ItemRemark" => "gift"},
          {"ItemSeq" => 2, "ItemName" => "Shipping", "ItemCount" => 1, "ItemWord" => "式", "ItemPrice" => 50,
           "ItemTaxType" => "1", "ItemAmount" => 50, "ItemRemark" => ""}
        ],
        "InvType" => "07",
        "vat" => "1"
      )
    end

    it "maps each way of receiving the invoice" do
      expect(issue(carrier: "/ABC+123")).to include("CarrierType" => "3", "CarrierNum" => "/ABC+123", "Print" => "0")
      expect(issue(carrier: "AB12345678901234")).to include("CarrierType" => "2", "CarrierNum" => "AB12345678901234")
      expect(issue(carrier: false)).to include("CarrierType" => "", "CarrierNum" => "", "Print" => "0", "Donation" => "0")
      expect(issue(donation_code: "168001")).to include("Donation" => "1", "LoveCode" => "168001", "CarrierType" => "", "Print" => "0")
    end

    it "never sends a number with the member carrier, which ECPay rejects" do
      carrier = TaiwanPayments::Invoice::Carrier.new(type: :member, number: "ignored")

      expect(issue(carrier: carrier)).to include("CarrierType" => "1", "CarrierNum" => "")
    end

    it "maps a printed business invoice" do
      expect(issue(buyer: company)).to include(
        "CustomerIdentifier" => "53538851", "CustomerName" => "綠界科技股份有限公司", "CustomerAddr" => "台北市南港區三重路19-2號",
        "Print" => "1", "CarrierType" => "", "Donation" => "0"
      )
    end

    it "sends decimal quantities and prices as numbers that add up to the total" do
      params = issue(items: [{name: "Tea", quantity: 3, unit_price: 34.9}])

      expect(params["Items"].first).to include("ItemCount" => 3, "ItemPrice" => 34.9, "ItemAmount" => 104.7)
      expect(params["SalesAmount"]).to be(105)
    end

    it "maps zero-rated sales with their customs mark and statutory reason" do
      params = issue(tax_type: :zero_rated, customs_clearance: :customs, zero_tax_rate_reason: 71)

      expect(params).to include("TaxType" => "2", "ClearanceMark" => "2", "ZeroTaxRateReason" => "71")
      expect(params["Items"].first["ItemTaxType"]).to eq("2")
      expect(issue(tax_type: :zero_rated, customs_clearance: :non_customs, zero_tax_rate_reason: "79")["ClearanceMark"]).to eq("1")
    end

    it "omits ZeroTaxRateReason when there is none" do
      expect(issue).not_to have_key("ZeroTaxRateReason")
    end

    it "maps exempt and mixed invoices" do
      mixed = issue(tax_type: :mixed, items: [{name: "Tea", unit_price: 100, tax_type: :taxable}, {name: "Rice", unit_price: 50, tax_type: :exempt}])

      expect(issue(tax_type: :exempt)).to include("TaxType" => "3")
      expect(mixed).to include("TaxType" => "9", "SalesAmount" => 150)
      expect(mixed["Items"].map { |item| item["ItemTaxType"] }).to eq(%w[1 3])
    end

    it "lets raw ECPay fields be added or overridden" do
      expect(described_class.issue(invoice, extra: {:InvType => "08", "SpecialTaxType" => 3}))
        .to include("InvType" => "08", "SpecialTaxType" => 3, "vat" => "1")
    end

    describe "ECPay's rules" do
      it "needs a way to reach the buyer" do
        expect { issue(buyer: {name: "王小明"}) }
          .to validation_error(:buyer, "buyer needs an email or a phone number (CustomerEmail / CustomerPhone)")
        expect(issue(buyer: {phone: "0912345678"})).to include("CustomerPhone" => "0912345678", "CustomerEmail" => "")
      end

      it "takes phone numbers as digits only" do
        expect { issue(buyer: {phone: "0912-345-678"}) }
          .to validation_error(:"buyer.phone", 'buyer.phone (CustomerPhone) must contain digits only (got "0912-345-678")')
      end

      it "needs a carrier or paper for a business invoice" do
        expect { issue(buyer: company, print: false) }
          .to validation_error(:carrier, "an invoice with a tax ID needs a carrier or print: true (CarrierType / Print)")
        expect(issue(buyer: company, carrier: :member)).to include("CarrierType" => "1", "Print" => "0")
      end

      it "refuses to print an invoice that is stored in a carrier" do
        expect { issue(buyer: {email: "a@example.com", name: "王小明", address: "台北市"}, carrier: :member, print: true) }
          .to validation_error(:print, /a printed invoice cannot use a :member carrier/)
        expect { issue(buyer: company, carrier: "AB12345678901234", print: true) }.to validation_error(:print)
      end

      it "allows a printed business invoice that is also saved to a mobile barcode" do
        expect(issue(buyer: company, carrier: "/ABC+123", print: true)).to include("CarrierType" => "3", "Print" => "1")
      end

      it "needs a name and address on a printed invoice" do
        expect { issue(buyer: {email: "a@example.com", address: "台北市"}, print: true) }
          .to validation_error(:"buyer.name", "buyer.name (CustomerName) is required for a printed invoice")
        expect { issue(buyer: {email: "a@example.com", name: "王小明"}, print: true) }
          .to validation_error(:"buyer.address", "buyer.address (CustomerAddr) is required for a printed invoice")
        expect(issue(buyer: {email: "a@example.com", name: "王小明", address: "台北市"}, print: true)).to include("Print" => "1", "CarrierType" => "")
      end

      it "needs a customs mark and a reason for zero-rated sales" do
        expect { issue(tax_type: :zero_rated, zero_tax_rate_reason: 71) }
          .to validation_error(:customs_clearance, /customs_clearance \(ClearanceMark\) is required for zero-rated sales/)
        expect { issue(tax_type: :zero_rated, customs_clearance: :customs) }
          .to validation_error(:zero_tax_rate_reason, /zero_tax_rate_reason \(ZeroTaxRateReason\) must be one of "71"/)
        expect { issue(tax_type: :zero_rated, customs_clearance: :customs, zero_tax_rate_reason: 99) }
          .to validation_error(:zero_tax_rate_reason)
      end

      it "applies the zero-rate rules to a mixed invoice with a zero-rated line" do
        items = [{name: "Tea", unit_price: 100, tax_type: :taxable}, {name: "Export", unit_price: 50, tax_type: :zero_rated}]

        expect { issue(tax_type: :mixed, items: items) }.to validation_error(:customs_clearance)
        expect(issue(tax_type: :mixed, items: items, customs_clearance: :customs, zero_tax_rate_reason: 72))
          .to include("TaxType" => "9", "ClearanceMark" => "2", "ZeroTaxRateReason" => "72")
      end

      # One example per row of the limits tables, so a new row is covered
      # the moment it is added.
      builders = {
        "RelateNumber" => ->(text) { {order_no: text} },
        "CustomerID" => ->(text) { {buyer: {email: "a@example.com", customer_id: text}} },
        "CustomerName" => ->(text) { {buyer: {email: "a@example.com", name: text}} },
        "CustomerAddr" => ->(text) { {buyer: {email: "a@example.com", address: text}} },
        "CustomerPhone" => ->(text) { {buyer: {phone: text.tr("x", "9")}} },
        "CustomerEmail" => ->(text) { {buyer: {email: text}} },
        "InvoiceRemark" => ->(text) { {remark: text} },
        "ItemName" => ->(text) { {items: [{name: text, unit_price: 1}]} },
        "ItemWord" => ->(text) { {items: [{name: "Tea", unit_price: 1, unit: text}]} },
        "ItemRemark" => ->(text) { {items: [{name: "Tea", unit_price: 1, remark: text}]} }
      }

      it "has a length example for every limited field" do
        expect(builders.keys).to match_array(described_class::LIMITS.keys + described_class::ITEM_LIMITS.keys)
      end

      described_class::LIMITS.merge(described_class::ITEM_LIMITS).each do |vendor_field, (field, max)|
        it "limits #{field} (#{vendor_field}) to #{max} characters" do
          expect(issue(**builders.fetch(vendor_field).call("x" * max))).to be_a(Hash)
          expect { issue(**builders.fetch(vendor_field).call("x" * (max + 1))) }
            .to validation_error(field, /#{Regexp.escape(field.to_s)} \(#{vendor_field}\) must be at most #{max} characters \(got #{max + 1}\)/)
        end
      end

      it "counts characters, not bytes, so Chinese text gets the full allowance" do
        expect(issue(buyer: {email: "a@example.com", name: "王" * 60})["CustomerName"].length).to eq(60)
      end
    end
  end

  describe ".allowance" do
    def allowance(**overrides)
      described_class.allowance(invoice_no: "AB12345678", issued_on: "2026-12-03", items: [{name: "Shipping", unit_price: 50}], **overrides)
    end

    it "maps the credited lines and their total" do
      expect(allowance(email: "buyer@example.com", buyer_name: "王小明")).to eq(
        "InvoiceNo" => "AB12345678",
        "InvoiceDate" => "2026-12-03",
        "AllowanceNotify" => "E",
        "CustomerName" => "王小明",
        "NotifyMail" => "buyer@example.com",
        "NotifyPhone" => "",
        "AllowanceAmount" => 50,
        "Items" => [{"ItemSeq" => 1, "ItemName" => "Shipping", "ItemCount" => 1, "ItemWord" => "式", "ItemPrice" => 50,
                     "ItemTaxType" => "1", "ItemAmount" => 50}]
      )
    end

    it "notifies by whichever contact details were given" do
      expect(allowance["AllowanceNotify"]).to eq("N")
      expect(allowance(phone: "0912345678")).to include("AllowanceNotify" => "S", "NotifyPhone" => "0912345678")
      expect(allowance(email: "a@example.com", phone: "0912345678")["AllowanceNotify"]).to eq("A")
    end

    it "rounds the credited total half up and honours item tax types" do
      params = allowance(items: [{name: "A", unit_price: 10.25}, {name: "B", unit_price: 10.25, tax_type: :exempt}])

      expect(params["AllowanceAmount"]).to be(21)
      expect(params["Items"].map { |item| item["ItemTaxType"] }).to eq(%w[1 3])
    end

    it "accepts a single item, existing Item objects and raw overrides" do
      item = TaiwanPayments::Invoice::Item.new(name: "Tea", unit_price: 80)

      expect(allowance(items: {name: "Tea", unit_price: 80})["AllowanceAmount"]).to be(80)
      expect(allowance(items: [item], extra: {Reason: "damaged"})).to include("AllowanceAmount" => 80, "Reason" => "damaged")
    end

    it "accepts the issue day as a Time, Date or string" do
      require "date"

      expect(allowance(issued_on: Time.new(2026, 12, 3, 23, 30, 0, "+08:00"))["InvoiceDate"]).to eq("2026-12-03")
      expect(allowance(issued_on: Time.utc(2026, 12, 3, 17, 0, 0))["InvoiceDate"]).to eq("2026-12-04")
      expect(allowance(issued_on: Date.new(2026, 12, 3))["InvoiceDate"]).to eq("2026-12-03")
      expect(allowance(issued_on: "2026/12/03 17:49:30")["InvoiceDate"]).to eq("2026-12-03")
    end

    it "validates its inputs" do
      expect { allowance(items: []) }.to validation_error(:items, "items must contain at least one item")
      expect { allowance(invoice_no: "ab12345678") }.to validation_error(:invoice_no, /invoice_no \(InvoiceNo\) must be 2 capital letters followed by 8 digits/)
      expect { allowance(issued_on: nil) }.to validation_error(:issued_on, "issued_on (InvoiceDate) is required")
      expect { allowance(items: [{name: "x" * 501, unit_price: 1}]) }.to validation_error(:"items.name")
    end
  end

  describe ".reason!" do
    it "requires a reason of at most 20 characters" do
      expect(described_class.reason!("customer returned it")).to eq("customer returned it")
      expect { described_class.reason!(" ") }.to validation_error(:reason, "reason (Reason) is required")
      expect { described_class.reason!("x" * 21) }.to validation_error(:reason, /at most 20 characters/)
    end
  end

  describe ".record" do
    let(:data) do
      {"IIS_Number" => "AB12345678", "IIS_Relate_Number" => "ORD1001", "IIS_Identifier" => "0000000000", "IIS_Customer_Name" => "",
       "IIS_Customer_Email" => "buyer@example.com", "IIS_Sales_Amount" => 1050, "IIS_Tax_Amount" => 0, "IIS_Carrier_Type" => "3",
       "IIS_Carrier_Num" => "/ABC+123", "IIS_Love_Code" => "0", "IIS_Create_Date" => "2026-12-03 17:49:30", "IIS_Invalid_Status" => "0",
       "IIS_Upload_Status" => "1", "IIS_Print_Flag" => "0", "IIS_Remain_Allowance_Amt" => 1050, "IIS_Random_Number" => "5248"}
    end

    it "translates ECPay's record into the neutral one" do
      record = described_class.record(data)

      expect(record).to have_attributes(
        invoice_no: "AB12345678", order_no: "ORD1001", total: 1050, tax_amount: 0, random_number: "5248",
        issued_at: Time.new(2026, 12, 3, 17, 49, 30, "+08:00"), carrier_type: :mobile_barcode, carrier_number: "/ABC+123",
        donation_code: nil, voided?: false, uploaded?: true, printed?: false, remaining_allowance_amount: 1050
      )
      expect(record.buyer).to have_attributes(email: "buyer@example.com", name: nil, tax_id: nil)
      expect(record.raw).to be_frozen.and include("IIS_Number" => "AB12345678")
    end

    it "reads a donated, printed, voided business record" do
      record = described_class.record(data.merge("IIS_Identifier" => "53538851", "IIS_Love_Code" => "168001", "IIS_Carrier_Type" => "",
        "IIS_Carrier_Num" => "", "IIS_Invalid_Status" => "1", "IIS_Upload_Status" => "0", "IIS_Print_Flag" => "1"))

      expect(record).to have_attributes(carrier_type: nil, carrier_number: nil, donation_code: "168001", voided?: true,
        uploaded?: false, printed?: true)
      expect(record.buyer.tax_id).to eq("53538851")
    end

    it "copes with fields ECPay leaves out" do
      expect(described_class.record({"IIS_Number" => "AB12345678"}))
        .to have_attributes(invoice_no: "AB12345678", issued_at: nil, donation_code: nil, carrier_type: nil, voided?: false)
    end
  end
end
