# frozen_string_literal: true

require "rails_helper"

RSpec.describe TaiwanPayments::FormHelper, :rails do
  before { TaiwanPayments.configure { |config| config.ecpay_payments = :sandbox } }
  after { TaiwanPayments.reset_configuration! }

  it "is available in every view and renders an auto-submitting checkout form" do
    get "/checkout"

    expect(last_response.status).to eq(200)
    expect(last_response.body).to include(
      '<form id="taiwan-payments-form" method="post" action="https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"',
      '<input type="hidden" name="MerchantTradeNo" value="ORD1001">',
      '<input type="hidden" name="CheckMacValue" value="'
    )
  end

  it "gives the inline script the request's CSP nonce, so a strict policy does not block it" do
    get "/checkout"

    expect(last_response.headers["Content-Security-Policy"]).to include("script-src 'self' 'nonce-nonce-from-rails'")
    expect(last_response.body).to include('<script nonce="nonce-from-rails">HTMLFormElement.prototype.submit.call(')
  end

  it "outputs markup, not escaped text, while escaping the values inside it" do
    get "/checkout"

    expect(last_response.body).not_to include("&lt;form")
    expect(last_response.body).to include('name="ItemName" value="Oolong tea &lt;2&gt;"')
  end

  it "passes options through, for a visible button instead of auto-submit" do
    get "/checkout?manual=1"

    expect(last_response.body).to include('<button type="submit">Pay now</button>')
    expect(last_response.body).not_to include("<script", "<noscript")
  end

  it "works where there is no CSP nonce helper" do
    view = Object.new.extend(described_class)
    form = TaiwanPayments.ecpay_payments.checkout(order_no: "ORD1", amount: 1, description: "x", items: ["x"], return_url: "https://shop.example/hook")

    expect(view.taiwan_payments_form(form)).to be_html_safe.and include("<script>")
    expect(view.taiwan_payments_form(form, nonce: "mine")).to include('<script nonce="mine">')
  end
end
