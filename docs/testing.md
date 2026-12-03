# Testing your integration

`taiwan_payments/testing` builds vendor payloads that are signed and encrypted exactly as the vendor would, with the keys of the client you pass in. Your specs can exercise real verification code with no network and no sandbox account.

```ruby
# spec/rails_helper.rb or test/test_helper.rb
require "taiwan_payments/testing"
```

It is not loaded by `require "taiwan_payments"`, so it never ships in your production code path.

## Payment callbacks

```ruby
client = TaiwanPayments.ecpay_payments # or PaymentClient.sandbox

# Paid
params = TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200)

# Failed
TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200, paid: false)

# The back office "simulate payment" button
TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200, simulated: true)

# Any raw ECPay field can be set. The payload is signed after your changes.
TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: "ORD1001", amount: 1200,
  PaymentType: "WebATM_TAISHIN", CustomField1: "user-42")
```

Each returns a Hash of Strings, ready to post:

```ruby
RSpec.describe "ECPay webhook", type: :request do
  let(:client) { TaiwanPayments.ecpay_payments }
  let(:order) { create(:order, number: "ORD1001", total: 1200) }

  it "marks the order paid" do
    post webhooks_ecpay_payment_path,
      params: TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: order.number, amount: 1200)

    expect(response.body).to eq("1|OK")
    expect(order.reload).to be_paid
  end

  it "ignores a simulated payment" do
    post webhooks_ecpay_payment_path,
      params: TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: order.number, amount: 1200, simulated: true)

    expect(order.reload).not_to be_paid
  end

  it "rejects a forged callback" do
    forged = TaiwanPayments::Testing.ecpay_payment_notification(client, order_no: order.number, amount: 1200)

    post webhooks_ecpay_payment_path, params: forged.merge("TradeAmt" => "1")

    expect(response).to have_http_status(:bad_request)
  end
end
```

## Payment codes

For ATM, convenience store code and barcode payments, the first callback says a code was issued:

```ruby
params = TaiwanPayments::Testing.ecpay_payment_code_notification(client, order_no: "ORD1001", amount: 1200, payment_method: :atm)

notification = client.notification(params)
notification.awaiting_payment?                    # => true
notification.payment_instructions.virtual_account # => "5219111811417485"
```

`payment_method:` is `:atm`, `:cvs` or `:barcode`. `expires_at:` sets the deadline.

## Order queries

`query` makes an HTTP call, so stub it with the body ECPay would return:

```ruby
stub_request(:post, "https://payment-stage.ecpay.com.tw/Cashier/QueryTradeInfo/V5")
  .to_return(body: TaiwanPayments::Testing.ecpay_trade_query_body(client, order_no: "ORD1001", amount: 1200, status: :paid))
```

`status:` is `:paid`, `:unpaid` or `:failed`. The example uses WebMock. Any HTTP stubbing library works.

## E-invoice calls

E-invoice responses are encrypted. These helpers encrypt with the invoice client's keys:

```ruby
invoices = TaiwanPayments.ecpay_invoices # or InvoiceClient.sandbox
issue_url = "https://einvoice-stage.ecpay.com.tw/B2CInvoice/Issue"

# A successful issue
stub_request(:post, issue_url)
  .to_return(body: TaiwanPayments::Testing.ecpay_invoice_issued_body(invoices, invoice_no: "AB12345678"))

# A refusal, raised by the client as ApiError
stub_request(:post, issue_url)
  .to_return(body: TaiwanPayments::Testing.ecpay_invoice_error_body(invoices, code: 5070357, message: "自訂編號重覆"))

# Any other response, from its decrypted fields
stub_request(:post, "https://einvoice-stage.ecpay.com.tw/B2CInvoice/Invalid")
  .to_return(body: TaiwanPayments::Testing.ecpay_invoice_body(invoices, "RtnCode" => 1, "InvoiceNo" => "AB12345678"))
```

To assert on what your code sent, decrypt the request:

```ruby
expect(a_request(:post, issue_url).with { |request|
  sent = TaiwanPayments::Testing.ecpay_invoice_request(invoices, request.body)
  sent["SalesAmount"] == 1200 && sent["CarrierType"] == "3"
}).to have_been_made
```

The endpoint names and the fields of each response are listed in the [ECPay e-invoice glossary](glossary/ecpay-invoice.md).

## NewebPay

NewebPay support is experimental, and these builders are the main way to exercise it: NewebPay has no public test merchant, so most suites will never touch its sandbox. Where NewebPay's manual and recorded callbacks disagree, the builders follow the recordings.

```ruby
client = TaiwanPayments.newebpay_payments

# Paid, as NewebPay posts it to notify_url: an envelope around an encrypted TradeInfo
params = TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200)

# Failed
TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200, paid: false)

# Another method, and any raw NewebPay field. The payload is encrypted and signed after your changes.
TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: "ORD1001", amount: 1200,
  payment_type: "WEBATM", PayBankCode: "008")

# A payment code that was issued: :atm, :cvs or :barcode
TaiwanPayments::Testing.newebpay_payment_code_notification(client, order_no: "ORD1001", amount: 1200, payment_method: :atm)
```

```ruby
RSpec.describe "NewebPay webhook", type: :request do
  let(:client) { TaiwanPayments.newebpay_payments }
  let(:order) { create(:order, number: "ORD1001", total: 1200) }

  it "marks the order paid" do
    post webhooks_newebpay_payment_path,
      params: TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: order.number, amount: 1200)

    expect(response).to have_http_status(:ok)
    expect(order.reload).to be_paid
  end

  it "does not mark an order paid when only a payment code was issued" do
    post webhooks_newebpay_payment_path,
      params: TaiwanPayments::Testing.newebpay_payment_code_notification(client, order_no: order.number, amount: 1200)

    expect(order.reload).not_to be_paid
  end

  it "rejects a forged notification" do
    forged = TaiwanPayments::Testing.newebpay_payment_notification(client, order_no: order.number, amount: 1200)

    post webhooks_newebpay_payment_path, params: forged.merge("TradeSha" => "0" * 64)

    expect(response).to have_http_status(:bad_request)
  end
end
```

The API calls are stubbed with the body NewebPay would return:

```ruby
host = "https://ccore.newebpay.com"

# query. status: is :paid, :unpaid, :failed, :cancelled or :refunded
stub_request(:post, "#{host}/API/QueryTradeInfo")
  .to_return(body: TaiwanPayments::Testing.newebpay_trade_query_body(client, order_no: "ORD1001", amount: 1200, status: :paid))

# capture, refund, cancel_capture and cancel_refund
stub_request(:post, "#{host}/API/CreditCard/Close")
  .to_return(body: TaiwanPayments::Testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 500))

# void_authorization, here queued for the bank's next batch
stub_request(:post, "#{host}/API/CreditCard/Cancel")
  .to_return(body: TaiwanPayments::Testing.newebpay_credit_action_body(client, order_no: "ORD1001", amount: 1200, status: "TRA20001"))

# refund_wallet
stub_request(:post, "#{host}/API/EWallet/refund")
  .to_return(body: TaiwanPayments::Testing.newebpay_wallet_refund_body(client, order_no: "ORD1001", amount: 300))

# A refusal from any of them, raised by the client as ApiError
stub_request(:post, "#{host}/API/CreditCard/Close")
  .to_return(body: TaiwanPayments::Testing.newebpay_error_body(code: "TRA10035"))
```

Requests to the capture and refund APIs are encrypted. To assert on what your code sent, decrypt the request:

```ruby
expect(a_request(:post, "#{host}/API/CreditCard/Close").with { |request|
  sent = TaiwanPayments::Testing.newebpay_request(client, request.body)
  sent["Amt"] == "500" && sent["CloseType"] == "2"
}).to have_been_made
```

The fields of each payload are listed in the [NewebPay payment glossary](glossary/newebpay-payment.md).

## ezPay

ezPay support is experimental too, and for the same reason these builders matter: ezPay has no public test merchant. An answer about an invoice carries the `CheckCode` the client verifies, signed with the keys of the client you pass in.

```ruby
invoices = TaiwanPayments.ezpay_invoices
host = "https://cinv.ezpay.com.tw"

# A successful issue or trigger
stub_request(:post, "#{host}/Api/invoice_issue")
  .to_return(body: TaiwanPayments::Testing.ezpay_invoice_issued_body(invoices, order_no: "ORD1001", amount: 1200, invoice_no: "AB12345678"))

# A refusal, raised by the client as ApiError
stub_request(:post, "#{host}/Api/invoice_issue")
  .to_return(body: TaiwanPayments::Testing.ezpay_invoice_error_body(code: "LIB10003", message: "商店自訂編號重覆"))

# Any other response, from the fields of its Result
stub_request(:post, "#{host}/Api/allowance_issue")
  .to_return(body: TaiwanPayments::Testing.ezpay_invoice_body(invoices, "AllowanceNo" => "A261203000001", "RemainAmt" => 950))

# A mobile barcode or donation code check, encrypted and signed
stub_request(:post, "#{host}/Api_inv_application/checkBarCode")
  .to_return(body: TaiwanPayments::Testing.ezpay_check_body(invoices, "/ABC+123", exists: true))
```

`find` reads many fields, so build its answer from the ones your code uses:

```ruby
stub_request(:post, "#{host}/Api/invoice_search")
  .to_return(body: TaiwanPayments::Testing.ezpay_invoice_body(invoices,
    "MerchantOrderNo" => "ORD1001", "InvoiceNumber" => "AB12345678", "RandomNum" => "1234", "InvoiceTransNo" => "26120317493000001",
    "TotalAmt" => "1200", "CreateTime" => "2026-12-03 17:49:30", "InvoiceStatus" => "1", "UploadStatus" => "1"))
```

To assert on what your code sent, decrypt the request:

```ruby
expect(a_request(:post, "#{host}/Api/invoice_issue").with { |request|
  sent = TaiwanPayments::Testing.ezpay_invoice_request(invoices, request.body)
  sent["TotalAmt"] == "1200" && sent["CarrierType"] == "0"
}).to have_been_made
```

Every value ezPay receives is text, so compare with strings. The fields of each request and response are listed in the [ezPay e-invoice glossary](glossary/ezpay-invoice.md).

## Resetting configuration

If a test changes the global configuration, put it back:

```ruby
after { TaiwanPayments.reset_configuration! }
```

## Testing against ECPay itself

The public test merchants work from anywhere, so an occasional end-to-end check costs nothing:

```ruby
invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox
invoice = TaiwanPayments::Invoice.new(order_no: "T#{Time.now.to_i}", buyer: {email: "test@example.com"},
  items: [{name: "Test", unit_price: 100}])
result = invoices.issue(invoice)
invoices.void(invoice_no: result.invoice_no, issued_on: result.issued_at, reason: "test")
```

The stage environment is shared by every developer in Taiwan, so do not send real customer data to it, and keep such tests out of the suite you run on every commit.
