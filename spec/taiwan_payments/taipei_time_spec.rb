# frozen_string_literal: true

require "date"

RSpec.describe TaiwanPayments::TaipeiTime do
  describe ".format" do
    it "renders Taiwan wall-clock time whatever zone the Time is in" do
      utc = Time.utc(2023, 3, 12, 7, 30, 23)

      expect(described_class.format(utc, "%Y/%m/%d %H:%M:%S")).to eq("2023/03/12 15:30:23")
    end

    it "crosses the date line correctly" do
      expect(described_class.format(Time.utc(2026, 12, 31, 16, 0, 0), "%Y/%m/%d %H:%M:%S")).to eq("2027/01/01 00:00:00")
    end
  end

  describe ".parse" do
    it "reads ECPay's slash format as Taiwan time" do
      time = described_class.parse("2026/12/03 17:48:19")

      expect(time).to eq(Time.new(2026, 12, 3, 17, 48, 19, "+08:00"))
      expect(time.utc_offset).to eq(8 * 3600)
    end

    it "reads the dash format used by the e-invoice API" do
      expect(described_class.parse("2026-12-03 17:49:30")).to eq(Time.utc(2026, 12, 3, 9, 49, 30))
    end

    # NewebPay's manual prints its query PayTime this way.
    it "reads a time that runs straight on from the date" do
      expect(described_class.parse("2014-06-2516:43:49")).to eq(Time.new(2014, 6, 25, 16, 43, 49, "+08:00"))
      expect(described_class.parse("2014-06-05 06:43:49")).to eq(Time.new(2014, 6, 5, 6, 43, 49, "+08:00"))
    end

    it "reads a bare date as midnight, or as the end of the day for deadlines" do
      expect(described_class.parse("2026/12/06")).to eq(Time.new(2026, 12, 6, 0, 0, 0, "+08:00"))
      expect(described_class.parse("2026/12/06", end_of_day: true)).to eq(Time.new(2026, 12, 6, 23, 59, 59, "+08:00"))
    end

    it "returns nil for blank or unparseable input" do
      [nil, "", "   ", "not a date", "2026/13/45 00:00:00"].each do |value|
        expect(described_class.parse(value)).to be_nil
      end
    end
  end

  describe ".date" do
    it "formats a Time in Taiwan, not in its own zone" do
      expect(described_class.date(Time.utc(2026, 12, 3, 20, 0, 0))).to eq("2026-12-04")
    end

    it "formats a Date" do
      expect(described_class.date(Date.new(2026, 12, 3))).to eq("2026-12-03")
    end

    it "normalises vendor date strings and passes unknown strings through" do
      expect(described_class.date("2026-12-03 17:49:30")).to eq("2026-12-03")
      expect(described_class.date("2026/12/03")).to eq("2026-12-03")
      expect(described_class.date("whatever")).to eq("whatever")
    end
  end
end
