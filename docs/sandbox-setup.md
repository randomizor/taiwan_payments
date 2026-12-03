# Sandbox setup

How to get a working test environment for each provider.

## ECPay: nothing to set up

ECPay publishes shared test merchants for its stage environment. They are built into the gem:

```ruby
TaiwanPayments::ECPay::PaymentClient.sandbox
TaiwanPayments::ECPay::InvoiceClient.sandbox
```

| Product | Merchant ID | HashKey | HashIV | Host |
| --- | --- | --- | --- | --- |
| Payments | `3002607` | `pwFHCqoQZGmho4w6` | `EkRm7iFT261dpevs` | `payment-stage.ecpay.com.tw` |
| E-invoices | `2000132` | `ejCk326UnaZWKisg` | `q9jcZX8Ib9LM8wYk` | `einvoice-stage.ecpay.com.tw` |

These are public values from ECPay's documentation, not secrets.

### Make a test payment

```sh
taiwan_payments ecpay checkout --open
```

This writes a checkout page and opens it in your browser. Pay with ECPay's test card:

- Card number `4311-9522-2222-2222`
- Any expiry date in the future
- Security code `222`
- SMS verification code `1234`

Then ask ECPay what happened:

```sh
taiwan_payments ecpay query ORDER_NO
```

### Receive the callback on your machine

ECPay's servers must be able to reach `return_url`, so `localhost` will not work. Run a tunnel and pass its public URL:

```sh
ngrok http 3000
taiwan_payments ecpay checkout --open --return-url https://YOUR-TUNNEL.ngrok.app/webhooks/ecpay/payment
```

### Issue a test invoice

```sh
taiwan_payments ecpay invoice
```

### The stage back office

ECPay's stage back office at `https://vendor-stage.ecpay.com.tw` lists test orders and invoices, and has the "simulate payment" (模擬付款) button for ATM and convenience store orders. The login for each test merchant is published on ECPay's developer site under 測試介接資訊 (`https://developers.ecpay.com.tw`).

### What the stage environment does not do

- It is shared by every developer integrating with ECPay. Do not send real customer data to it.
- A successful card capture or refund cannot be produced from a script, because it needs a completed card payment.
- It answers yes to every well-formed mobile barcode and donation code.
- It accepts a zero-rated invoice without `ZeroTaxRateReason`. This gem requires the reason anyway.

### Going live

1. Apply for an ECPay merchant account. Payments and e-invoices are separate applications and give you separate credentials.
2. Copy the merchant ID, HashKey and HashIV for each product from ECPay's production back office.
3. For e-invoices, make sure your invoice number tracks (字軌) are set up for the current period.
4. Build clients with `env: :production`, or set `config.env = :production`. Never commit production keys.

## NewebPay: register a test merchant

> **NewebPay support is experimental.** Built from the official spec and tested offline, but not yet verified against NewebPay's sandbox. If you have test credentials, we'd love your help: see [Help verify it](newebpay-payments.md#help-verify-it).

NewebPay (藍新金流) has no shared test merchant. You register your own on its test site. These steps come from NewebPay's documentation and from other integrators, and we have not walked through them ourselves yet. The sites are in Chinese only, and registration expects a Taiwanese mobile number for SMS verification.

1. Register a member account at the test site, `https://cwww.newebpay.com`. The `c` prefix marks the test environment.
2. In 會員中心, open 商店管理 and choose 開立商店 to create a store. Choosing 個人 (individual) avoids uploading company documents.
3. Open the store's details. Under API 串接金鑰 you will find the 商店代號 (merchant ID, starting with `MS`), the HashKey (32 characters) and the HashIV (16 characters).
4. Enable the payment methods you want to test on the store: 信用卡, WebATM, ATM 轉帳, 超商代碼. Some, LINE Pay among them, need NewebPay's customer service to switch them on even here.
5. Keep the keys out of the repository:

```sh
export NEWEBPAY_MERCHANT_ID=MS...
export NEWEBPAY_HASH_KEY=...
export NEWEBPAY_HASH_IV=...
```

The current integration manual (`NDNF`) is on NewebPay's [API download page](https://www.newebpay.com/website/Page/content/download_api). Use that one: the copy inside the test back office has been reported to be several versions behind.

### Make a test payment

```sh
taiwan_payments newebpay checkout --open
```

This writes a checkout page and opens it in your browser. Pay with NewebPay's test card:

- Card number `4000-2211-1111-1111`
- Any expiry date in the future
- Any security code

Then ask NewebPay what happened. A query needs the order's amount, which the checkout command prints:

```sh
taiwan_payments newebpay query ORDER_NO --amount 100
```

Other methods in the test environment, according to the manual: WebATM completes at once and only offers Hua Nan Bank. ATM and convenience store orders issue a code, which you then mark as paid from the test back office: find the order under 銷售記錄查詢 and press 模擬觸發. NewebPay sends the paid notification to `notify_url` right away.

### Receive the notification on your machine

NewebPay's servers must be able to reach `notify_url` on port 80 or 443, so `localhost` will not work. Run a tunnel and pass its public URL:

```sh
ngrok http 3000
taiwan_payments newebpay checkout --open --notify-url https://YOUR-TUNNEL.ngrok.app/webhooks/newebpay/payment
```

### Going live

1. Apply for a NewebPay merchant account on the production site, `https://www.newebpay.com`.
2. Copy the production merchant ID, HashKey and HashIV. Test keys do not work in production, or the other way round.
3. Build the client with `env: :production`, or set `config.env = :production`. Never commit production keys.

## ezPay: planned for 0.3

ezPay (簡單付) e-invoices also need your own test merchant. These steps come from our research and are not yet exercised by the gem.

1. Register at the test site, `https://cinv.ezpay.com.tw`.
2. Create a store under 商店管理 and copy its merchant ID, HashKey and HashIV from the API key page.
3. If the test back office asks for them, add test invoice number tracks (字軌) before issuing.
4. Download the e-invoice API manual from the back office.
5. Keep the keys out of the repository:

```sh
export EZPAY_MERCHANT_ID=...
export EZPAY_HASH_KEY=...
export EZPAY_HASH_IV=...
```
