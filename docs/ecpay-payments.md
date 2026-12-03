# ECPay payments

ECPay (綠界科技) calls this product 全方位金流, or AIO. You send the customer to a payment page hosted by ECPay, and ECPay calls your server with the result.

Every vendor field mentioned here is explained in the [ECPay payment glossary](glossary/ecpay-payment.md). If the flow is new to you, read [Taiwan payments 101](taiwan-payments-101.md) first.

## The client

```ruby
# ECPay's public test merchant. Nothing to sign up for.
payments = TaiwanPayments::ECPay::PaymentClient.sandbox

# Your own merchant.
payments = TaiwanPayments::ECPay::PaymentClient.new(
  merchant_id: "1234567",
  hash_key: ENV.fetch("ECPAY_HASH_KEY"),
  hash_iv: ENV.fetch("ECPAY_HASH_IV"),
  env: :production # or :sandbox. Required, so going live is always deliberate.
)
```

A client is immutable and safe to share between threads. Its `inspect` never shows the keys. Platform merchants (特約合作平台商) can pass `platform_id:`.

The payment product and the e-invoice product have **different** merchant IDs and keys. Payment keys will not work for invoices.

## Checkout

```ruby
form = payments.checkout(
  order_no: "ORD1001",
  amount: 1200,
  description: "Order 1001",
  items: ["Oolong tea x2", "Shipping"],
  return_url: "https://shop.example/webhooks/ecpay/payment"
)
```

`checkout` returns a `TaiwanPayments::HostedForm`. ECPay only accepts a checkout that is POSTed by the customer's browser, so the gem never sends it for you.

```ruby
form.action_url # where the form posts to
form.fields     # the signed fields, as a Hash of Strings
form.to_html    # a <form> that submits itself, with a <noscript> button
form.to_html(auto_submit: false, submit_text: "Pay now") # a visible button instead
form.to_html(nonce: csp_nonce) # for a strict Content-Security-Policy
```

In Rails, `<%= taiwan_payments_form(@form) %>` does this and adds the CSP nonce for you.

### Required arguments

| Argument | ECPay field | Rule |
| --- | --- | --- |
| `order_no:` | `MerchantTradeNo` | 1 to 20 letters and digits, unique per attempt. ECPay refuses a reused number even if the first attempt failed, so add a suffix when a customer retries. |
| `amount:` | `TotalAmount` | Whole TWD. A fractional amount raises instead of being rounded. |
| `description:` | `TradeDesc` | Shortened to 200 bytes. |
| `items:` | `ItemName` | An array of names. Joined with `#` and shortened to 400 bytes. |
| `return_url:` | `ReturnURL` | Your server-to-server webhook. Must be public. |

The two display fields are shortened before signing, on a character boundary, because ECPay otherwise cuts them after the signature has been computed and then rejects the signature.

### Choosing payment methods

```ruby
# order holds the required arguments shown above
payments.checkout(**order, payment_method: :credit)
payments.checkout(**order, payment_method: :all, ignore_methods: [:barcode, :web_atm])
```

| Symbol | ECPay name | What it is |
| --- | --- | --- |
| `:all` | `ALL` | The customer chooses on ECPay's page. Default. |
| `:credit` | `Credit` | Credit card |
| `:atm` | `ATM` | Bank transfer to a one-off virtual account |
| `:cvs` | `CVS` | Convenience store kiosk code |
| `:barcode` | `BARCODE` | Convenience store barcode |
| `:web_atm` | `WebATM` | Bank card through a card reader |
| `:apple_pay` | `ApplePay` | Apple Pay |
| `:twqr` | `TWQR` | TWQR mobile payments |
| `:bnpl` | `BNPL` | Buy now, pay later |
| `:weixin` | `WeiXin` | WeChat Pay |
| `:digital_payment` | `DigitalPayment` | Other digital wallets |

Which methods are available depends on your merchant contract. ECPay's own spelling (`"Credit"`) is accepted too.

### Optional arguments

| Argument | ECPay field | Notes |
| --- | --- | --- |
| `client_back_url:` | `ClientBackURL` | The "back to shop" link on ECPay's page. Carries no result. |
| `order_result_url:` | `OrderResultURL` | The customer's browser is POSTed here with the result. Must differ from `return_url`. See [Webhooks](webhooks.md). |
| `payment_info_url:` | `PaymentInfoURL` | Webhook for the ATM account or store code that was issued. |
| `client_redirect_url:` | `ClientRedirectURL` | The browser is POSTed here with the ATM account or store code. |
| `language:` | `Language` | `:en`, `:ja`, `:ko` or `:zh_cn`. Traditional Chinese when omitted. |
| `custom_fields:` | `CustomField1` to `4` | Up to four strings of 50 characters, echoed back in callbacks. |
| `installments:` | `CreditInstallment` | Terms to offer, such as `[3, 6, 12]`. |
| `redeem:` | `Redeem` | `true` lets the customer use card reward points. |
| `union_pay:` | `UnionPay` | `0` customer chooses, `1` UnionPay only, `2` hide UnionPay. |
| `atm_expire_days:` | `ExpireDate` | Days allowed to pay an ATM transfer, 1 to 60. |
| `store_expire:` | `StoreExpireDate` | Minutes for `:cvs`, days for `:barcode`. |
| `store_descriptions:` | `Desc_1` to `4` | Up to four lines of 20 characters printed at the kiosk. |
| `sub_method:` | `ChooseSubPayment` | A vendor code that narrows the method, such as one bank. |
| `extra_paid_info:` | `NeedExtraPaidInfo` | `true` adds card digits, bank codes and similar to the callback. |
| `store_id:`, `remark:`, `item_url:` | `StoreID`, `Remark`, `ItemURL` | Passed through. |
| `trade_date:` | `MerchantTradeDate` | Defaults to now. Sent in Taiwan time. |
| `extra:` | any | A Hash of raw ECPay fields for anything not modelled, such as periodic billing. |

Invalid input raises `TaiwanPayments::ValidationError` before anything is signed. The message names both the argument and the ECPay field.

## Callbacks

```ruby
notification = payments.notification(request.request_parameters)
```

`notification` verifies `CheckMacValue` and raises `TaiwanPayments::SignatureError` when it does not match. You cannot get a notification object from unverified data.

| Reader | ECPay field | |
| --- | --- | --- |
| `status` | `RtnCode`, `SimulatePaid` | `:paid`, `:awaiting_payment`, `:simulated` or `:failed` |
| `paid?` | | Real, completed payment. Never true for a simulated one. |
| `awaiting_payment?` | `RtnCode` 2 or 10100073 | A payment code was issued. A paid callback follows later. |
| `simulated?` | `SimulatePaid` | Sent by the back office "simulate payment" button. No money moved. |
| `failed?` | | Anything else. `status_code` and `message` say why. |
| `order_no` | `MerchantTradeNo` | Your order number |
| `trade_no` | `TradeNo` | ECPay's number. Store it. Card refunds need it. |
| `amount` | `TradeAmt` | Integer TWD. Compare it with your order. |
| `payment_method` | `PaymentType` | `:credit`, `:atm` and so on. `payment_type` is ECPay's detailed string. |
| `paid_at`, `ordered_at` | `PaymentDate`, `TradeDate` | `Time` in Taiwan time, or `nil` |
| `fee` | `PaymentTypeChargeFee` | ECPay's fee in TWD |
| `custom_fields` | `CustomField1` to `4` | Array of four strings |
| `payment_instructions` | `BankCode`, `vAccount`, `PaymentNo`, `Barcode1` to `3`, `ExpireDate` | Present when `awaiting_payment?` |
| `raw`, `[]` | | Every field exactly as ECPay sent it |
| `ack` | | `"1|OK"`, the body ECPay expects back |

For payments that are not instant, show the customer how to pay:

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

[Webhooks](webhooks.md) explains which URL receives what, and how to respond.

## Querying an order

```ruby
trade = payments.query(order_no: "ORD1001")
```

Returns `nil` when ECPay has no such order, which is normal if the customer never reached the payment page. Otherwise it returns a `TradeInfo` with `status` (`:paid`, `:unpaid` or `:failed`), `paid?`, `amount`, `trade_no`, `payment_method`, `paid_at`, `fee`, `custom_fields` and `raw`.

Use it to reconcile orders whose callback never arrived. Do not poll in a tight loop: ECPay answers HTTP 403 to a merchant that calls too often and keeps refusing for a while. That surfaces as `TaiwanPayments::RateLimitedError`.

The response signature is verified. A response that fails raises `SignatureError`.

## Card capture and refund

```ruby
payments.refund(order_no: "ORD1001", trade_no: notification.trade_no, amount: 500)

# The other three take the same arguments.
payments.capture(order_no: "ORD1001", trade_no: trade_no, amount: 1200) # 關帳: settle an authorised payment
payments.cancel_capture(order_no: "ORD1001", trade_no: trade_no, amount: 1200) # 取消關帳: undo a capture before settlement
payments.void_authorization(order_no: "ORD1001", trade_no: trade_no, amount: 1200) # 放棄: release an authorisation
```

These apply to credit card payments only. Each returns a `CreditActionResult` or raises `ApiError`. Most merchants are set up to capture automatically and only ever need `refund`. Instalment and reward-point payments can only be refunded in full.

**Read this before relying on them.** This is the one part of the gem that has not been run end to end. A successful capture or refund needs a completed card payment, which cannot be made from a script. The request format follows ECPay's documentation and the error handling was verified against real stage responses. Try a refund on a small real payment before you depend on it.

Refunds for ATM and convenience store payments are not available through this API. You arrange those with the customer directly.

## Things that go wrong

| Symptom | Cause |
| --- | --- |
| `ApiError 10200073` or ECPay's page says CheckMacValue Error | Wrong keys, or keys from the e-invoice product |
| ECPay's page says the order number is duplicated | `order_no` was used before, even by a failed attempt |
| The callback never arrives | `return_url` is not public, or your endpoint did not answer `1|OK` to an earlier attempt |
| Orders marked paid that were never paid | Code trusted `RtnCode` and ignored `SimulatePaid`. Use `paid?`. |
| `RateLimitedError` | Too many `query` calls |

Debug a signature from the terminal with `taiwan_payments ecpay mac`.
