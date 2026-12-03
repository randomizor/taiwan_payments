# frozen_string_literal: true

RSpec.describe TaiwanPayments::ErrorCodes do
  it "translates a known code" do
    expect(described_class.translate(:ecpay_invoice, 5070357)).to eq("This order number (RelateNumber) already has an invoice.")
  end

  it "returns nil for an unknown code so callers fall back to the vendor text" do
    expect(described_class.translate(:ecpay_payment, "123456789")).to be_nil
  end

  it "fails loudly for a table that does not exist" do
    expect { described_class.translate(:nope, 1) }.to raise_error(KeyError)
  end

  described_class::TABLES.each do |name, table|
    describe "#{name} table" do
      it "has string codes with non-empty English and Chinese text" do
        expect(table).not_to be_empty
        table.each do |code, entry|
          expect(code).to be_a(String), "#{code.inspect} must be quoted in the YAML"
          expect(entry.keys).to contain_exactly("en", "zh")
          expect(entry["en"].to_s.strip).not_to be_empty
          expect(entry["zh"].to_s.strip).not_to be_empty
        end
      end
    end
  end
end
