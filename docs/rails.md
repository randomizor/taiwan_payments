# Rails

`taiwan_payments` is plain Ruby. When Rails is present it also loads a small integration layer: a view helper, a controller concern, a generator and an `ActiveSupport::Notifications` bridge. Rails 7.1 through 8.1 are tested.

## Install

```ruby
# Gemfile
gem "taiwan_payments"
```

```sh
bin/rails generate taiwan_payments:install
```

The generator creates:

- `config/initializers/taiwan_payments.rb`
- `app/controllers/webhooks/ecpay_controller.rb`
- the route `post "webhooks/ecpay/payment", to: "webhooks/ecpay#payment"`

Pass `--skip-webhooks` to get only the initializer.

Pass `--newebpay` to set up NewebPay payments as well. That adds `app/controllers/webhooks/newebpay_controller.rb`, the route `post "webhooks/newebpay/payment", to: "webhooks/newebpay#payment"`, and a NewebPay entry in the initializer. NewebPay support is experimental: see [NewebPay payments](newebpay-payments.md).

Pass `--ezpay` to set up ezPay e-invoices. That adds an ezPay entry to the initializer and nothing else, because an invoice vendor never calls your server. ezPay support is experimental as well: see [ezPay e-invoices](ezpay-invoices.md).

## Configuration

```ruby
# config/initializers/taiwan_payments.rb
TaiwanPayments.configure do |config|
  if Rails.env.production?
    config.env = :production
    config.ecpay_payments = Rails.application.credentials.dig(:ecpay, :payments)
    config.ecpay_invoices = Rails.application.credentials.dig(:ecpay, :invoices)
  else
    config.ecpay_payments = :sandbox
    config.ecpay_invoices = :sandbox
  end
end
```

`:sandbox` means ECPay's public test merchant. For production, store your keys with `bin/rails credentials:edit --environment production`:

```yaml
ecpay:
  payments:
    merchant_id: "1234567"
    hash_key: "................"
    hash_iv: "................"
  invoices:
    merchant_id: "1234567"
    hash_key: "................"
    hash_iv: "................"
```

Then use the configured clients anywhere:

```ruby
TaiwanPayments.ecpay_payments # => TaiwanPayments::ECPay::PaymentClient
TaiwanPayments.ecpay_invoices # => TaiwanPayments::ECPay::InvoiceClient
```

Clients are built the first time they are used, so the app still boots where credentials are absent, such as asset precompilation and CI. A missing key raises `TaiwanPayments::ConfigurationError` at that first use.

`configure` is a convenience for apps with one merchant per product. If you have several merchants, build clients yourself with `PaymentClient.new` and skip it. Nothing in the gem reads the global configuration implicitly.

### NewebPay

NewebPay has no public test merchant, so it reads keys in every environment and `:sandbox` is not accepted for it:

```ruby
TaiwanPayments.configure do |config|
  config.env = Rails.env.production? ? :production : :sandbox
  config.newebpay_payments = Rails.application.credentials.dig(:newebpay, :payments)
end

TaiwanPayments.newebpay_payments # => TaiwanPayments::NewebPay::PaymentClient
```

```yaml
newebpay:
  payments:
    merchant_id: "MS12345678"
    hash_key: "................................"
    hash_iv: "................"
```

Put the test merchant's keys in the development credentials and the production merchant's in the production ones. [Sandbox setup](sandbox-setup.md#newebpay-register-a-test-merchant) explains how to get a test merchant.

### ezPay

ezPay has no public test merchant either, so it is configured the same way:

```ruby
TaiwanPayments.configure do |config|
  config.env = Rails.env.production? ? :production : :sandbox
  config.ezpay_invoices = Rails.application.credentials.dig(:ezpay, :invoices)
end

TaiwanPayments.ezpay_invoices # => TaiwanPayments::EzPay::InvoiceClient
```

```yaml
ezpay:
  invoices:
    merchant_id: "34567890"
    hash_key: "................................"
    hash_iv: "................"
```

A shop that takes payments through NewebPay and issues invoices through ezPay sets both, and leaves `config.ecpay_invoices` out. [Sandbox setup](sandbox-setup.md#ezpay-register-a-test-merchant) explains how to get a test merchant.

## Checkout form

```ruby
class CheckoutsController < ApplicationController
  def create
    order = current_user.orders.find(params[:order_id])
    @form = TaiwanPayments.ecpay_payments.checkout(
      order_no: order.number,
      amount: order.total,
      description: "Order #{order.number}",
      items: order.line_items.map(&:name),
      return_url: webhooks_ecpay_payment_url,
      client_back_url: order_url(order)
    )
  end
end
```

```erb
<%# app/views/checkouts/create.html.erb %>
<p>Taking you to ECPay...</p>
<%= taiwan_payments_form(@form) %>
```

`taiwan_payments_form` renders hidden inputs and a script that submits the form, with a `<noscript>` button as a fallback. If your app sets a Content-Security-Policy with nonces, the helper adds the request's nonce to the script. Without it, a strict policy would block the script and leave the customer on a blank page.

Options are passed to `HostedForm#to_html`:

```erb
<%= taiwan_payments_form(@form, auto_submit: false, submit_text: "Pay with ECPay") %>
```

`return_url` must be an absolute public URL, so use the `_url` route helper and make sure `default_url_options` has your real host. In development, pass your tunnel's URL.

## Webhook controller

```ruby
module Webhooks
  class EcpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = ecpay_payment_notification
      # ... update the order ...
      render_ecpay_ack
    end
  end
end
```

Including `TaiwanPayments::Webhooks`:

- **switches CSRF protection off for that controller.** ECPay cannot send your CSRF token. The signature check replaces it. Keep callbacks in a controller of their own for this reason.
- adds `ecpay_payment_notification`, which verifies the POST body and returns the notification. Pass a client as the argument if you do not use the global configuration.
- adds `render_ecpay_ack`, which renders the plain text `1|OK`.
- rescues `TaiwanPayments::SignatureError` with HTTP 400 and a warning in the log.

If `ApplicationController` requires a login, skip that filter in the webhook controller. ECPay cannot log in:

```ruby
skip_before_action :authenticate_user!
```

It works in `ActionController::API` controllers too.

For NewebPay the same concern adds `newebpay_payment_notification`, which verifies and decrypts the POST body, and `render_newebpay_ack`. A NewebPay notification that verifies but cannot be decrypted raises `TaiwanPayments::DecryptionError`, which is answered with HTTP 400 as well.

```ruby
module Webhooks
  class NewebpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = newebpay_payment_notification
      # ... update the order ...
      render_newebpay_ack
    end
  end
end
```

See [Webhooks](webhooks.md) for what to do inside the action.

## Issuing the invoice

Issue invoices from a background job after the order is paid, so that a slow or failed call to ECPay never blocks the payment callback:

```ruby
class IssueInvoiceJob < ApplicationJob
  retry_on TaiwanPayments::TransportError, wait: :polynomially_longer

  def perform(order)
    return if order.invoice_no.present?

    invoice = TaiwanPayments::Invoice.new(
      order_no: order.number,
      buyer: {email: order.email, tax_id: order.tax_id, name: order.company_name, address: order.address},
      carrier: order.mobile_barcode.presence,
      donation_code: order.donation_code.presence,
      items: order.line_items.map { |line| {name: line.name, quantity: line.quantity, unit_price: line.unit_price} }
    )
    result = TaiwanPayments.ecpay_invoices.issue(invoice)
    order.update!(invoice_no: result.invoice_no, invoice_issued_at: result.issued_at)
  rescue TaiwanPayments::ApiError => error
    raise unless error.code == "5070357" # already issued for this order number

    record = TaiwanPayments.ecpay_invoices.find(order_no: order.number)
    order.update!(invoice_no: record.invoice_no, invoice_issued_at: record.issued_at)
  end
end
```

The gem never retries on its own. ECPay refuses a second invoice for the same `order_no`, which is what makes retrying the job safe.

## Instrumentation

Every HTTP call to a vendor is published as `request.taiwan_payments`:

```ruby
ActiveSupport::Notifications.subscribe("request.taiwan_payments") do |event|
  Rails.logger.info(
    "[taiwan_payments] #{event.payload[:provider]} #{event.payload[:operation]} " \
    "status=#{event.payload[:status]} #{event.payload[:duration_ms]}ms"
  )
end
```

The payload has `:provider`, `:operation`, `:url`, `:status`, `:duration_ms`, `:error` when the call raised, and `:params`, the request fields before encryption. Keys, signatures and customer details (name, address, phone, email, carrier number) are replaced with `[REDACTED]` before any subscriber sees them.

## Errors in the user's language

```ruby
around_action { |_controller, action| TaiwanPayments.with_locale(I18n.locale, &action) }
```

`error.message` then follows the request's locale: Chinese for any `zh` locale, Japanese for `ja`, English otherwise. `message_en`, `message_zh` and `message_ja` are always available.
