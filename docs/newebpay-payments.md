# NewebPay payments

> **NewebPay support is experimental.** Built from the official spec and tested offline, but not yet verified against NewebPay's sandbox. If you have test credentials, we'd love your help: see [Help verify it](#help-verify-it).

NewebPay (藍新金流) calls this product 幕前支付, or MPG. You send the customer to a payment page hosted by NewebPay, and NewebPay calls your server with the result.

Every vendor field mentioned here is explained in the [NewebPay payment glossary](glossary/newebpay-payment.md). If the flow is new to you, read [Taiwan payments 101](taiwan-payments-101.md) first.

## What "experimental" means here

The client follows NewebPay's manual `NDNF-1.2.6`, the current one. Its encryption and signatures reproduce the sample values printed in that manual byte for byte: a checkout's `TradeInfo` and `TradeSha`, a callback's `TradeSha` and plaintext, and a query result's `CheckCode`. Where the manual and what integrators have recorded from NewebPay disagree, the gem follows the recordings. [Where the manual and NewebPay differ](#where-the-manual-and-newebpay-differ) lists each case.

What it has not done yet is talk to NewebPay. NewebPay has no shared test merchant, so every call in the specs is answered by a stub. Until that changes, treat method names and return values as stable, and expect small fixes to how responses are read.

## The client

```ruby
payments = TaiwanPayments::NewebPay::PaymentClient.new(
  merchant_id: "MS12345678",
  hash_key: ENV.fetch("NEWEBPAY_HASH_KEY"), # 32 characters
  hash_iv: ENV.fetch("NEWEBPAY_HASH_IV"),   # 16 characters
  env: :sandbox # or :production. Required, so going live is always deliberate.
)
```

There is no `.sandbox` shortcut, because NewebPay publishes no test merchant. [Sandbox setup](sandbox-setup.md#newebpay-register-a-test-merchant) explains how to register one. Test keys work only against the test environment and production keys only against production.

A client is immutable and safe to share between threads. Its `inspect` never shows the keys. Keys of the wrong length raise `ConfigurationError` when the client is built, which catches ECPay keys pasted into the wrong place.

## Checkout

```ruby
form = payments.checkout(
  order_no: "ORD1001",
  amount: 1200,
  description: "Order 1001",
  notify_url: "https://shop.example/webhooks/newebpay/payment"
)
```

`checkout` returns a `TaiwanPayments::HostedForm`. NewebPay only accepts a checkout that is POSTed by the customer's browser, and refuses one sent from a server or shown in an iframe (`MPG02005`), so the gem never sends it for you.

```ruby
form.action_url # where the form posts to
form.fields     # MerchantID, TradeInfo, TradeSha and Version
form.to_html    # a <form> that submits itself, with a <noscript> button
```

In Rails, `<%= taiwan_payments_form(@form) %>` renders it and adds the CSP nonce for you.

Everything you pass travels inside `TradeInfo`, encrypted. The gem sends `Version` 2.3, which the manual requires although its own sample code still says 2.0.

### Required arguments

| Argument | NewebPay field | Rule |
| --- | --- | --- |
| `order_no:` | `MerchantOrderNo` | 1 to 30 letters, digits and underscores, unique per attempt. NewebPay refuses a reused number with `MPG03008`, even when the first attempt was never paid, so add a suffix when a customer retries. |
| `amount:` | `Amt` | Whole TWD. A fractional amount raises instead of being rounded. |
| `description:` | `ItemDesc` | Shown on the payment page. Line breaks are removed and it is shortened to 50 characters. |

None of the URLs is required by the gem, because a merchant can set defaults in NewebPay's back office. In practice, pass `notify_url:`.

### Choosing payment methods

```ruby
# order holds the required arguments shown above
payments.checkout(**order, payment_methods: [:credit, :atm, :cvs])
```

With no `payment_methods:` the page offers whatever is switched on for the merchant in NewebPay's back office.

| Symbol | NewebPay switch | What it is |
| --- | --- | --- |
| `:credit` | `CREDIT` | Credit card, paid at once |
| `:apple_pay` | `APPLEPAY` | Apple Pay |
| `:google_pay` | `ANDROIDPAY` | Google Pay. NewebPay kept the old name. |
| `:samsung_pay` | `SAMSUNGPAY` | Samsung Pay |
| `:union_pay` | `UNIONPAY` | UnionPay cards |
| `:amex` | `CREDITAE` | American Express |
| `:line_pay` | `LINEPAY` | LINE Pay |
| `:web_atm` | `WEBATM` | Bank card through a card reader |
| `:atm` | `VACC` | Bank transfer to a one-off virtual account |
| `:cvs` | `CVS` | Convenience store kiosk code |
| `:barcode` | `BARCODE` | Convenience store barcode |
| `:esun_wallet` | `ESUNWALLET` | E.SUN Wallet |
| `:taiwan_pay` | `TAIWANPAY` | Taiwan Pay |
| `:twqr` | `TWQR` | TWQR mobile payments |
| `:bitopro` | `BITOPRO` | BitoPro |
| `:alipay` | `EZPALIPAY` | Alipay through ezPay |
| `:wechat_pay` | `EZPWECHAT` | WeChat Pay through ezPay |

NewebPay's own spelling (`"VACC"`) is accepted too. A method the merchant has not been approved for is refused on NewebPay's page with `MPG02003`.

Store pickup (`CVSCOM`) and the buy-now-pay-later services (`AFTEE`, `OPPAY`) take more than an on/off switch. Pass their fields through `extra:`. Their callbacks are read like any other.

### Optional arguments

| Argument | NewebPay field | Notes |
| --- | --- | --- |
| `notify_url:` | `NotifyURL` | Your server-to-server webhook. See [Callbacks](#callbacks). |
| `return_url:` | `ReturnURL` | The customer's browser is POSTed here with the result. Must differ from `notify_url`. |
| `customer_url:` | `CustomerURL` | The browser is POSTed here with the ATM account or store code. Without it NewebPay shows the code on its own page. |
| `client_back_url:` | `ClientBackURL` | The "back to shop" link. Carries no result. |
| `installments:` | `InstFlag` | Terms to offer, such as `[3, 6, 12]`, or `:all`. NewebPay offers 3, 6, 8, 12, 18, 24 and 30. |
| `redeem:` | `CreditRed` | `true` lets the customer use card reward points. |
| `three_d_secure:` | `P3D` | `true` requires 3-D Secure. |
| `email:` | `Email` | Where NewebPay sends its payment notice. |
| `email_editable:` | `EmailModify` | `false` stops the customer changing it on the page. |
| `language:` | `LangType` | `:en`, `:ja` or `:zh_tw`. Traditional Chinese when omitted. |
| `expires_on:` | `ExpireDate` | Last day to pay an ATM, store code or barcode order. A `Date`, `Time` or `"2026-12-10"`. |
| `trade_limit:` | `TradeLimit` | Seconds the customer has to finish paying, 60 to 900. |
| `comment:` | `OrderComment` | A note shown on the payment page, up to 300 characters. |
| `timestamp:` | `TimeStamp` | Defaults to now. NewebPay rejects one more than 120 seconds off. |
| `extra:` | any | A Hash of raw NewebPay fields for anything not modelled. A `nil` value is left out. `EncryptType` 1 is refused: see [Not covered](#not-covered). |

Invalid input raises `TaiwanPayments::ValidationError` before anything is encrypted. The message names both the argument and the NewebPay field.

## Callbacks

NewebPay POSTs the same kind of payload to three places:

| Argument | NewebPay field | Who calls it | What for |
| --- | --- | --- | --- |
| `notify_url:` | `NotifyURL` | NewebPay's server | The payment result. **This is the one that matters.** |
| `return_url:` | `ReturnURL` | The customer's browser | The result again, to show a "thank you" page |
| `customer_url:` | `CustomerURL` | The customer's browser | The ATM account, store code or barcode that was issued |

```ruby
notification = payments.notification(request.request_parameters)
```

`notification` verifies `TradeSha`, decrypts `TradeInfo` and raises `TaiwanPayments::SignatureError` or `DecryptionError` when either fails. You cannot get a notification object from unverified data. The `Status` beside `TradeInfo` is not signed, so the gem ignores it and reads the one inside.

| Reader | NewebPay field | |
| --- | --- | --- |
| `status` | `Status`, `PayTime`, `TradeStatus` | `:paid`, `:awaiting_payment` or `:failed` |
| `paid?` | | Money has moved. See below. |
| `awaiting_payment?` | | A payment code was issued, a store pickup order was placed, or a buy-now-pay-later payment is under review |
| `failed?` | | Anything else. `status_code` and `message` say why. |
| `order_no` | `MerchantOrderNo` | Your order number |
| `trade_no` | `TradeNo` | NewebPay's number. Store it: refunds can use it. |
| `amount` | `Amt` | Integer TWD. Compare it with your order. |
| `payment_method` | `PaymentType`, `PaymentMethod` | `:credit`, `:atm`, `:apple_pay` and so on. `payment_type` is NewebPay's string. |
| `paid_at` | `PayTime` | `Time` in Taiwan time, or `nil` |
| `payment_instructions` | `BankCode`, `CodeNo`, `Barcode_1` to `3`, `ExpireDate`, `ExpireTime` | Present when a payment code was issued |
| `store_pickup?` | `PaymentType` | A store pickup order (超商取貨) |
| `raw`, `[]` | | Every field exactly as NewebPay sent it |
| `ack` | | `"OK"`. NewebPay only looks at the HTTP status. |

### What counts as paid

`Status` is `SUCCESS` for a completed payment, and also for a payment code that was issued and for a buy-now-pay-later payment still under review. Code that marks an order paid on `SUCCESS` alone ships goods nobody paid for. `paid?` is true only when:

- `Status` is `SUCCESS`, and
- `PayTime` is present, and
- `TradeStatus`, which only buy-now-pay-later payments carry, is 1.

NewebPay's own WooCommerce plugin applies the same test.

### Payments that are not instant

For ATM, convenience store code and barcode payments, the first callback says a code was issued:

```ruby
if notification.awaiting_payment?
  instructions = notification.payment_instructions
  instructions.payment_method  # :atm, :cvs or :barcode
  instructions.bank_code       # ATM
  instructions.virtual_account # ATM
  instructions.payment_no      # convenience store code
  instructions.barcodes        # three barcode segments
  instructions.expires_at      # deadline
end
```

It goes to the customer's browser at `customer_url`. If you set `customer_url`, NewebPay no longer shows the code itself, so your page has to. When the customer pays, a paid notification arrives at `notify_url`.

A payment code callback sits in the customer's browser and can be sent again, so never let one move an order that is already paid back to waiting.

### Answering NewebPay

Answer `notify_url` with HTTP 200. The body does not matter. NewebPay retries a notification that got anything else, a redirect included, three times within seconds, sends the merchant an email, and then gives up for good. There is no long tail of retries as with ECPay, so:

- answer 200 for orders you have already processed,
- make sure the route does not redirect (a missing trailing slash or an HTTP to HTTPS hop uses up every retry), and
- reconcile with [`query`](#querying-an-order) for orders that stay unpaid.

`return_url` and `customer_url` arrive as cross-site POSTs from the customer's browser, so the session cookie is not sent with them and the customer looks logged out for that one request. Find the order from the verified payload, not from the session, and redirect to a normal page. [Webhooks](webhooks.md) shows the pattern.

## Querying an order

```ruby
trade = payments.query(order_no: "ORD1001", amount: 1200)
```

NewebPay signs a query with the order's amount, so `amount:` is required. The answer's `CheckCode` is verified, and a response that fails raises `SignatureError`.

It returns `nil` when NewebPay has no such order, which is normal if the customer never reached the payment page. Otherwise it returns a `Trade`:

| Reader | NewebPay field | |
| --- | --- | --- |
| `status` | `TradeStatus` | `:unpaid`, `:paid`, `:failed`, `:cancelled` or `:refunded` |
| `paid?`, `unpaid?`, `failed?`, `cancelled?`, `refunded?` | | |
| `order_no`, `trade_no`, `amount` | `MerchantOrderNo`, `TradeNo`, `Amt` | |
| `payment_method` | `PaymentType`, `PaymentMethod` | |
| `paid_at`, `ordered_at` | `PayTime`, `CreateTime` | `Time` in Taiwan time, or `nil` |
| `capture_status` | `CloseStatus` | Cards only: `:none`, `:pending`, `:processing`, `:completed` or `:failed` |
| `refund_status` | `BackStatus` | Cards only, the same five values |
| `refundable_amount` | `BackBalance` | Cards only: TWD that can still be refunded |
| `raw`, `[]` | | Every field exactly as NewebPay sent it |

**Do not poll for orders NewebPay may never have seen.** After too many queries for unknown order numbers within an hour, NewebPay locks the merchant out of this API for four hours (`TRA10071`). Query orders whose customer was sent to the payment page, and space the calls out.

## Card capture and refund

```ruby
payments.refund(order_no: "ORD1001", amount: 500)

# The others take the same arguments.
payments.capture(order_no: "ORD1001", amount: 1200)            # 請款: settle an authorised payment
payments.cancel_capture(order_no: "ORD1001", amount: 1200)     # 取消請款: withdraw a capture the bank has not processed
payments.cancel_refund(order_no: "ORD1001", amount: 500)       # 取消退款: withdraw a refund the bank has not processed
payments.void_authorization(order_no: "ORD1001", amount: 1200) # 取消授權: release an authorisation
```

These apply to credit card payments only. Each returns a `CreditActionResult` or raises `ApiError`. Most merchants capture automatically and only ever need `refund`. Instalment and reward-point payments can only be refunded in full.

Pass `trade_no:` to look the order up by NewebPay's own number instead of yours:

```ruby
payments.refund(order_no: "ORD1001", amount: 500, trade_no: notification.trade_no)
```

NewebPay's WooCommerce plugin switched to this "to raise the success rate", so prefer it when you have stored the number.

`void_authorization` can come back with `pending?` true. That is NewebPay's `TRA20001`: the bank will process the cancellation in its next batch. It is not an error.

NewebPay limits how many captures and refunds a merchant may send in an hour. Past the limit it locks both for an hour (`TRA10702`), so do not retry a refused refund in a loop.

## E-wallet refunds

```ruby
result = payments.refund_wallet(order_no: "ORD1001", amount: 300, payment_method: :line_pay)
result.refunded_at # => Time, when NewebPay reports one
```

`payment_method:` is `:esun_wallet`, `:line_pay`, `:taiwan_pay`, `:twqr`, `:alipay` or `:wechat_pay`. The refund starts at once and cannot be cancelled.

Once NewebPay has accepted the refund, this method does not raise. If the details in the answer cannot be verified or decrypted, the result carries the order number and amount you passed and `nil` for the rest. An exception at that point would look like a failed refund and invite a second one.

Refunds for ATM and convenience store payments are not available through the API. You arrange those with the customer directly.

## Where the manual and NewebPay differ

These come from NewebPay's own WooCommerce plugin and from callbacks and incident reports that other integrations have published. Each is handled in the gem and covered by a spec. None has been confirmed by us against the sandbox yet.

| Topic | The manual says | What happens | What the gem does |
| --- | --- | --- | --- |
| Padding | AES-256-CBC with PKCS7 | NewebPay pads to a 32-byte block, as its own plugins do. About half of real callbacks end in 17 to 32 padding bytes, which a standard decrypt rejects. | Removes the padding itself and accepts 1 to 32 bytes |
| Paid | Lists `PayTime` among the fields of a paid result | `Status=SUCCESS` also arrives for an issued payment code, with no `PayTime` | `paid?` needs `PayTime` |
| `Status` | `SUCCESS` or an error code | NewebPay's plugin also handles `CUSTOM` for an issued payment code | Reads `CUSTOM` and `GETTING` as awaiting payment |
| `ExpireTime` | `235959` | `23:59:59` | Reads both |
| Unpaid `PayTime` in a query | Not mentioned | `0000-00-00 00:00:00`, not an empty value | Reads it as no time, and judges a query by `TradeStatus` |
| `PayTime` format in a query | Written without a space between date and time | The manual's own sample has the space | Reads both |
| Card callbacks | No `Exp` in the field table | `Exp` (card expiry) is sent | Available as `raw["Exp"]` |
| Wallet names | `EZPALIPAY` in one section, `EZALIPAY` in another | Either | Reads both spellings |
| Version | Requires 2.3 (`MPG02010`), samples send 2.0 | 2.0 still seems to be accepted | Sends 2.3 |
| HTTP clients | Nothing | NewebPay's network edge answers 403 to the default names of several HTTP libraries | Sends its own name, lets you change it, and explains a 403 |
| E-wallet refund samples | Prints keys beside the sample | The sample was made with another merchant's keys and does not reproduce | Tested by round trip only |
| AES-GCM (`EncryptType=1`) | An option, with no format given | No public implementation | Refuses it at checkout, and refuses such callbacks, with an explanation |

If NewebPay answers `403` with an HTML page, the request never reached the API. Try another client name:

```ruby
http = TaiwanPayments::HttpClient.new(user_agent: "ExampleShop/1.0")
payments = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS12345678", hash_key: key, hash_iv: iv, env: :production, http: http)
```

## Not covered

- Periodic payments (定期定額) and stored-card tokens
- The embedded card form and NewebPay's other non-hosted APIs
- AES-GCM (`EncryptType=1`). The manual gives no format for it, and none of the NewebPay libraries we read implements it. `checkout` raises `ValidationError` when `extra:` asks for it, and `notification` raises `DecryptionError` for a callback that uses it.
- Shipping labels for store pickup
- E-invoices. NewebPay's sister company ezPay issues those: see [ezPay e-invoices](ezpay-invoices.md), which is experimental too.

## Things that go wrong

| Symptom | Cause |
| --- | --- |
| NewebPay's page says `MPG03009`, or every callback raises `SignatureError` | Wrong keys, or test keys used against production |
| `MPG03008` | `order_no` was used before, even by an attempt that was never paid |
| `MPG02005` | The checkout was posted from a server or shown in an iframe. Render the form in the customer's browser. |
| `MPG02003` | The payment method is not switched on for the merchant. Some need NewebPay's approval, in the test environment too. |
| `MPG01027` | First Bank (一銀) is under maintenance, which integrators report happens nightly. Try again later. |
| The notification never arrives | `notify_url` is not public, redirects, or answered something other than 200 three times |
| Orders marked paid that were never paid | Code trusted `Status`. Use `paid?`. |
| The customer is logged out on the return page | It is a cross-site POST. Read the order from the payload and redirect. |
| `HttpError` with status 403 | NewebPay's edge refused the HTTP client's name. Pass `http:` with another `user_agent:`. |
| `ApiError TRA10071` | Too many queries for unknown orders. Locked for four hours. |

Debug from the terminal with your test keys in `NEWEBPAY_MERCHANT_ID`, `NEWEBPAY_HASH_KEY` and `NEWEBPAY_HASH_IV`:

```sh
taiwan_payments newebpay decrypt "TradeInfo=...&TradeSha=..."  # read a callback copied from a log
taiwan_payments newebpay sha "TradeInfo=...&TradeSha=..."      # check its TradeSha
```

## Help verify it

If you have a NewebPay test merchant, ten minutes of your time settles most of what is open:

```sh
export NEWEBPAY_MERCHANT_ID=MS...
export NEWEBPAY_HASH_KEY=...
export NEWEBPAY_HASH_IV=...

taiwan_payments newebpay checkout --open --notify-url https://YOUR-TUNNEL.example/webhooks/newebpay/payment
taiwan_payments newebpay query ORDER_NO --amount 100
```

Pay with the test card the command prints. Then [open an issue](https://github.com/randomizor/taiwan_payments/issues) saying what worked and what did not: whether the payment page accepted the form, whether the query returned the trade, and what the notification looked like once decrypted. Leave your keys out, and replace card digits and email addresses.
