# frozen_string_literal: true

RSpec.describe TaiwanPayments::Error do
  it "carries both languages and reports English by default" do
    error = described_class.new("order missing", zh: "查無訂單")

    expect(error.message).to eq("order missing")
    expect(error.message_en).to eq("order missing")
    expect(error.message_zh).to eq("查無訂單")
  end

  it "reports Chinese when the locale is zh_tw" do
    message = TaiwanPayments.with_locale(:zh_tw) { described_class.new("order missing", zh: "查無訂單").message }

    expect(message).to eq("查無訂單")
  end

  it "falls back to the English text when no Chinese is given" do
    expect(described_class.new("only english").message_zh).to eq("only english")
  end

  it "works with plain raise" do
    expect { raise described_class, "plain" }.to raise_error(described_class, "plain")
  end

  describe TaiwanPayments::ValidationError do
    it "names the offending field" do
      expect(described_class.new("bad", field: :amount).field).to eq(:amount)
    end
  end

  describe TaiwanPayments::HttpError do
    it "keeps the status and body for diagnosis" do
      error = described_class.new("bad gateway", status: 502, body: "<html>")

      expect(error).to be_a(TaiwanPayments::TransportError)
      expect([error.status, error.body]).to eq([502, "<html>"])
    end
  end

  describe TaiwanPayments::ApiError do
    it "prefers our translation in English and the vendor text in Chinese" do
      error = described_class.new(code: 5070357, provider: "ECPay", vendor_message: "自訂編號重覆",
        translation: "This order number already has an invoice.", raw: {"RtnCode" => 5070357})

      expect(error.code).to eq("5070357")
      expect(error.message_en).to eq("ECPay error 5070357: This order number already has an invoice.")
      expect(error.message_zh).to eq("ECPay 錯誤 5070357：自訂編號重覆")
      expect(error.raw).to eq("RtnCode" => 5070357)
    end

    it "shows the vendor text untranslated when the code is unknown" do
      error = described_class.new(code: "999", provider: "ECPay", vendor_message: "未知錯誤")

      expect(error.message_en).to eq("ECPay error 999: 未知錯誤")
    end

    it "still says something when the vendor sends no message" do
      error = described_class.new(code: "0", provider: "ECPay", vendor_message: nil)

      expect(error.message_en).to eq("ECPay error 0: request failed")
    end
  end
end
