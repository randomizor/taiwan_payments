---
title: Creating a checkout
description: The form your customer's browser posts to ECPay to start a payment. Required fields, payment methods, a runnable example and the mistakes that cause a rejected order.
---

A checkout is an HTML form that the customer's browser posts to ECPay. ECPay answers with its payment page, so this request cannot come from your server. Your server's job is to build the fields, sign them and render a form that submits itself.

## The request {#request}

| | |
| --- | --- |
| Method | `POST`, sent by the browser |
| Stage | `https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| Production | `https://payment.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| Body | `application/x-www-form-urlencoded` |
| Answer | ECPay's payment page, as HTML |

## Required fields {#required}

| Field | Chinese name | Rule |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your merchant ID. |
| `MerchantTradeNo` | 特店訂單編號 | Your order number. 1 to 20 letters and digits, and unique. ECPay refuses a number it has seen before, even if that attempt failed. |
| `MerchantTradeDate` | 特店交易時間 | When the order was created, in Taiwan time, as `yyyy/MM/dd HH:mm:ss`. |
| `PaymentType` | 交易類型 | Always `aio`. |
| `TotalAmount` | 交易金額 | Whole New Taiwan dollars, with no decimal point. |
| `TradeDesc` | 交易描述 | A description of the order. The limit is 200 characters. Count bytes to be safe: a Chinese character takes three. |
| `ItemName` | 商品名稱 | The item names shown on the payment page. The limit is 400 characters, counted the same way. Separate several items with `#`. |
| `ReturnURL` | 付款完成通知回傳網址 | Where ECPay's server posts the payment result. See [Callbacks](callbacks.md). |
| `ChoosePayment` | 選擇預設付款方式 | The payment method to offer. `ALL` lets the customer choose. |
| `EncryptType` | CheckMacValue 加密類型 | Always `1`, which means SHA-256. |
| `CheckMacValue` | 檢查碼 | The [signature](check-mac-value.md) over every other field. |

## Payment methods {#methods}

| `ChoosePayment` | What the customer sees |
| --- | --- |
| `ALL` | Every method your contract allows. The customer picks one. |
| `Credit` | Credit card |
| `ATM` | Bank transfer to a one-off virtual account |
| `CVS` | A code to pay at a convenience store kiosk |
| `BARCODE` | A barcode to pay at a convenience store counter |
| `WebATM` | Bank card through a card reader |
| `ApplePay` | Apple Pay |
| `TWQR` | TWQR mobile payments |
| `BNPL` | Buy now, pay later |
| `WeiXin` | WeChat Pay |
| `DigitalPayment` | Other digital wallets |

Which methods work depends on your contract with ECPay. With `ALL`, pass `IgnorePayment` to hide some of them, for example `IgnorePayment=BARCODE#WebATM`.

ATM, CVS and BARCODE are not instant. The customer receives payment instructions first and pays later, sometimes days later. [Callbacks](callbacks.md#payment-codes) explains what you receive in that case.

## Optional fields {#optional}

| Field | Purpose |
| --- | --- |
| `ClientBackURL` | Adds a "back to shop" link to ECPay's page. It carries no payment result. |
| `OrderResultURL` | After paying, the customer's browser is posted here with the result, in place of ECPay's own result page. It must not be the same address as `ReturnURL`. |
| `PaymentInfoURL` | Where ECPay's server posts the ATM account or convenience store code it issued. |
| `ClientRedirectURL` | The customer's browser is posted here with the ATM account or store code, in place of ECPay's own page. |
| `IgnorePayment` | Methods to hide when `ChoosePayment` is `ALL`, joined with `#`. |
| `Language` | Language of the payment page: `ENG`, `JPN`, `KOR` or `CHI` for Simplified Chinese. Traditional Chinese when omitted. |
| `CustomField1` to `CustomField4` | Up to 50 characters each of your own data, returned in callbacks. |
| `NeedExtraPaidInfo` | `Y` adds details such as card digits and bank codes to the callback. |
| `ExpireDate` | Days allowed to pay an ATM transfer, from 1 to 60. |
| `StoreExpireDate` | Time allowed to pay at a convenience store. Minutes for `CVS`, days for `BARCODE`. |
| `CreditInstallment` | Instalment terms to offer, for example `3,6,12`. |
| `StoreID` | Your own branch or store code, returned in callbacks. |

The [glossary](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.md) covers the remaining fields.

## Example {#example}

Both tabs build a NT$100 order for ECPay's test merchant and write `checkout.html`. Open that file in a browser and you land on ECPay's payment page.

{{example ecpay/checkout}}

When the signature is right, ECPay answers with its payment page, titled 選擇支付方式 (choose a payment method). When it is wrong, ECPay still answers with HTTP 200, but the page is titled 交易失敗 (transaction failed) and says `CheckMacValue Error.` Do not rely on the status code to tell them apart.

## Things that go wrong {#pitfalls}

- **Posting from your server.** The answer is a web page meant for a person. The form has to be submitted by the customer's browser.
- **Reusing an order number.** A customer who retries needs a new `MerchantTradeNo`. Add a suffix for each attempt and keep the mapping to your own order.
- **Sending a decimal amount.** `TotalAmount` takes whole numbers only. Send `100`, not `100.0`.
- **Using local or UTC time.** `MerchantTradeDate` is Taiwan time.
- **A `ReturnURL` that ECPay cannot reach.** It must be a public address on port 80 or 443. `localhost` will not work. In development, run a tunnel and pass its address.
- **The same address for `ReturnURL` and `OrderResultURL`.** Both receive the same fields. One endpoint would process the order twice, and the customer would see the text `1|OK`.
- **Text longer than the limit.** ECPay cuts `TradeDesc` and `ItemName` after the signature has been computed, and then rejects the signature. Shorten them before you sign.
- **Not escaping the form.** The Shell tab uses values that are safe to write into HTML as they are. Real product names are not. Escape every value when you render the form.
