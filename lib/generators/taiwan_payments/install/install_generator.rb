# frozen_string_literal: true

require "rails/generators/base"

module TaiwanPayments
  module Generators
    # bin/rails generate taiwan_payments:install
    class InstallGenerator < ::Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      desc "Creates the taiwan_payments initializer and a controller for ECPay payment callbacks."
      class_option :skip_webhooks, type: :boolean, default: false, desc: "Skip the callback controllers and their routes"
      class_option :newebpay, type: :boolean, default: false, desc: "Also set up NewebPay payments (experimental)"
      class_option :ezpay, type: :boolean, default: false, desc: "Also set up ezPay e-invoices (experimental)"

      def create_initializer
        template "initializer.rb.tt", "config/initializers/taiwan_payments.rb"
      end

      def create_webhook_controller
        return if options[:skip_webhooks]

        template "ecpay_controller.rb.tt", "app/controllers/webhooks/ecpay_controller.rb"
        route 'post "webhooks/ecpay/payment", to: "webhooks/ecpay#payment"'
        return unless options[:newebpay]

        template "newebpay_controller.rb.tt", "app/controllers/webhooks/newebpay_controller.rb"
        route 'post "webhooks/newebpay/payment", to: "webhooks/newebpay#payment"'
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
        say <<~TEXT if options[:newebpay]
          NewebPay support is experimental, and NewebPay has no public test
          merchant. Before its client works:
            1. Register a test merchant at https://cwww.newebpay.com and copy its
               merchant ID, HashKey and HashIV.
            2. Add them under newebpay: payments: with bin/rails credentials:edit
            3. Point notify_url at /webhooks/newebpay/payment. Send the browser
               (return_url) somewhere else: NewebPay posts the result to both.

        TEXT
        say <<~TEXT if options[:ezpay]
          ezPay support is experimental, and ezPay has no public test merchant.
          Before its client works:
            1. Register a test merchant at https://cinv.ezpay.com.tw and copy its
               merchant ID, HashKey and HashIV.
            2. Add them under ezpay: invoices: with bin/rails credentials:edit
            3. Add an invoice number track (字軌) for the current period in
               ezPay's back office. Issuing fails without one.

        TEXT
      end
    end
  end
end
