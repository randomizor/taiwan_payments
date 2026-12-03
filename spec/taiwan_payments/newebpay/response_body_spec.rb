# frozen_string_literal: true

RSpec.describe TaiwanPayments::NewebPay::ResponseBody do
  it "flattens a JSON response into Status, Message and the fields of Result" do
    fields = described_class.parse(fixture("newebpay/manual/query_response.json"))

    expect(fields.keys.first(4)).to eq(%w[Status Message MerchantID Amt])
    expect(fields).to include("Status" => "SUCCESS", "Message" => "查詢成功", "TradeNo" => "23092714215835071", "TradeStatus" => "1")
    expect(fields).not_to have_key("Result")
  end

  it "turns numbers and nulls into strings, so both formats read alike" do
    fields = described_class.parse(fixture("newebpay/manual/query_response.json"))

    expect(fields).to include("Amt" => "30", "ECI" => "", "CloseAmt" => "")
    expect(fields.values).to all(be_a(String))
  end

  it "reads the String format: one flat, URL-encoded query string" do
    fields = described_class.parse(manual_notification_vector[:plaintext])

    expect(fields).to include("Status" => "SUCCESS", "Message" => "授權成功", "Amt" => "30", "PayTime" => "2023-09-27 14:21:59", "ECI" => "")
  end

  it "gives the same fields for either format of the same result" do
    json = '{"Status":"SUCCESS","Message":"授權成功","Result":{"MerchantID":"MS1","Amt":30,"PayTime":"2023-09-27 14:21:59"}}'
    string = "Status=SUCCESS&Message=%E6%8E%88%E6%AC%8A%E6%88%90%E5%8A%9F&MerchantID=MS1&Amt=30&PayTime=2023-09-27+14%3A21%3A59"

    expect(described_class.parse(json)).to eq(described_class.parse(string))
  end

  it "accepts Result as a JSON string, the way NewebPay's invoice API sends it" do
    body = JSON.generate("Status" => "SUCCESS", "Message" => "ok", "Result" => JSON.generate("TradeNo" => "1", "Amt" => 30))

    expect(described_class.parse(body)).to eq("Status" => "SUCCESS", "Message" => "ok", "TradeNo" => "1", "Amt" => "30")
  end

  it "reads a failure whose Result is empty, an empty list or absent" do
    ['{"Status":"TRA10035","Message":"x","Result":[]}', '{"Status":"TRA10035","Message":"x","Result":""}',
      '{"Status":"TRA10035","Message":"x","Result":null}', '{"Status":"TRA10035","Message":"x"}'].each do |body|
      expect(described_class.parse(body)).to eq("Status" => "TRA10035", "Message" => "x")
    end
  end

  it "keeps the top-level fields of a response that has no Result, such as an e-wallet refund" do
    body = '{"Status":"1000","Message":"ok","EncryptData":"abcd","HashData":"EF01","UID":"MS1","Version":"1.0","Encoding":""}'

    expect(described_class.parse(body)).to include("Status" => "1000", "EncryptData" => "abcd", "HashData" => "EF01")
  end

  it "leaves a nested value as it is instead of flattening it into text" do
    body = '{"Status":"SUCCESS","Message":"ok","Result":{"Amt":30,"Items":[{"ItemName":"Tea"}],"Extra":{"a":1}}}'

    expect(described_class.parse(body)).to include("Amt" => "30", "Items" => [{"ItemName" => "Tea"}], "Extra" => {"a" => 1})
  end

  it "returns nothing for text that is neither format" do
    expect(described_class.parse('{"Status":"SUCCESS",')).to eq({})
    expect(described_class.parse('{"Status":"SUCCESS","Result":"{broken"}')).to eq({})
    expect(described_class.parse("")).to eq({})
    expect(described_class.parse(nil)).to eq({})
  end

  it "ignores whitespace around the body" do
    expect(described_class.parse("\n {\"Status\":\"SUCCESS\"} \n")).to eq("Status" => "SUCCESS")
  end
end
