# frozen_string_literal: true

require "rails_helper"

RSpec.describe TaiwanPayments::Webhooks, :rails do
  before { TaiwanPayments.configure { |config| config.ecpay_payments = :sandbox } }
  after { TaiwanPayments.reset_configuration! }

  let(:client) { TaiwanPayments.ecpay_payments }
  let(:received) { RailsTestApp::EcpayWebhooksController.received }
  let(:payload) { TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200) }

  it "verifies a callback and acknowledges it the way ECPay requires" do
    post "/webhooks/ecpay/payment/7", payload

    expect(last_response.status).to eq(200)
    expect(last_response.body).to eq("1|OK")
    expect(last_response.media_type).to eq("text/plain")
    expect(received.last).to have_attributes(order_no: "ORD1001", amount: 1200, paid?: true)
  end

  it "accepts the callback without a CSRF token, which a plain controller refuses" do
    expect { post "/protected", payload }.to raise_error(ActionController::InvalidAuthenticityToken)
    expect { post "/webhooks/ecpay/payment/7", payload }.not_to raise_error
  end

  it "verifies only the POST body, ignoring route and query-string parameters" do
    post "/webhooks/ecpay/payment/7?utm_source=mail&RtnCode=0", payload

    expect(last_response.body).to eq("1|OK")
    expect(received.last.raw).to eq(payload)
  end

  it "answers 400 and logs when the signature does not verify" do
    log = StringIO.new
    original_logger = RailsTestApp::EcpayWebhooksController.logger
    RailsTestApp::EcpayWebhooksController.logger = ActiveSupport::Logger.new(log)

    post "/webhooks/ecpay/payment/7", payload.merge("TradeAmt" => "1")

    expect(last_response.status).to eq(400)
    expect(last_response.body).to be_empty
    expect(received).to be_empty
    expect(log.string).to include("[taiwan_payments] rejected a callback: ECPay notification failed CheckMacValue verification")
  ensure
    RailsTestApp::EcpayWebhooksController.logger = original_logger
  end

  it "still answers 400 in an app that has switched logging off" do
    original_logger = RailsTestApp::EcpayWebhooksController.logger
    RailsTestApp::EcpayWebhooksController.logger = nil

    post "/webhooks/ecpay/payment/7", payload.merge("TradeAmt" => "1")

    expect(last_response.status).to eq(400)
  ensure
    RailsTestApp::EcpayWebhooksController.logger = original_logger
  end

  it "refuses a callback signed for a different merchant" do
    post "/webhooks/ecpay/other", payload

    expect(last_response.status).to eq(400)
  end

  it "accepts an explicit client for apps with several merchants" do
    other = TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "9", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)

    post "/webhooks/ecpay/other", TaiwanPayments::Testing.ecpay_payment_notification(other, order_no: "ORD2", amount: 50)

    expect(last_response.body).to eq("1|OK")
    expect(received.last.order_no).to eq("ORD2")
  end

  it "works in API-only controllers, which have no CSRF protection to skip" do
    post "/api/webhooks/ecpay", payload

    expect(last_response.status).to eq(200)
    expect(last_response.body).to eq("1|OK")

    post "/api/webhooks/ecpay", payload.merge("CheckMacValue" => "0" * 64)

    expect(last_response.status).to eq(400)
  end
end
