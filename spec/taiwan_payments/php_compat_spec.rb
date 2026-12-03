# frozen_string_literal: true

RSpec.describe TaiwanPayments::PhpCompat do
  describe ".urlencode" do
    # Expected values are PHP's own urlencode() output.
    {
      "a b" => "a+b",
      "a+b" => "a%2Bb",
      "-_." => "-_.",
      "~" => "%7E",
      "!*'()" => "%21%2A%27%28%29",
      "a=1&b=2" => "a%3D1%26b%3D2",
      "https://example.com/a?b" => "https%3A%2F%2Fexample.com%2Fa%3Fb",
      "中文" => "%E4%B8%AD%E6%96%87",
      "100%" => "100%25",
      "" => ""
    }.each do |input, expected|
      it "encodes #{input.inspect} as PHP does" do
        expect(described_class.urlencode(input)).to eq(expected)
      end
    end

    it "accepts non-string values" do
      expect(described_class.urlencode(30)).to eq("30")
      expect(described_class.urlencode(nil)).to eq("")
    end
  end

  describe ".urldecode" do
    it "reverses urlencode, including multi-byte text" do
      original = "Salt & Pepper + 中文 100% ~!*'()"

      decoded = described_class.urldecode(described_class.urlencode(original))

      expect(decoded).to eq(original)
      expect(decoded.encoding).to eq(Encoding::UTF_8)
    end

    it "accepts lowercase hex and %20, as .NET servers send" do
      expect(described_class.urldecode("%e4%b8%ad%20a+b")).to eq("中 a b")
    end

    it "leaves malformed escapes alone" do
      expect(described_class.urldecode("50%zz")).to eq("50%zz")
    end
  end

  describe ".http_build_query" do
    it "matches the example in NewebPay's manual" do
      params = {"MerchantID" => "MS12345678", "Amt" => 30, "NotifyURL" => "https://webhook.site/d4db5ad1", "ReturnURL" => "", "ItemDesc" => "test"}

      expect(described_class.http_build_query(params))
        .to eq("MerchantID=MS12345678&Amt=30&NotifyURL=https%3A%2F%2Fwebhook.site%2Fd4db5ad1&ReturnURL=&ItemDesc=test")
    end

    it "keeps insertion order" do
      expect(described_class.http_build_query("b" => 1, "a" => 2)).to eq("b=1&a=2")
    end
  end

  describe ".parse_query" do
    it "round-trips http_build_query" do
      params = {"a" => "1 2", "b" => "x&y=z", "c" => "", "名" => "值"}

      expect(described_class.parse_query(described_class.http_build_query(params))).to eq(params)
    end

    it "ignores empty segments" do
      expect(described_class.parse_query("a=1&&=x&b")).to eq("a" => "1", "b" => "")
    end
  end
end
