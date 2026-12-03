# frozen_string_literal: true

RSpec.describe TaiwanPayments::Instrumentation do
  let(:events) { [] }
  let!(:subscriber) { described_class.subscribe { |name, payload| events << [name, payload] } }

  after { described_class.unsubscribe(subscriber) }

  it "publishes the event with a duration and returns the block's value" do
    result = described_class.instrument("request.taiwan_payments", operation: "query") { :done }

    expect(result).to eq(:done)
    name, payload = events.fetch(0)
    expect(name).to eq("request.taiwan_payments")
    expect(payload).to include(operation: "query", duration_ms: a_kind_of(Float))
  end

  it "lets the block add to the payload" do
    described_class.instrument("request.taiwan_payments") { |payload| payload[:status] = 200 }

    expect(events.dig(0, 1)).to include(status: 200)
  end

  it "redacts secrets before subscribers see them" do
    described_class.instrument("request.taiwan_payments", params: {"CheckMacValue" => "ABC", "MerchantID" => "1"}) {}

    expect(events.dig(0, 1, :params)).to eq("CheckMacValue" => "[REDACTED]", "MerchantID" => "1")
  end

  it "still publishes, with the error class, when the block raises" do
    expect { described_class.instrument("request.taiwan_payments") { raise ArgumentError, "boom" } }.to raise_error(ArgumentError)

    expect(events.dig(0, 1)).to include(error: "ArgumentError")
  end

  it "stops notifying after unsubscribe" do
    described_class.unsubscribe(subscriber)
    described_class.instrument("request.taiwan_payments") {}

    expect(events).to be_empty
  end
end
