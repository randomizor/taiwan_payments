# frozen_string_literal: true

require "bigdecimal"

RSpec.describe TaiwanPayments::Money do
  describe ".twd!" do
    it "accepts whole amounts in any numeric form" do
      expect(described_class.twd!(1200, :amount)).to eq(1200)
      expect(described_class.twd!("1200", :amount)).to eq(1200)
      expect(described_class.twd!(1200.0, :amount)).to eq(1200)
      expect(described_class.twd!(BigDecimal(1200), :amount)).to eq(1200)
    end

    it "rejects fractional amounts instead of rounding them" do
      [12.5, "12.5", BigDecimal("0.1"), Rational(1, 3)].each do |value|
        expect { described_class.twd!(value, :amount, "TotalAmount") }
          .to raise_error(TaiwanPayments::ValidationError, /amount \(TotalAmount\) must be a whole number of TWD/)
      end
    end

    it "rejects zero, negatives and non-numbers" do
      expect { described_class.twd!(0, :amount) }.to raise_error(TaiwanPayments::ValidationError, /greater than 0/)
      expect { described_class.twd!(-5, :amount) }.to raise_error(TaiwanPayments::ValidationError, /greater than 0/)
      [nil, "abc", "", Float::NAN, Float::INFINITY, "0x10"].each do |value|
        expect { described_class.twd!(value, :amount) }.to raise_error(TaiwanPayments::ValidationError)
      end
    end

    it "does not read a leading zero as octal" do
      expect(described_class.twd!("010", :amount)).to eq(10)
    end

    it "explains the problem in Chinese too" do
      expect { described_class.twd!(1.5, :amount) }.to raise_error { |error| expect(error.message_zh).to include("新台幣整數金額") }
    end
  end
end
