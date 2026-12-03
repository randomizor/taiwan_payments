# frozen_string_literal: true

require "bigdecimal"

RSpec.describe TaiwanPayments::Decimal do
  describe ".parse" do
    it "keeps a float as the decimal it was written as" do
      # The binary value of 34.9 is 34.89999999999999857891452848...
      expect(described_class.parse(34.9, :price)).to eq(Rational(349, 10))
      expect(described_class.parse(34.9, :price) * 3).to eq(Rational(1047, 10))
    end

    it "accepts integers, rationals, numeric strings and BigDecimal" do
      expect(described_class.parse(500, :price)).to eq(500r)
      expect(described_class.parse(Rational(1, 4), :price)).to eq(Rational(1, 4))
      expect(described_class.parse("34.90", :price)).to eq(Rational(349, 10))
      expect(described_class.parse(BigDecimal("0.1"), :price)).to eq(Rational(1, 10))
    end

    it "rejects values that are not numbers, naming the field" do
      [nil, "", "abc", Float::NAN, Float::INFINITY, BigDecimal("NaN"), Object.new].each do |value|
        expect { described_class.parse(value, :"items.unit_price") }
          .to raise_error(TaiwanPayments::ValidationError, /items\.unit_price must be a number/) { |error|
            expect(error.field).to eq(:"items.unit_price")
            expect(error.message_zh).to include("必須是數字")
          }
      end
    end
  end

  describe ".to_number" do
    it "emits whole values as integers so JSON carries no stray .0" do
      expect(described_class.to_number(500r)).to be(500)
      expect(JSON.generate(described_class.to_number(Rational(1000, 2)))).to eq("500")
    end

    it "emits fractions as floats, to seven decimal places" do
      expect(described_class.to_number(Rational(1047, 10))).to eq(104.7)
      expect(described_class.to_number(Rational(1, 3))).to eq(0.3333333)
    end
  end

  describe ".plain" do
    it "writes whole values without a decimal point" do
      expect([500r, Rational(1000, 2), 0r, -3r].map { |value| described_class.plain(value) }).to eq(%w[500 500 0 -3])
    end

    it "writes fractions out with only the places they need, seven at most" do
      expect(described_class.plain(Rational(1047, 10))).to eq("104.7")
      expect(described_class.plain(Rational("1200.50"))).to eq("1200.5")
      expect(described_class.plain(Rational(1, 3))).to eq("0.3333333")
      expect(described_class.plain(Rational(2, 3))).to eq("0.6666667")
      expect(described_class.plain(Rational("-0.05"))).to eq("-0.05")
    end

    # Float#to_s gives "1.0e-05" here, which no vendor reads as a number.
    it "never switches to an exponent" do
      expect(described_class.plain(Rational("0.00001"))).to eq("0.00001")
      expect(described_class.plain(Rational("12345678901.2345678"))).to eq("12345678901.2345678")
    end

    it "rounds what is beyond the seventh place half up" do
      expect(described_class.plain(Rational("0.00000005"))).to eq("0.0000001")
      expect(described_class.plain(Rational("0.00000004"))).to eq("0")
      expect(described_class.plain(Rational("0.99999995"))).to eq("1")
    end
  end

  describe ".round" do
    it "rounds half up, as Taiwanese invoices do, not half to even" do
      expect([Rational(1, 2), Rational(3, 2), Rational(5, 2)].map { |value| described_class.round(value) }).to eq([1, 2, 3])
    end

    it "rounds to the nearest dollar otherwise" do
      expect(described_class.round(Rational(1047, 10))).to be(105)
      expect(described_class.round(Rational(1044, 10))).to be(104)
    end
  end
end
