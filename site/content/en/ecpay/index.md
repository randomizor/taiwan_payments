---
title: ECPay payments
nav: Overview
description: How ECPay's all-in-one payment API is put together. The hosts, the endpoints, the test merchant and the rules every request follows.
---

ECPay (綠界科技) calls this product 全方位金流, or AIO for "all in one". You send the customer to a payment page that ECPay hosts. The customer picks a method there and pays, and ECPay tells your server what happened.

## The flow {#flow}

1. Your server builds the order fields and adds a [CheckMacValue](check-mac-value.md) signature.
2. The customer's browser posts those fields to ECPay. See [Creating a checkout](checkout.md).
3. The customer pays on ECPay's page.
4. ECPay's server posts the result to your `ReturnURL`. You verify it and answer `1|OK`. See [Callbacks](callbacks.md).
5. If a callback never arrives, you ask ECPay with a [query](query.md).

## Environments {#environments}

| | Stage (testing) | Production |
| --- | --- | --- |
| Host | `https://payment-stage.ecpay.com.tw` | `https://payment.ecpay.com.tw` |
| Merchant back office | `https://vendor-stage.ecpay.com.tw` | `https://vendor.ecpay.com.tw` |
| Credentials | The public test merchant below | Your own, from the back office |

ECPay publishes a test merchant for the stage environment. These values come from ECPay's documentation and are not secrets:

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `3002607` | `pwFHCqoQZGmho4w6` | `EkRm7iFT261dpevs` |

To pay on the stage environment, use ECPay's test card: number `4311-9522-2222-2222`, any expiry date in the future, security code `222`, and `1234` as the SMS verification code.

> The stage environment is shared by every developer integrating with ECPay. Do not send it real customer data.
{: .warning}

## Endpoints {#endpoints}

| Path | Who calls it | Purpose | Page |
| --- | --- | --- | --- |
| `/Cashier/AioCheckOut/V5` | The customer's browser | Start a payment | [Creating a checkout](checkout.md) |
| `/Cashier/QueryTradeInfo/V5` | Your server | Ask for the state of an order | [Querying an order](query.md) |
| `/CreditDetail/DoAction` | Your server | Capture or refund a card payment | [Card capture and refund](card-actions.md) |

ECPay calls you as well, at the addresses you pass when creating the checkout. [Callbacks](callbacks.md) covers those.

## Rules every message follows {#rules}

- **Requests are form posts.** The method is `POST` and the body is `application/x-www-form-urlencoded` in UTF-8. Nothing here is JSON.
- **Everything is signed.** Each request, each callback and each query response carries a `CheckMacValue` computed from all the other fields. See [CheckMacValue](check-mac-value.md).
- **Server-to-server responses are plain text.** A query answers with `Name=Value` pairs joined by `&`. The values are not URL-encoded.
- **Amounts are whole New Taiwan dollars.** There are no cents. Send `1200`, never `1200.00`.
- **Times are Taiwan time** (UTC+8, no daylight saving), written as `yyyy/MM/dd HH:mm:ss`.
- **Keys belong to one product and one environment.** The payment keys do not work for [e-invoices](../ecpay-invoice/index.md), and stage keys do not work in production.

## Field names {#fields}

ECPay's parameter names are English, but the documentation that explains them is mostly Chinese. The [ECPay payment glossary](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.md) lists every field with its Chinese name and a plain explanation.
