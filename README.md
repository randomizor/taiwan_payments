# taiwan_payments

**English** | [繁體中文](README.zh-TW.md) | [日本語](README.ja.md)

[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-ffdd00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/randomizor)

Take payments and issue e-invoices in Taiwan from Ruby. ECPay (綠界) payments and e-invoices work today. NewebPay (藍新) payments and ezPay (簡單付) e-invoices are experimental.

```ruby
payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant, nothing to sign up for
form = payments.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  items: ["Oolong tea x2"], return_url: "https://shop.example/webhooks/ecpay/payment")
form.to_html # send this to the customer's browser and they land on ECPay's payment page
```

## Why this gem

- **Runs in a minute.** ECPay's public test merchants are built in, so a checkout and an invoice work before you have an account.
- **Payments and e-invoices together.** Selling in Taiwan needs both: a payment, then a government-regulated invoice (統一發票) for it.
- **Written for people who do not read Chinese, and those who do.** English API and docs, errors in English, Chinese and Japanese, and a [glossary](docs/glossary/) that maps every vendor field to its Chinese name and its meaning.
- **No dependencies.** Plain Ruby on the standard library. The Rails integration loads only when Rails is there.
- **Verified, not guessed.** Signatures and encryption are checked against ECPay's published test vectors. Every API call was run against ECPay's stage environment and its real responses are the spec fixtures. 100% line and branch coverage.
- **Safe by default.** Callbacks must pass signature verification before you can read them. Keys and customer details are masked in logs. Nothing that moves money is retried automatically.
- **Testable.** Helpers build correctly signed fake callbacks and encrypted fake API responses, so your own specs need no network.

| | Payments | E-invoices |
| --- | --- | --- |
| ECPay 綠界 | Yes | Yes (B2C API, including invoices with a company tax ID) |
| NewebPay 藍新 | [Experimental](#newebpay-experimental) | |
| ezPay 簡單付 | | [Experimental](#ezpay-experimental) |

New to payments in Taiwan? Read [Taiwan payments 101](docs/taiwan-payments-101.md) first. It explains carriers, tax IDs, convenience store payments and the receipt lottery in ten minutes.

Not writing Ruby? The [API guide](https://randomizor.github.io/taiwan_payments/) explains the same requests, signatures and callbacks for any language, with runnable examples in curl, PHP, Node.js, Python and Go, in English, 繁體中文 and 日本語. Its [glossary](https://randomizor.github.io/taiwan_payments/glossary.html) gives terms such as 載具, 折讓 and 字軌 in Chinese, English and Japanese.

## Install

```ruby
# Gemfile
gem "taiwan_payments"
```

Ruby 3.2 or newer. Rails is optional; 7.1 through 8.1 are tested.

## Quick start with Rails

```sh
bin/rails generate taiwan_payments:install
```

This writes `config/initializers/taiwan_payments.rb`, a `Webhooks::EcpayController` and its route. Outside production the initializer uses ECPay's test merchants. For production it reads your keys from Rails credentials.

Send the customer to pay:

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
<%= taiwan_payments_form(@form) %>
```

ECPay then calls your server when the customer has paid:

```ruby
module Webhooks
  class EcpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = ecpay_payment_notification # verified, or the request is answered with 400
      order = Order.find_by!(number: notification.order_no)
      order.mark_paid!(trade_no: notification.trade_no) if notification.paid? && !order.paid?
      render_ecpay_ack # ECPay retries until it reads "1|OK"
    end
  end
end
```

ECPay needs a public URL for `return_url`, so use a tunnel such as ngrok or cloudflared in development. [Webhooks](docs/webhooks.md) covers the three kinds of callback and the mistakes that lose orders. [Rails](docs/rails.md) covers the helper, the concern and the generator.

## Payments

<!-- runnable -->
```ruby
require "taiwan_payments"

payments = TaiwanPayments::ECPay::PaymentClient.sandbox
# With your own keys:
# TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "...", hash_key: "...", hash_iv: "...", env: :production)

form = payments.checkout(
  order_no: "ORD1001",                 # yours, unique, up to 20 letters and digits
  amount: 1200,                        # whole TWD
  description: "Order 1001",
  items: ["Oolong tea x2", "Shipping"],
  return_url: "https://shop.example/webhooks/ecpay/payment",
  payment_method: :credit              # or :atm, :cvs, :barcode, :web_atm, :apple_pay, ... default :all
)

form.action_url             # => "https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"
form.fields["TotalAmount"]  # => "1200"
form.fields["ChoosePayment"] # => "Credit"
```

ECPay only accepts a checkout that arrives as a form POST from the customer's browser, so the gem hands you the form instead of calling ECPay itself. Render `form.to_html`, or build your own form from `form.action_url` and `form.fields`.

When the callback arrives, pass the POSTed fields to `notification`. It raises `TaiwanPayments::SignatureError` unless ECPay signed them with your keys.

<!-- runnable -->
```ruby
require "taiwan_payments/testing" # builds a signed callback, standing in for ECPay here
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

notification = payments.notification(params)
notification.paid?          # => true
notification.order_no       # => "ORD1001"
notification.amount         # => 1200
notification.payment_method # => :credit
notification.status         # => :paid
notification.ack            # => "1|OK"
```

`status` is `:paid`, `:awaiting_payment` (an ATM account or convenience store code was issued and the customer still has to pay), `:simulated` (someone pressed "simulate payment" in ECPay's back office, so no money moved) or `:failed`.

If a callback never arrives, ask ECPay:

<!-- runnable -->
```ruby
trade = payments.query(order_no: "ORD1001") # nil when ECPay has never seen the order
trade.paid?    # => true
trade.amount   # => 1200
trade.trade_no # => "2612031748190001"
```

Card payments can be refunded with `payments.refund(order_no:, trade_no:, amount:)`. See [ECPay payments](docs/ecpay-payments.md) for every option, each payment method, instalments, and capture and refund.

## E-invoices

Describe the invoice once. The model is not tied to ECPay, so the same object works with [ezPay](#ezpay-experimental).

<!-- runnable -->
```ruby
invoice = TaiwanPayments::Invoice.new(
  order_no: "ORD1001",
  buyer: {email: "buyer@example.com"},
  items: [
    {name: "Oolong tea", quantity: 2, unit_price: 500},
    {name: "Shipping", unit_price: 50}
  ]
)
invoice.total # => 1050

invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox
result = invoices.issue(invoice)
result.invoice_no    # => "OQ13570511"
result.random_number # => "5248"
```

How the buyer receives the invoice is the part that surprises newcomers. The model picks the usual default and lets you override it:

| The buyer | Pass | Result |
| --- | --- | --- |
| gave nothing special | nothing | Stored in ECPay's member carrier. ECPay emails the buyer. |
| has a mobile barcode (手機條碼) | `carrier: "/ABC+123"` | Stored in their own carrier |
| wants to donate it | `donation_code: "168001"` | Given to that charity |
| is a company | `buyer: {tax_id: "53538851", name: "...", address: "...", email: "..."}` | Business invoice, printed |
| wants paper | `print: true` and the buyer's name and address | Printed |

Refunds have two forms. Within the two-month tax period you void the invoice. After it, or for a partial refund, you issue an allowance (折讓), which is a credit note.

<!-- runnable -->
```ruby
invoices.void(invoice_no: "OQ13570511", issued_on: result.issued_at, reason: "Order cancelled") # => true

credit = invoices.allowance(invoice_no: "OQ13570511", issued_on: result.issued_at,
  items: [{name: "Shipping", unit_price: 50}], email: "buyer@example.com")
credit.remaining_amount # => 1000

record = invoices.find(order_no: "ORD1001") # nil when there is no such invoice
record.voided? # => false
record.total   # => 1050
```

[ECPay e-invoices](docs/ecpay-invoices.md) covers tax types, zero-rated sales, scheduled invoices, printing, and checking donation codes and mobile barcodes.

## NewebPay (experimental)

> NewebPay support is experimental. Built from the official spec and tested offline, but not yet verified against NewebPay's sandbox. If you have test credentials, we'd love your help.

NewebPay (藍新) has no public test merchant, so you bring your own keys:

```ruby
newebpay = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS12345678",
  hash_key: ENV.fetch("NEWEBPAY_HASH_KEY"), hash_iv: ENV.fetch("NEWEBPAY_HASH_IV"), env: :sandbox)

form = newebpay.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  notify_url: "https://shop.example/webhooks/newebpay/payment")

# In the action behind notify_url:
notification = newebpay.notification(request.request_parameters) # verifies TradeSha, decrypts TradeInfo
notification.paid? # true once money has moved, not for a payment code that was issued
```

The client also queries orders, captures and refunds card payments, and refunds e-wallet payments. `bin/rails generate taiwan_payments:install --newebpay` adds a controller and the configuration for it.

[NewebPay payments](docs/newebpay-payments.md) has the details. It lists every place where NewebPay's manual and its recorded behaviour differ, and ends with [two commands](docs/newebpay-payments.md#help-verify-it) that settle most open questions if you have a test merchant.

## ezPay (experimental)

> ezPay support is experimental. Built from the official spec and tested offline, but not yet verified against ezPay's sandbox. If you have test credentials, we'd love your help.

ezPay (簡單付) is NewebPay's sister company, and the usual way to issue invoices for payments taken through NewebPay. It has no public test merchant either, so you bring your own keys. The invoice is the same object as above:

```ruby
ezpay = TaiwanPayments::EzPay::InvoiceClient.new(merchant_id: "34567890",
  hash_key: ENV.fetch("EZPAY_HASH_KEY"), hash_iv: ENV.fetch("EZPAY_HASH_IV"), env: :sandbox)

result = ezpay.issue(invoice) # raises SignatureError unless the answer carries ezPay's CheckCode
result.invoice_no

ezpay.void(invoice_no: result.invoice_no, reason: "Order cancelled")
ezpay.allowance(invoice_no: result.invoice_no, order_no: "ORD1001", items: [{name: "Shipping", unit_price: 50}])
ezpay.find(order_no: "ORD1001", amount: 1050) # nil when there is no such invoice
```

The client also schedules invoices, confirms and voids allowances, and checks mobile barcodes and donation codes. ezPay asks for different things than ECPay when you void, credit or look up an invoice, so those calls take different arguments. `bin/rails generate taiwan_payments:install --ezpay` adds the configuration for it.

[ezPay e-invoices](docs/ezpay-invoices.md) has the details. It lists every place where ezPay's manual and what integrators report differ, and ends with [two commands](docs/ezpay-invoices.md#help-verify-it) that settle most open questions if you have a test merchant.

## Errors in three languages

Everything the gem raises is a `TaiwanPayments::Error` carrying an English, a Chinese and a Japanese message. ECPay's own messages are Chinese, so common codes come with an English and a Japanese explanation.

<!-- runnable -->
```ruby
begin
  invoices.issue(invoice) # the order number was used above, so ECPay refuses
rescue TaiwanPayments::ApiError => error
  error.code       # => "5070357"
  error.message    # => "ECPay error 5070357: This order number (RelateNumber) already has an invoice."
  error.message_zh # => "ECPay 錯誤 5070357：B2C開立發票 自訂編號重覆，請重新設定"
  error.message_ja # => "ECPay エラー 5070357：この注文番号（RelateNumber）の発票はすでに発行されています。"
end
```

| Error | Meaning |
| --- | --- |
| `ValidationError` | Your input breaks a vendor rule. Raised before any network call. `error.field` names the argument. |
| `ApiError` | The vendor refused the request. `error.code` is the vendor's code. |
| `SignatureError` | A callback or response was not signed with your keys. Treat it as hostile. |
| `TransportError` | The network failed. `HttpError` and `RateLimitedError` are subclasses. |
| `ConfigurationError` | Missing or malformed credentials. |

Set `TaiwanPayments.locale = :zh_tw` or `:ja` to make `message` return that language.

## Testing your app

<!-- runnable -->
```ruby
require "taiwan_payments/testing"

# A callback your controller will accept as genuine:
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

# An encrypted API response to stub with WebMock or similar:
body = TaiwanPayments::Testing.ecpay_invoice_issued_body(invoices, invoice_no: "AB12345678")
```

```ruby
# In a request spec:
post webhooks_ecpay_payment_path, params: params
expect(response.body).to eq("1|OK")
```

See [Testing](docs/testing.md) for failed payments, ATM and convenience store codes, and asserting on what you sent.

## Command line

```sh
taiwan_payments glossary 載具            # what is a carrier, and which field is it?
taiwan_payments glossary RelateNumber
taiwan_payments tax-id 53538851          # check a company tax ID
taiwan_payments ecpay checkout --open    # open a test payment page in your browser
taiwan_payments ecpay query ORD1001      # ask ECPay about an order
taiwan_payments ecpay invoice            # issue a test invoice
taiwan_payments ecpay mac 'A=1&B=2'      # compute or verify a CheckMacValue
taiwan_payments ecpay decrypt 'BASE64'   # read an e-invoice payload
taiwan_payments newebpay checkout --open # open a NewebPay test payment page, with your own test keys
taiwan_payments newebpay decrypt 'HEX'   # read a NewebPay callback
taiwan_payments ezpay invoice            # issue an ezPay test invoice, with your own test keys
taiwan_payments ezpay decrypt 'HEX'      # read what was sent to ezPay
```

## Documentation

- [API guide](https://randomizor.github.io/taiwan_payments/): the vendors' APIs explained for any language, in English, 繁體中文 and 日本語
- [Glossary of terms](https://randomizor.github.io/taiwan_payments/glossary.html): payment and invoice vocabulary side by side in Chinese, English and Japanese
- [Taiwan payments 101](docs/taiwan-payments-101.md) ([繁體中文](docs/taiwan-payments-101.zh-TW.md), [日本語](docs/taiwan-payments-101.ja.md))
- [ECPay payments](docs/ecpay-payments.md)
- [ECPay e-invoices](docs/ecpay-invoices.md)
- [NewebPay payments](docs/newebpay-payments.md) (experimental)
- [ezPay e-invoices](docs/ezpay-invoices.md) (experimental)
- [Webhooks](docs/webhooks.md)
- [Rails](docs/rails.md)
- [Testing](docs/testing.md)
- [Sandbox setup](docs/sandbox-setup.md)
- Glossaries: [concepts](docs/glossary/concepts.md), [ECPay payment fields](docs/glossary/ecpay-payment.md), [ECPay e-invoice fields](docs/glossary/ecpay-invoice.md), [NewebPay payment fields](docs/glossary/newebpay-payment.md), [ezPay e-invoice fields](docs/glossary/ezpay-invoice.md). In Japanese: [用語](docs/glossary/concepts.ja.md), [ECPay 決済フィールド](docs/glossary/ecpay-payment.ja.md), [電子発票フィールド](docs/glossary/ecpay-invoice.ja.md), [NewebPay 決済フィールド](docs/glossary/newebpay-payment.ja.md), [ezPay 電子発票フィールド](docs/glossary/ezpay-invoice.ja.md)

## Development

```sh
bundle install
bundle exec rake                                          # specs and lint
TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox # also call ECPay's stage environment
```

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems as described in [SECURITY.md](SECURITY.md).

## Support

If this gem saved you time, you can [buy me a coffee](https://buymeacoffee.com/randomizor).

## License

MIT. See [LICENSE.txt](LICENSE.txt).

This project is not affiliated with ECPay, NewebPay or ezPay.
