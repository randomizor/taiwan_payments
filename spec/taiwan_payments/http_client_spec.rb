# frozen_string_literal: true

RSpec.describe TaiwanPayments::HttpClient do
  subject(:client) { described_class.new }

  let(:url) { "https://vendor.test/api/query?x=1" }

  describe "#post_form" do
    it "sends PHP-style form encoding and returns the status and UTF-8 body" do
      stub = stub_request(:post, url)
        .with(body: "Name=Salt+%26+Pepper&Note=%E4%B8%AD%E6%96%87", headers: {"Content-Type" => "application/x-www-form-urlencoded"})
        .to_return(status: 200, body: "RtnMsg=成功".b)

      response = client.post_form(url, {"Name" => "Salt & Pepper", "Note" => "中文"})

      expect(stub).to have_been_requested
      expect(response.status).to eq(200)
      expect(response.body).to eq("RtnMsg=成功")
      expect(response.body.encoding).to eq(Encoding::UTF_8)
    end

    it "returns error statuses instead of raising, because vendors put details in the body" do
      stub_request(:post, url).to_return(status: 500, body: "TradeStatus=10200073")

      expect(client.post_form(url, {}).status).to eq(500)
    end
  end

  describe "#post_json" do
    it "sends JSON" do
      stub = stub_request(:post, url).with(body: '{"MerchantID":"2000132","Data":"abc"}', headers: {"Content-Type" => "application/json"})

      client.post_json(url, {"MerchantID" => "2000132", "Data" => "abc"})

      expect(stub).to have_been_requested
    end
  end

  it "identifies itself with the gem version only" do
    stub = stub_request(:post, url).with(headers: {"User-Agent" => "taiwan_payments/#{TaiwanPayments::VERSION}"})

    client.post_form(url, {})

    expect(stub).to have_been_requested
  end

  it "sends another client name when given one" do
    stub = stub_request(:post, url).with(headers: {"User-Agent" => "ExampleShop/1.0"})

    described_class.new(user_agent: "ExampleShop/1.0").post_form(url, {})

    expect(stub).to have_been_requested
  end

  it "applies the configured timeouts" do
    http = instance_double(Net::HTTP, :use_ssl= => nil, :open_timeout= => nil, :read_timeout= => nil)
    allow(http).to receive(:start).and_return(instance_double(Net::HTTPOK, code: "200", body: ""))
    allow(Net::HTTP).to receive(:new).and_return(http)

    described_class.new(open_timeout: 2, read_timeout: 7).post_form(url, {})

    expect(http).to have_received(:open_timeout=).with(2)
    expect(http).to have_received(:read_timeout=).with(7)
    expect(http).to have_received(:use_ssl=).with(true)
  end

  [Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError, EOFError].each do |network_error|
    it "wraps #{network_error} in TransportError and keeps the cause" do
      stub_request(:post, url).to_raise(network_error)

      expect { client.post_form(url, {}) }.to raise_error(TaiwanPayments::TransportError) { |error|
        expect(error.cause).to be_a(network_error)
        expect(error.message).to include("POST #{url}")
        expect(error.message_zh).to include("連線失敗")
      }
    end
  end

  it "does not retry on failure" do
    stub = stub_request(:post, url).to_timeout

    expect { client.post_form(url, {}) }.to raise_error(TaiwanPayments::TransportError)
    expect(stub).to have_been_requested.once
  end

  describe "instrumentation" do
    let(:events) { [] }
    let!(:subscriber) { TaiwanPayments::Instrumentation.subscribe { |name, payload| events << [name, payload] } }

    after { TaiwanPayments::Instrumentation.unsubscribe(subscriber) }

    it "reports the caller's redacted log payload, the URL and the status" do
      stub_request(:post, url).to_return(status: 200)

      client.post_form(url, {"CheckMacValue" => "ABC"}, log: {provider: "ECPay", operation: "query", params: {"CheckMacValue" => "ABC"}})

      name, payload = events.fetch(0)
      expect(name).to eq("request.taiwan_payments")
      expect(payload).to include(provider: "ECPay", operation: "query", url: url, status: 200, params: {"CheckMacValue" => "[REDACTED]"})
    end

    it "reports failures too" do
      stub_request(:post, url).to_timeout

      expect { client.post_form(url, {}) }.to raise_error(TaiwanPayments::TransportError)
      expect(events.dig(0, 1)).to include(error: "Net::OpenTimeout")
    end
  end
end
