# ECPay e-invoices

ECPay issues uniform invoices (統一發票) on your behalf and reports them to the Ministry of Finance. This gem uses ECPay's B2C e-invoice API, which covers both consumer invoices and invoices that carry a buyer's company tax ID. That is everything an online shop issues.

Every vendor field mentioned here is explained in the [ECPay e-invoice glossary](glossary/ecpay-invoice.md). For carriers, donation codes and tax IDs, read [Taiwan payments 101](taiwan-payments-101.md).

## The client

```ruby
# ECPay's public test merchant. Nothing to sign up for.
invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox

# Your own merchant.
invoices = TaiwanPayments::ECPay::InvoiceClient.new(
  merchant_id: "1234567",
  hash_key: ENV.fetch("ECPAY_INVOICE_HASH_KEY"),
  hash_iv: ENV.fetch("ECPAY_INVOICE_HASH_IV"),
  env: :production
)
```

The e-invoice product has its own merchant ID and keys. They are **not** the ones from the payment product, and each must be exactly 16 characters.

## Describing an invoice

`TaiwanPayments::Invoice` is independent of ECPay, so the same object works with the [ezPay client](ezpay-invoices.md) too.

```ruby
invoice = TaiwanPayments::Invoice.new(
  order_no: "ORD1001",
  buyer: {email: "buyer@example.com"},
  items: [
    {name: "Oolong tea", quantity: 2, unit: "罐", unit_price: 500},
    {name: "Shipping", unit_price: 50},
    {name: "Coupon", unit_price: -100}
  ],
  remark: "Thank you"
)
invoice.total # => 950
```

### Items

| Key | Default | Notes |
| --- | --- | --- |
| `name:` | required | Up to 500 characters at ECPay |
| `unit_price:` | required | Tax included. May be negative for a discount line. |
| `quantity:` | `1` | Must be greater than 0. Decimals are allowed. |
| `unit:` | `"式"` | The customary catch-all unit. Up to 6 characters at ECPay. |
| `amount:` | `quantity * unit_price` | Override when a line is discounted as a whole |
| `tax_type:` | the invoice's | Only needed on a `:mixed` invoice |
| `remark:` | none | |

Prices include tax, which is how consumer prices are quoted in Taiwan. Arithmetic is done in exact decimals, so `3 * 34.9` is `104.7` and not `104.69999999999999`. The invoice total is the sum of the lines rounded half up to a whole dollar, which is what ECPay checks.

### Buyer

| Key | Notes |
| --- | --- |
| `email:` | ECPay sends the invoice notice here. Either `email` or `phone` is required. |
| `phone:` | Mobile number, digits only |
| `name:`, `address:` | Required on a printed invoice |
| `tax_id:` | The company's 8-digit 統一編號. Makes it a business invoice. |
| `customer_id:` | Your own ID for the customer |

### How the buyer receives it

| Situation | Pass | Sent to ECPay as |
| --- | --- | --- |
| Nothing special (default for consumers) | nothing | Member carrier. ECPay emails the buyer. |
| Mobile barcode | `carrier: "/ABC+123"` | `CarrierType` 3 |
| Citizen digital certificate | `carrier: "AB12345678901234"` | `CarrierType` 2 |
| Donation | `donation_code: "168001"` | `Donation` 1, `LoveCode` |
| Paper | `print: true`, with buyer `name` and `address` | `Print` 1 |
| Company (default when `tax_id` is given) | `buyer: {tax_id: "53538851", name: "...", address: "...", email: "..."}` | `CustomerIdentifier`, `Print` 1 |
| Company, to their mobile barcode | the above with `carrier: "/ABC+123"` | `CarrierType` 3, `Print` 0 |
| No carrier at all | `carrier: false` | Stored by ECPay only |

A carrier given as a string is recognised by its format. You can also be explicit: `carrier: :member`, or `carrier: {type: :mobile_barcode, number: "/ABC+123"}`.

Combinations ECPay would refuse are caught locally with a `ValidationError`, for example donating a business invoice, printing an invoice that is stored in a carrier, or a business invoice with neither a carrier nor print.

### Tax types

```ruby
# attributes holds order_no:, buyer: and items: as above
TaiwanPayments::Invoice.new(**attributes, tax_type: :exempt)

TaiwanPayments::Invoice.new(**attributes, tax_type: :zero_rated, customs_clearance: :customs, zero_tax_rate_reason: 71)

TaiwanPayments::Invoice.new(**attributes, tax_type: :mixed, items: [
  {name: "Tea", unit_price: 100, tax_type: :taxable},
  {name: "Rice", unit_price: 50, tax_type: :exempt}
])
```

`tax_type:` is `:taxable` (default), `:zero_rated`, `:exempt` or `:mixed`. A zero-rated sale needs `customs_clearance:` (`:customs` or `:non_customs`) and a `zero_tax_rate_reason:` from 71 to 79, the statutory reason codes the Ministry of Finance requires from 2026. ECPay's stage environment currently accepts a zero-rated invoice without the reason, but the gem requires it so that you find out before production does.

## Issuing

```ruby
result = invoices.issue(invoice)
result.invoice_no    # "AB12345678"
result.issued_at     # Time, in Taiwan time
result.random_number # "1234", the 4-digit code on the invoice
result.raw           # ECPay's decrypted response
```

Store `invoice_no` and `issued_at`. Every later operation on the invoice needs both.

`issue(invoice, extra: {"InvType" => "08"})` adds or overrides raw ECPay fields for options the gem does not model.

Calling `issue` twice with the same `order_no` raises `ApiError` with code `5070357`. That makes `order_no` a safe idempotency key: if a request times out, look the invoice up with `find(order_no:)` before trying again.

## Voiding and crediting

```ruby
invoices.void(invoice_no: "AB12345678", issued_on: result.issued_at, reason: "Order cancelled")

credit = invoices.allowance(
  invoice_no: "AB12345678",
  issued_on: result.issued_at,
  items: [{name: "Shipping", unit_price: 50}],
  email: "buyer@example.com" # or phone:, or both, or neither for no notice
)
credit.allowance_no     # keep this to void the allowance later
credit.remaining_amount # what can still be credited against the invoice

invoices.void_allowance(invoice_no: "AB12345678", allowance_no: credit.allowance_no, reason: "Entered twice")
```

`issued_on` accepts a `Time`, a `Date` or a string. Only the calendar day in Taiwan time is used. `reason` is limited to 20 characters.

Void when the whole sale is cancelled and the two-month period is still open. Use an allowance for partial refunds and for anything after the period has closed.

## Looking up an invoice

```ruby
record = invoices.find(order_no: "ORD1001")
record = invoices.find(invoice_no: "AB12345678", issued_on: "2026-12-03")
```

Returns `nil` when there is no such invoice. Otherwise an `InvoiceRecord` with `invoice_no`, `order_no`, `total`, `tax_amount`, `issued_at`, `random_number`, `buyer`, `carrier_type`, `carrier_number`, `donation_code`, `remaining_allowance_amount`, the predicates `voided?`, `uploaded?` (reported to the Ministry of Finance) and `printed?`, and `raw` with everything else, including the items.

ECPay reports `tax_amount` as 0 for consumer invoices, where tax is not shown separately. It is filled in for invoices with a tax ID.

## Issuing later

```ruby
invoices.schedule(invoice, days: 7) # ECPay issues it automatically in 7 days (1 to 15)

held = invoices.schedule(invoice)   # held until you say so
invoices.trigger(held.reference)    # issue it now
```

Useful when the invoice should wait for a return period or for shipping. `reference:` defaults to the invoice's `order_no` and identifies the pending invoice. `notify_url:` asks ECPay to POST to you once the invoice exists.

`trigger` does not return the invoice number, because ECPay does not send it. Fetch it with `find(order_no:)`. The gem does not yet parse the `notify_url` callback.

## Printing

```ruby
url = invoices.print_url(invoice_no: "AB12345678", issued_on: result.issued_at)
```

Returns a link to ECPay's printable page. It exists only for invoices issued with print enabled, and it expires, so fetch it when the buyer asks instead of storing it. For other invoices ECPay answers with code `7`.

## Checking what the buyer typed

```ruby
invoices.mobile_barcode_valid?("/ABC+123") # is this carrier registered with the Ministry of Finance?
invoices.donation_code_valid?("168001")    # is this a registered charity?
TaiwanPayments::TaxId.valid?("53538851")   # checksum only, no network
```

The first two call ECPay, which asks the Ministry of Finance. Malformed input returns `false` without a network call. If the lookup service is down they raise `ApiError` instead of returning `false`, so an outage is not mistaken for a typo. In that case most shops accept the value and let issuing decide.

ECPay's stage environment answers yes to every well-formed barcode and donation code.

## Errors

`ValidationError` is raised before any network call. Its message names the argument and the ECPay field:

```
buyer.name (CustomerName) is required for a printed invoice
```

`ApiError` carries ECPay's code. The ones you are most likely to meet:

| Code | Meaning |
| --- | --- |
| `T110` | ECPay could not decrypt the request. Wrong keys, usually the payment product's. |
| `T104` | The request timestamp is more than 10 minutes off. Check the server clock. |
| `5070357` | This `order_no` already has an invoice |
| `5000034` | The tax ID fails its checksum |
| `5070453` | The invoice was already voided |
| `1500047`, `5070350` | Invoice number track (字軌) not set up, or used up |
| `2` | Not found. `find` returns `nil` for this instead of raising. |

Codes starting with `T` come from the request envelope (`TransCode`). The rest are `RtnCode` values. A code without a translation shows ECPay's own Chinese message.

Read an encrypted payload from a log with `taiwan_payments ecpay decrypt`.
