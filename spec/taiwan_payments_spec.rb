# frozen_string_literal: true

require "open3"
require "rbconfig"

RSpec.describe TaiwanPayments do
  it "has a version" do
    expect(TaiwanPayments::VERSION).to match(/\A\d+\.\d+\.\d+/)
  end

  describe ".locale" do
    it "defaults to English" do
      expect(described_class.locale).to eq(:en)
    end

    it "accepts the spellings apps already use for Traditional Chinese" do
      ["zh-TW", :"zh-TW", :zh_tw, "zh_TW", "zh"].each do |value|
        described_class.locale = value
        expect(described_class.locale).to eq(:zh_tw)
      end
    end

    it "accepts the spellings apps already use for Japanese" do
      ["ja", :ja, "ja-JP", "ja_JP", "JA"].each do |value|
        described_class.locale = value
        expect(described_class.locale).to eq(:ja)
      end
    end

    it "treats anything else as English" do
      described_class.locale = :fr
      expect(described_class.locale).to eq(:en)
    end
  end

  describe ".with_locale" do
    it "switches the locale for the block only" do
      inside = described_class.with_locale("zh-TW") { described_class.locale }

      expect(inside).to eq(:zh_tw)
      expect(described_class.locale).to eq(:en)
    end

    it "restores the previous locale when the block raises" do
      expect { described_class.with_locale(:zh_tw) { raise "boom" } }.to raise_error("boom")
      expect(described_class.locale).to eq(:en)
    end

    it "does not leak into other threads" do
      other = nil
      described_class.with_locale(:zh_tw) { Thread.new { other = described_class.locale }.join }

      expect(other).to eq(:en)
    end
  end

  it "loads without Rails or ActiveSupport" do
    lib = File.expand_path("../lib", __dir__)
    script = 'require "taiwan_payments"; print [defined?(Rails), defined?(ActiveSupport)].compact.size'
    output, status = Open3.capture2e(RbConfig.ruby, "-I", lib, "-e", script)

    expect(status).to be_success, output
    expect(output[-1]).to eq("0")
  end
end
