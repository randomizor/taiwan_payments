# frozen_string_literal: true

RSpec.describe TaiwanPayments::Validation do
  def error_from
    yield
    nil
  rescue TaiwanPayments::ValidationError => error
    error
  end

  it "names both our keyword and the vendor field" do
    error = error_from { described_class.present!("", :order_no, "MerchantTradeNo") }

    expect(error.field).to eq(:order_no)
    expect(error.message_en).to eq("order_no (MerchantTradeNo) is required")
    expect(error.message_zh).to eq("order_no (MerchantTradeNo) 為必填")
  end

  it "returns the value when it passes, so guards can be chained" do
    expect(described_class.present!("x", :f)).to eq("x")
    expect(described_class.max_length!("abc", 3, :f)).to eq("abc")
    expect(described_class.http_url!("https://a.test/x", :f)).to eq("https://a.test/x")
    expect(described_class.one_of!(:a, %i[a b], :f)).to eq(:a)
  end

  it "counts characters, not bytes, for length limits" do
    expect(described_class.max_length!("中文字", 3, :f)).to eq("中文字")
    expect { described_class.max_length!("中文字元", 3, :f) }.to raise_error(TaiwanPayments::ValidationError, /at most 3 characters \(got 4\)/)
  end

  it "rejects URLs that are not http(s) or are too long" do
    ["ftp://a.test", "javascript:alert(1)", "a.test/x", "https://a.test/has space", ""].each do |url|
      expect { described_class.http_url!(url, :return_url, "ReturnURL") }.to raise_error(TaiwanPayments::ValidationError, /must be an http\(s\) URL/)
    end
    expect { described_class.http_url!("https://a.test/#{"x" * 200}", :return_url) }.to raise_error(TaiwanPayments::ValidationError, /at most 200/)
  end

  it "lists the allowed values" do
    expect { described_class.one_of!(:x, %i[a b], :kind) }.to raise_error(TaiwanPayments::ValidationError, "kind must be one of :a, :b (got :x)")
  end
end
