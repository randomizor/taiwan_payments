# frozen_string_literal: true

RSpec.describe TaiwanPayments::Redactor do
  it "masks keys, signatures and customer details whatever their casing" do
    redacted = described_class.call(
      "MerchantID" => "3002607", "CheckMacValue" => "ABC", :hash_key => "k", "HashIV" => "i",
      "CustomerEmail" => "a@b.tw", "CustomerPhone" => "0912345678", "CustomerName" => "王小明", "CarrierNum" => "/ABC+123"
    )

    expect(redacted).to eq(
      "MerchantID" => "3002607", "CheckMacValue" => "[REDACTED]", :hash_key => "[REDACTED]", "HashIV" => "[REDACTED]",
      "CustomerEmail" => "[REDACTED]", "CustomerPhone" => "[REDACTED]", "CustomerName" => "[REDACTED]", "CarrierNum" => "[REDACTED]"
    )
  end

  it "masks NewebPay's request checksum" do
    expect(described_class.call("MerchantOrderNo" => "ORD1", "CheckValue" => "ABC")).to eq("MerchantOrderNo" => "ORD1", "CheckValue" => "[REDACTED]")
  end

  it "walks nested hashes and arrays" do
    redacted = described_class.call(params: {"Items" => [{"ItemName" => "Widget", "email" => "a@b.tw"}]})

    expect(redacted).to eq(params: {"Items" => [{"ItemName" => "Widget", "email" => "[REDACTED]"}]})
  end

  it "does not modify its input" do
    input = {"CheckMacValue" => "ABC"}

    described_class.call(input)

    expect(input).to eq("CheckMacValue" => "ABC")
  end
end
