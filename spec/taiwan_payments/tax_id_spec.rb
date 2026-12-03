# frozen_string_literal: true

RSpec.describe TaiwanPayments::TaxId do
  describe ".valid?" do
    it "accepts real company numbers" do
      # ECPay's own, plus two long-standing published examples.
      expect(%w[53538851 10458575 04595257]).to all(satisfy { |number| described_class.valid?(number) })
    end

    it "accepts either reading of a seventh digit of 7" do
      # 7 x 4 = 28, whose digits count as 10 or as 1. Only the second reading
      # makes this number's checksum divisible.
      expect(described_class.valid?("19312376")).to be(true)
    end

    it "accepts numbers that only pass the divisible-by-5 rule in force since 2023" do
      expect(described_class.valid?("00000005")).to be(true)
    end

    it "rejects a failed checksum" do
      # ECPay's stage API refuses this same number with code 5000034.
      expect(described_class.valid?("12345678")).to be(false)
    end

    it "rejects anything that is not eight digits" do
      expect(["5353885", "535388511", "5353885A", " 53538851", "", nil]).to all(satisfy { |value| !described_class.valid?(value) })
    end

    it "accepts an integer" do
      expect(described_class.valid?(53_538_851)).to be(true)
    end
  end
end
