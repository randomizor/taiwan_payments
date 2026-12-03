# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "rack/test"
# spec_helper loaded the gem before Rails existed, so the Railtie has to be
# asked for. In an application Bundler requires the gem after Rails.
require "taiwan_payments/railtie"

# A Rails application small enough to live in this file. It exists to prove
# the Railtie, helper and concern against whichever Rails version is bundled.
module RailsTestApp
  class Application < Rails::Application
    config.root = Dir.mktmpdir("taiwan_payments_rails")
    config.load_defaults Rails::VERSION::STRING.to_f
    config.eager_load = false
    config.secret_key_base = "0" * 64
    config.hosts.clear
    config.logger = ActiveSupport::Logger.new(StringIO.new)
    # Errors should fail the example instead of becoming an error page.
    config.action_dispatch.show_exceptions = :none
    config.content_security_policy { |policy| policy.script_src :self }
    config.content_security_policy_nonce_generator = ->(_request) { "nonce-from-rails" }
  end
end

# Boot before defining controllers, as an application does: Rails switches
# CSRF protection on for ActionController::Base while it initializes.
Rails.application.initialize!

module RailsTestApp
  class EcpayWebhooksController < ActionController::Base
    include TaiwanPayments::Webhooks

    cattr_accessor :received, default: []

    def payment
      received << ecpay_payment_notification
      render_ecpay_ack
    end

    def other_merchant
      client = TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "9", hash_key: "k" * 16, hash_iv: "i" * 16, env: :sandbox)
      received << ecpay_payment_notification(client)
      render_ecpay_ack
    end
  end

  class NewebpayWebhooksController < ActionController::Base
    include TaiwanPayments::Webhooks

    cattr_accessor :received, default: []

    def payment
      received << newebpay_payment_notification
      render_newebpay_ack
    end

    def other_merchant
      client = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS9", hash_key: "k" * 32, hash_iv: "i" * 16, env: :sandbox)
      received << newebpay_payment_notification(client)
      render_newebpay_ack
    end
  end

  class ApiWebhooksController < ActionController::API
    include TaiwanPayments::Webhooks

    def payment
      ecpay_payment_notification
      render_ecpay_ack
    end
  end

  # No concern, so Rails' own CSRF protection applies: the control case.
  class ProtectedController < ActionController::Base
    def payment
      head :ok
    end
  end

  class CheckoutsController < ActionController::Base
    def show
      @form = TaiwanPayments.ecpay_payments.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
        items: ["Oolong tea <2>"], return_url: "https://shop.example/webhooks/ecpay/payment")
      template = params[:manual] ? "<%= taiwan_payments_form(@form, auto_submit: false, submit_text: 'Pay now') %>" : "<%= taiwan_payments_form(@form) %>"
      render inline: template
    end
  end
end

Rails.application.routes.draw do
  scope module: "rails_test_app" do
    post "webhooks/ecpay/payment/:id", to: "ecpay_webhooks#payment"
    post "webhooks/ecpay/other", to: "ecpay_webhooks#other_merchant"
    post "webhooks/newebpay/payment", to: "newebpay_webhooks#payment"
    post "webhooks/newebpay/other", to: "newebpay_webhooks#other_merchant"
    post "api/webhooks/ecpay", to: "api_webhooks#payment"
    post "protected", to: "protected#payment"
    get "checkout", to: "checkouts#show"
  end
end

RSpec.configure do |config|
  config.include Rack::Test::Methods, :rails
  config.include(Module.new { def app = Rails.application }, :rails)
  config.before(:each, :rails) do
    RailsTestApp::EcpayWebhooksController.received.clear
    RailsTestApp::NewebpayWebhooksController.received.clear
  end
end
