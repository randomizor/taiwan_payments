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

  describe "NewebPay" do
    before do
      TaiwanPayments.configure { |config| config.newebpay_payments = NewebPayHelpers::MANUAL_CREDENTIALS.merge(env: :sandbox) }
    end

    let(:newebpay) { TaiwanPayments.newebpay_payments }
    let(:newebpay_received) { RailsTestApp::NewebpayWebhooksController.received }
    let(:notification) { TaiwanPayments::Testing.newebpay_payment_notification(newebpay, order_no: "ORD1001", amount: 1200) }

    def with_log
      log = StringIO.new
      original_logger = RailsTestApp::NewebpayWebhooksController.logger
      RailsTestApp::NewebpayWebhooksController.logger = ActiveSupport::Logger.new(log)
      yield
      log.string
    ensure
      RailsTestApp::NewebpayWebhooksController.logger = original_logger
    end

    it "verifies and decrypts a notification, and answers with HTTP 200" do
      post "/webhooks/newebpay/payment", notification

      expect(last_response.status).to eq(200)
      expect(last_response.body).to eq("OK")
      expect(last_response.media_type).to eq("text/plain")
      expect(newebpay_received.last).to have_attributes(order_no: "ORD1001", amount: 1200, paid?: true)
    end

    it "reads the callback printed in NewebPay's manual" do
      post "/webhooks/newebpay/payment", manual_notification_vector[:params]

      expect(last_response.status).to eq(200)
      expect(newebpay_received.last).to have_attributes(order_no: "Vanespl_ec_1695795668", amount: 30)
    end

    it "accepts the callback without a CSRF token" do
      expect { post "/webhooks/newebpay/payment", notification }.not_to raise_error
    end

    it "reads only the POST body, so a query string cannot stand in for it" do
      post "/webhooks/newebpay/payment?TradeSha=#{"0" * 64}&Status=MPG03009", notification

      expect(last_response.status).to eq(200)
      expect(newebpay_received.last).to be_paid
    end

    it "answers 400 and logs when TradeSha does not verify" do
      log = with_log { post "/webhooks/newebpay/payment", notification.merge("TradeSha" => "0" * 64) }

      expect(last_response.status).to eq(400)
      expect(last_response.body).to be_empty
      expect(newebpay_received).to be_empty
      expect(log).to include("[taiwan_payments] rejected a callback: NewebPay notification failed TradeSha verification")
    end

    it "answers 400 and logs when a signed callback cannot be read" do
      log = with_log { post "/webhooks/newebpay/payment", notification.merge("EncryptType" => "1") }

      expect(last_response.status).to eq(400)
      expect(newebpay_received).to be_empty
      expect(log).to include("[taiwan_payments] rejected a callback: NewebPay sent this notification with EncryptType=1")
    end

    it "refuses a callback signed for a different merchant, and accepts an explicit client" do
      other = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS9", hash_key: "k" * 32, hash_iv: "i" * 16, env: :sandbox)

      post "/webhooks/newebpay/other", notification
      expect(last_response.status).to eq(400)

      post "/webhooks/newebpay/other", TaiwanPayments::Testing.newebpay_payment_notification(other, order_no: "ORD2", amount: 50)
      expect(last_response.body).to eq("OK")
      expect(newebpay_received.last.order_no).to eq("ORD2")
    end
  end

  it "works in API-only controllers, which have no CSRF protection to skip" do
    post "/api/webhooks/ecpay", payload

    expect(last_response.status).to eq(200)
    expect(last_response.body).to eq("1|OK")

    post "/api/webhooks/ecpay", payload.merge("CheckMacValue" => "0" * 64)

    expect(last_response.status).to eq(400)
  end
end
