# ezPay e-invoices

> **ezPay support is experimental.** Built from the official spec and tested offline, but not yet verified against ezPay's sandbox. If you have test credentials, we'd love your help: see [Help verify it](#help-verify-it).

ezPay (簡單付) is NewebPay's sister company. Its e-invoice platform (電子發票加值服務平台) issues uniform invoices (統一發票) on your behalf and reports them to the Ministry of Finance. It is the usual choice for a shop that takes payments through NewebPay, and it works just as well on its own.

Every vendor field mentioned here is explained in the [ezPay e-invoice glossary](glossary/ezpay-invoice.md). For carriers, donation codes and tax IDs, read [Taiwan payments 101](taiwan-payments-101.md).

## What "experimental" means here

The client follows ezPay's manuals `EZP_INVI_1.2.2` (e-invoices) and `EZP_BDV_1.0.1` (the mobile barcode and donation code checks), the current ones. Its encryption and checksums reproduce the sample values printed in them byte for byte: an invoice's `PostData_`, an issued invoice's `CheckCode`, and for the two checks the request's `PostData_` and `CheckValue` and the answer's `Result` and `CheckCode`. Where the manuals leave a question open, the gem follows what ezPay's own plugin and other integrations do in production. [Where the manual and ezPay differ](#where-the-manual-and-ezpay-differ) lists each case.

What it has not done yet is talk to ezPay. ezPay has no shared test merchant, so every call in the specs is answered by a stub. Until that changes, treat method names and return values as stable, and expect small fixes to how requests are worded and responses are read.

## The client

```ruby
invoices = TaiwanPayments::EzPay::InvoiceClient.new(
  merchant_id: "34567890",
  hash_key: ENV.fetch("EZPAY_HASH_KEY"), # 32 characters
  hash_iv: ENV.fetch("EZPAY_HASH_IV"),   # 16 characters
  env: :sandbox # or :production. Required, so going live is always deliberate.
)
```

There is no `.sandbox` shortcut, because ezPay publishes no test merchant. [Sandbox setup](sandbox-setup.md#ezpay-register-a-test-merchant) explains how to register one. The keys are ezPay's own. NewebPay's will not work, although they look the same.

A client is immutable and safe to share between threads. Its `inspect` never shows the keys. Keys of the wrong length raise `ConfigurationError` when the client is built.

## Describing an invoice

`TaiwanPayments::Invoice` is independent of the vendor. The object you would hand to the ECPay client works here too, within ezPay's own limits.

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

`order_no` takes up to 20 letters, digits and underscores at ezPay. A hyphen is refused.

### Items

| Key | Default | Notes |
| --- | --- | --- |
| `name:` | required | Up to 30 characters at ezPay. No `\|`, which ezPay uses to separate items. |
| `unit_price:` | required | Tax included. May be negative for a discount line. |
| `quantity:` | `1` | Must be greater than 0. Decimals are allowed. |
| `unit:` | `"式"` | Up to 2 Chinese characters, or 6 letters and digits |
| `amount:` | `quantity * unit_price` | ezPay checks this product, so anything else is refused locally |
| `tax_type:` | the invoice's | Only needed on a `:mixed` invoice |

You always give prices with tax included. ezPay wants a consumer invoice's lines that way and a business invoice's lines before tax, so for a buyer with a tax ID the gem divides each price by 1.05 and keeps up to seven decimals, which keeps every line equal to its quantity times its price. The invoice's sale, tax and total are whole dollars either way: the total is what the buyer pays, the sale is the total divided by 1.05 and rounded half up, and the tax is the rest.

### Buyer

| Key | Notes |
| --- | --- |
| `email:` | ezPay sends the invoice notice here. Required for ezPay's own carrier, which is the default for a consumer. |
| `name:` | ezPay refuses an invoice without one. When you leave it out, the gem sends 消費者 (consumer), or the tax ID for a company. Up to 30 characters, or 60 for a company. |
| `address:` | Up to 100 characters |
| `tax_id:` | The company's 8-digit 統一編號. Makes it a business invoice. |
| `customer_id:` | Your own ID for the customer. It names the buyer's ezPay carrier when given. |
| `phone:` | Not sent. ezPay's issue API has no field for it. |

### How the buyer receives it

| Situation | Pass | Sent to ezPay as |
| --- | --- | --- |
| Nothing special (default for consumers) | nothing | `CarrierType` 2, ezPay's own carrier. ezPay emails the buyer. |
| Mobile barcode | `carrier: "/ABC+123"` | `CarrierType` 0 |
| Citizen digital certificate | `carrier: "AB12345678901234"` | `CarrierType` 1 |
| Donation | `donation_code: "168001"` | `LoveCode` |
| Paper | `print: true` | `PrintFlag` Y |
| Company (default when `tax_id` is given) | `buyer: {tax_id: "53538851", name: "..."}` | `Category` B2B, `BuyerUBN`, `PrintFlag` Y |

The carrier numbers are not ECPay's, where 3 is the mobile barcode. The gem translates, so `carrier:` means the same thing with both vendors.

ezPay's own carrier has no number of its own. You name the buyer, and the same name is the same carrier next time. The gem sends `buyer.customer_id` when there is one and the email otherwise.

Combinations ezPay would refuse are caught locally with a `ValidationError`: a business invoice saved to a carrier or without print, a donated invoice with a carrier, a printed invoice with a carrier, and a consumer invoice with `carrier: false` and neither a donation code nor print.

### Tax types

```ruby
# attributes holds order_no:, buyer: and items: as above
TaiwanPayments::Invoice.new(**attributes, tax_type: :exempt)

TaiwanPayments::Invoice.new(**attributes, tax_type: :zero_rated, customs_clearance: :customs)

TaiwanPayments::Invoice.new(**attributes, tax_type: :mixed, items: [
  {name: "Tea", unit_price: 100, tax_type: :taxable},
  {name: "Rice", unit_price: 50, tax_type: :exempt}
])
```

`tax_type:` is `:taxable` (default), `:zero_rated`, `:exempt` or `:mixed`. A zero-rated sale needs `customs_clearance:` (`:customs` or `:non_customs`). ezPay takes `:mixed` on consumer invoices only. `zero_tax_rate_reason:` is accepted and not sent, because ezPay's manual has no field for it.

## Issuing

```ruby
result = invoices.issue(invoice)
result.invoice_no    # "AB12345678"
result.issued_at     # Time, in Taiwan time
result.random_number # "1234", the 4-digit code on the invoice
result.raw           # ezPay's response, with the fields of Result
```

Store `invoice_no` and `random_number`, and keep the order number and total at hand: ezPay asks for them again when you void, credit or look up the invoice.

`issue(invoice, extra: {"KioskPrintFlag" => "1"})` adds or overrides raw ezPay fields for options the gem does not model.

Calling `issue` twice with the same `order_no` raises `ApiError` with code `LIB10003`. That makes `order_no` a safe idempotency key: if a request times out, look the invoice up with `find(order_no:, amount:)` before trying again.

The gem verifies the `CheckCode` of every issued invoice and raises `SignatureError` when it does not match. The invoice may exist all the same, so look it up before issuing again.

## Issuing later

```ruby
invoices.schedule(invoice, days: 7)          # ezPay issues it by itself in 7 days
invoices.schedule(invoice, on: "2026-12-31") # or on a day you name

held = invoices.schedule(invoice)            # held until you say so
result = invoices.trigger(held.reference, order_no: invoice.order_no, amount: invoice.total)
result.invoice_no
```

Useful when the invoice should wait for a return period or for shipping. `schedule` returns a `ScheduledInvoice` whose `reference` is ezPay's serial number for the request (`InvoiceTransNo`). Keep it: `trigger` needs it together with the order number and the total. Unlike ECPay's, ezPay's `trigger` answers with the invoice number.

## Voiding and crediting

```ruby
invoices.void(invoice_no: "AB12345678", reason: "Order cancelled")

credit = invoices.allowance(
  invoice_no: "AB12345678",
  order_no: "ORD1001",
  items: [{name: "Shipping", unit_price: 50}],
  email: "buyer@example.com" # optional. ezPay sends the notice here.
)
credit.allowance_no     # keep this to void the allowance later
credit.remaining_amount # what is left of the invoice

invoices.void_allowance(allowance_no: credit.allowance_no, reason: "Entered twice")
```

`reason` is limited to 6 Chinese characters, or 20 letters and digits.

Void when the whole sale is cancelled and the two-month period is still open. According to the manual, ezPay lets you void only after the invoice has been uploaded to the Ministry of Finance, which happens the morning after it is issued (`LIB10009` until then), and no later than the 14th of the odd month after its period (`LIB10008`). Use an allowance for partial refunds and for anything later.

An allowance's items are priced with tax included, like an invoice's. The gem splits each line into its sale and its tax for ezPay, rounding as a running total so that crediting an invoice in full undoes it to the dollar. For an invoice of mixed tax types, give each item its `tax_type:` and issue one allowance per tax type.

### Allowances the buyer has to agree to

```ruby
credit = invoices.allowance(invoice_no: "AB12345678", order_no: "ORD1001", items: [{name: "Shipping", unit_price: 50}], confirm: false)

invoices.confirm_allowance(allowance_no: credit.allowance_no, order_no: "ORD1001", amount: 50)
# or
invoices.cancel_allowance(allowance_no: credit.allowance_no, order_no: "ORD1001", amount: 50)
```

With `confirm: false` the allowance waits, and nothing is reported to the Ministry of Finance until you confirm it. An unconfirmed allowance is cancelled; a confirmed one is voided.

## Looking up an invoice

```ruby
record = invoices.find(order_no: "ORD1001", amount: 950)
record = invoices.find(invoice_no: "AB12345678", random_number: "1234")
```

ezPay asks for the second value of each pair, so that neither number alone is enough to read somebody's invoice. Returns `nil` when there is no such invoice. Otherwise an `InvoiceRecord` with `invoice_no`, `order_no`, `total`, `tax_amount`, `issued_at`, `random_number`, `buyer`, `carrier_type`, `carrier_number`, `donation_code`, the predicates `voided?`, `uploaded?` (reported to the Ministry of Finance) and `printed?`, and `raw` with everything else, including the items. `remaining_allowance_amount` is always `nil`: ezPay's lookup does not say what is left to credit.

## Checking what the buyer typed

```ruby
invoices.mobile_barcode_valid?("/ABC+123") # is this carrier registered with the Ministry of Finance?
invoices.donation_code_valid?("168001")    # is this a registered charity?
TaiwanPayments::TaxId.valid?("53538851")   # checksum only, no network
```

The first two call ezPay, which asks the Ministry of Finance. Malformed input returns `false` without a network call. If the lookup service is down they raise `ApiError` instead of returning `false`, so an outage is not mistaken for a typo.

Check a mobile barcode before you issue. Integrators report that ezPay does not check the carrier when it issues an invoice, so a mistyped barcode yields an invoice the buyer never sees.

The manual says ezPay's test environment answers no to everything. Do not judge these two methods by what it says.

## Coming from the ECPay client

The two clients take the same `Invoice` and return the same result objects. The calls differ where the vendors ask for different things:

| | ECPay | ezPay |
| --- | --- | --- |
| Test merchant | `InvoiceClient.sandbox` | Your own. No shortcut. |
| Keys | 16 and 16 characters | 32 and 16 characters |
| `order_no` | Up to 50 characters | Up to 20 letters, digits and underscores |
| `void` | `invoice_no:`, `issued_on:`, `reason:` | `invoice_no:`, `reason:` |
| `allowance` | `invoice_no:`, `issued_on:`, `items:` | `invoice_no:`, `order_no:`, `items:`, and `confirm:` |
| `void_allowance` | `invoice_no:`, `allowance_no:`, `reason:` | `allowance_no:`, `reason:` |
| `find` | `order_no:`, or `invoice_no:` with `issued_on:` | `order_no:` with `amount:`, or `invoice_no:` with `random_number:` |
| `schedule` | `days:` from 1 to 15 | `days:` or `on:` |
| `trigger` | `trigger(reference)`, no invoice number in the answer | `trigger(reference, order_no:, amount:)`, returns the invoice |
| `print_url` | Yes | No. ezPay prints from its back office. |
| Company invoice to a carrier | Allowed | Refused. Paper only. |
| `zero_tax_rate_reason:` | Required for zero-rated sales | Not sent |
| An item's `amount:` | May differ from `quantity * unit_price` | Must equal it |

## Where the manual and ezPay differ

These come from ezPay's own WooCommerce plugin, from libraries in other languages with test suites that run against ezPay's test site, and from what their users have reported. Each is handled in the gem and covered by a spec. None has been confirmed by us against the sandbox yet.

| Topic | The manual says | What integrators report | What the gem does |
| --- | --- | --- | --- |
| Padding | Pad to a 32-byte block, or be refused with `KEY10002` | Ordinary 16-byte padding is in production use too | Pads to 32 bytes like ezPay's samples, and reads either |
| `BuyerName` | Required | An empty one is refused, on consumer invoices too | Sends 消費者 for a consumer without a name, and the tax ID for a company |
| `CarrierNum` | Run it through `rawurlencode()` first, which encodes it twice | ezPay's own plugin, and a library tested against the test site, encode it once | Encodes it once |
| Company line prices | Before tax, and each subtotal equal to quantity times price | A price before tax is seldom a whole number. Production plugins send decimals. | Sends up to seven decimals |
| `CheckCode` | Points every answer at one formula | Only the answers to issuing, triggering and looking up hold the five fields the formula needs | Verifies those three, and takes void and allowance answers as they come |
| `Version` | 1.5 to issue | ezPay's own plugin still sends 1.4. A version ezPay does not know is refused with `INV10013`. | Sends the manual's current versions |
| Voiding | Only once the invoice is uploaded, the next morning (`LIB10009`) | Test suites void right after issuing on the test site | Sends the void and reports what ezPay says |
| Numbers in answers | Integers | Issuing answers `TotalAmt` as a number, a lookup answers everything as text | Reads both |
| Error codes | A fixed list | `LIB10001` when no invoice number track is left, `LIB10014` when the same invoice is voided twice within 24 hours | Explains both |
| The two checks in the test environment | Always answer no | One test suite got a yes for a real donation code | Returns ezPay's answer as it is |
| A repeated request | An identical `PostData_` answers with the first invoice again | Nobody has tried | Treats it like any other answer |

## Not covered

- Invoice number tracks (字軌). ezPay has an API for them, with a manual of its own and its own credentials. Set tracks up in the back office.
- Looking up allowances and voided invoices, which a newer manual adds
- `DisplayFlag`, which has ezPay show the lookup result as a page of its own
- A link to a printable invoice. With `print: true`, ezPay returns the barcode and QR code contents in `raw` (`BarCode`, `QRcodeL`, `QRcodeR`) and prints from its back office.
- Batch files, and ezPay's cross-border edition
- Payments through ezPay itself

## Things that go wrong

`ValidationError` is raised before any network call. Its message names the argument and the ezPay field:

```
order_no (MerchantOrderNo) must be 1 to 20 letters, digits or underscores (got "ORD-1001")
```

`ApiError` carries ezPay's code. The ones you are most likely to meet:

| Code | Meaning |
| --- | --- |
| `KEY10002` | ezPay could not decrypt the request. Wrong keys, NewebPay's keys, or test keys used against production. |
| `KEY10006` | The merchant is not enabled for e-invoices yet. ezPay reviews a new merchant first. |
| `INV90005` | No plan is active. A new test merchant gets this until ezPay switches one on. |
| `INV90006`, `LIB10001` | The plan's invoices, or the invoice number track (字軌) for this period, are used up |
| `LIB10003` | This `order_no` already has an invoice |
| `INV10013` | A field is missing or malformed. ezPay's message usually names it. |
| `LIB10005` | The invoice was already voided |
| `LIB10009` | Too early to void: the invoice is not uploaded yet |
| `LIB10008` | Too late to void. Issue an allowance. |
| `INV20006` | Not found. `find` returns `nil` for this instead of raising. |

A code without a translation shows ezPay's own Chinese message.

Debug from the terminal with your test keys in `EZPAY_MERCHANT_ID`, `EZPAY_HASH_KEY` and `EZPAY_HASH_IV`:

```sh
taiwan_payments ezpay decrypt "MerchantID_=...&PostData_=..."  # read a request copied from a log
taiwan_payments glossary TaxTypeForMixed                      # what is this field?
```

## Help verify it

If you have an ezPay test merchant, ten minutes of your time settles most of what is open:

```sh
export EZPAY_MERCHANT_ID=...
export EZPAY_HASH_KEY=...
export EZPAY_HASH_IV=...

taiwan_payments ezpay invoice --order-no TEST1001 --amount 100
taiwan_payments ezpay find TEST1001 --amount 100
```

Then [open an issue](https://github.com/randomizor/taiwan_payments/issues) saying what worked and what did not: whether the invoice was issued, what the lookup printed, and any error code with its message. Leave your keys out, and replace email addresses.

What we most want to know:

- Whether an invoice for a company issues with decimal line prices
- Whether a mobile barcode containing `+` reads back unchanged from `find`
- What a void, an allowance and a voided allowance answer, so that their `CheckCode` can be verified too
- Whether an allowance for a quantity above 1 is accepted
