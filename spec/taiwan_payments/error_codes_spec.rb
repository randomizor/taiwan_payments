# frozen_string_literal: true

RSpec.describe TaiwanPayments::ErrorCodes do
  it "translates a known code" do
    expect(described_class.translate(:ecpay_invoice, 5070357)).to eq("This order number (RelateNumber) already has an invoice.")
  end

  it "translates a known code into Japanese" do
    expect(described_class.translate(:ecpay_invoice, 5070357, :ja)).to eq("この注文番号（RelateNumber）の発票はすでに発行されています。")
  end

  it "returns nil for an unknown code so callers fall back to the vendor text" do
    expect(described_class.translate(:ecpay_payment, "123456789")).to be_nil
    expect(described_class.translate(:ecpay_payment, "123456789", :ja)).to be_nil
  end

  it "fails loudly for a table that does not exist" do
    expect { described_class.translate(:nope, 1) }.to raise_error(KeyError)
  end

  described_class::TABLES.each do |name, table|
    describe "#{name} table" do
      it "has string codes with non-empty text in every language" do
        expect(table).not_to be_empty
        table.each do |code, entry|
          expect(code).to be_a(String), "#{code.inspect} must be quoted in the YAML"
          expect(entry.keys).to contain_exactly("en", "ja", "zh")
          expect(entry.values.map { |text| text.to_s.strip }).to all(satisfy { |text| !text.empty? })
        end
      end

      # A translation pasted into the wrong key would otherwise go unnoticed.
      it "writes its Japanese in Japanese" do
        expect(table.values.map { |entry| entry["ja"] }).to all(match(/[\p{Hiragana}\p{Katakana}]/))
      end
    end
  end
end
