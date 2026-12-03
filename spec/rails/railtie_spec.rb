# frozen_string_literal: true

require "rails_helper"

RSpec.describe TaiwanPayments::Railtie, :rails do
  it "republishes gem events through ActiveSupport::Notifications, already redacted" do
    stub_request(:post, "#{ECPayHelpers::INVOICE_HOST}/B2CInvoice/Issue").to_return(body: invoice_fixture("issue_success"))
    invoice = TaiwanPayments::Invoice.new(order_no: "ORD1", buyer: {email: "buyer@example.com"}, items: [{name: "Tea", unit_price: 100}])
    events = []

    ActiveSupport::Notifications.subscribed(->(event) { events << event }, "request.taiwan_payments") do
      invoice_client.issue(invoice)
    end

    expect(events.size).to eq(1)
    expect(events.first.payload).to include(provider: "ECPay", operation: "issue", status: 200)
    expect(events.first.payload[:duration_ms]).to be_a(Float)
    expect(events.first.payload[:params]).to include("CustomerEmail" => "[REDACTED]")
  end

  it "mixes the form helper into ActionView" do
    expect(ActionView::Base.ancestors).to include(TaiwanPayments::FormHelper)
  end
end
