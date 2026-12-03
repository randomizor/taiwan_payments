# frozen_string_literal: true

require "rails/generators/base"

module TaiwanPayments
  module Generators
    # bin/rails generate taiwan_payments:install
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Creates the taiwan_payments initializer and a controller for ECPay payment callbacks."
      class_option :skip_webhooks, type: :boolean, default: false, desc: "Skip the callback controller and its route"

      def create_initializer
        template "initializer.rb.tt", "config/initializers/taiwan_payments.rb"
      end

      def create_webhook_controller
        return if options[:skip_webhooks]

        template "ecpay_controller.rb.tt", "app/controllers/webhooks/ecpay_controller.rb"
        route 'post "webhooks/ecpay/payment", to: "webhooks/ecpay#payment"'
      end

      def show_next_steps
        say <<~TEXT

          taiwan_payments is ready. Outside production it uses ECPay's public
          test merchants, so you can try a checkout before you have an account.

          Next:
            1. Build a checkout and render it:  <%= taiwan_payments_form(@form) %>
            2. Point return_url at /webhooks/ecpay/payment (ECPay needs a public
               URL: use a tunnel such as ngrok or cloudflared in development).
            3. Add your production keys with: bin/rails credentials:edit --environment production

        TEXT
      end
    end
  end
end
