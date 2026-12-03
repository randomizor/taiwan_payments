# frozen_string_literal: true

RSpec.describe TaiwanPayments::Error do
  it "carries every language and reports English by default" do
    error = described_class.new("order missing", zh: "查無訂單", ja: "注文が見つかりません")

    expect(error.message).to eq("order missing")
    expect(error.message_en).to eq("order missing")
    expect(error.message_zh).to eq("查無訂單")
    expect(error.message_ja).to eq("注文が見つかりません")
  end

  it "reports Chinese when the locale is zh_tw" do
    message = TaiwanPayments.with_locale(:zh_tw) { described_class.new("order missing", zh: "查無訂單").message }

    expect(message).to eq("查無訂單")
  end

  it "reports Japanese when the locale is ja" do
    message = TaiwanPayments.with_locale(:ja) { described_class.new("order missing", zh: "查無訂單", ja: "注文が見つかりません").message }

    expect(message).to eq("注文が見つかりません")
  end

  it "falls back to the English text for a language that was not given" do
    error = described_class.new("only english")

    expect([error.message_zh, error.message_ja]).to eq(["only english", "only english"])
    expect(TaiwanPayments.with_locale(:ja) { described_class.new("only english").message }).to eq("only english")
  end

  it "works with plain raise" do
    expect { raise described_class, "plain" }.to raise_error(described_class, "plain")
  end

  describe TaiwanPayments::ValidationError do
    it "names the offending field" do
      expect(described_class.new("bad", field: :amount).field).to eq(:amount)
    end

    it "carries every language" do
      error = described_class.new("bad", field: :amount, zh: "錯誤", ja: "不正です")

      expect([error.message_zh, error.message_ja]).to eq(["錯誤", "不正です"])
    end
  end

  describe TaiwanPayments::HttpError do
    it "keeps the status and body for diagnosis" do
      error = described_class.new("bad gateway", status: 502, body: "<html>")

      expect(error).to be_a(TaiwanPayments::TransportError)
      expect([error.status, error.body]).to eq([502, "<html>"])
    end

    it "carries every language" do
      error = described_class.new("bad gateway", status: 502, zh: "閘道錯誤", ja: "ゲートウェイエラー")

      expect([error.message_zh, error.message_ja]).to eq(["閘道錯誤", "ゲートウェイエラー"])
    end
  end

  describe TaiwanPayments::ApiError do
    it "prefers our translations in English and Japanese and the vendor text in Chinese" do
      error = described_class.new(code: 5070357, provider: "ECPay", vendor_message: "自訂編號重覆",
        translation: "This order number already has an invoice.", translation_ja: "この注文番号の発票はすでに発行されています。",
        raw: {"RtnCode" => 5070357})

      expect(error.code).to eq("5070357")
      expect(error.message_en).to eq("ECPay error 5070357: This order number already has an invoice.")
      expect(error.message_zh).to eq("ECPay 錯誤 5070357：自訂編號重覆")
      expect(error.message_ja).to eq("ECPay エラー 5070357：この注文番号の発票はすでに発行されています。")
      expect(error.raw).to eq("RtnCode" => 5070357)
    end

    # English is the likelier second language for a Japanese reader than the
    # vendor's Chinese, so a code translated only into English stays English.
    it "uses the English translation in Japanese when there is no Japanese one" do
      error = described_class.new(code: 1, provider: "ECPay", vendor_message: "自訂編號重覆", translation: "Already issued.")

      expect(error.message_ja).to eq("ECPay エラー 1：Already issued.")
    end

    it "shows the vendor text untranslated when the code is unknown" do
      error = described_class.new(code: "999", provider: "ECPay", vendor_message: "未知錯誤")

      expect(error.message_en).to eq("ECPay error 999: 未知錯誤")
      expect(error.message_ja).to eq("ECPay エラー 999：未知錯誤")
    end

    it "still says something when the vendor sends no message" do
      error = described_class.new(code: "0", provider: "ECPay", vendor_message: nil)

      expect(error.message_en).to eq("ECPay error 0: request failed")
    end
  end
end
