---
title: Callbacks
description: How ECPay tells your server about a payment. The five addresses, the fields, the answer ECPay expects, and the checks that keep unpaid orders from being marked paid.
---

ECPay reports a payment by posting to an address you chose when you created the checkout. Handling this request correctly matters more than anything else in the integration. It is the only proof that money moved.

## The five addresses {#addresses}

| Field | Who calls it | What for |
| --- | --- | --- |
| `ReturnURL` | ECPay's server | The payment result. **This is the one that matters.** |
| `PaymentInfoURL` | ECPay's server | The ATM account or convenience store code that was issued |
| `OrderResultURL` | The customer's browser, by form post | The payment result again, so you can show your own result page |
| `ClientRedirectURL` | The customer's browser, by form post | The ATM account or store code again, so you can show your own instructions page |
| `ClientBackURL` | The customer's browser, by a link | Nothing. It is only a "back to shop" link. |

Mark orders as paid from `ReturnURL` only. The browser may never come back, and a link proves nothing.

Every address must be reachable from the public internet on port 80 or 443.

## What ECPay sends {#fields}

A `POST` with an `application/x-www-form-urlencoded` body. After a card payment it carries these fields:

{{file ecpay/callback.fields.txt}}

| Field | Chinese name | Meaning |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your merchant ID. |
| `MerchantTradeNo` | 特店訂單編號 | The order number you sent. |
| `StoreID` | 特店旗下店舖代號 | The store code you sent, if any. |
| `RtnCode` | 交易狀態 | The result. See [below](#rtn-code). |
| `RtnMsg` | 交易訊息 | ECPay's message for the result, usually in Chinese. |
| `TradeNo` | 綠界的交易編號 | ECPay's own number for the transaction. Store it. Refunds need it. |
| `TradeAmt` | 交易金額 | The amount in New Taiwan dollars. |
| `PaymentDate` | 付款時間 | When the customer paid, in Taiwan time. |
| `PaymentType` | 付款方式 | The method used, in detail, for example `Credit_CreditCard` or `ATM_LAND`. |
| `PaymentTypeChargeFee` | 交易手續費金額 | ECPay's fee for this transaction. |
| `TradeDate` | 訂單成立時間 | When ECPay created the transaction. |
| `SimulatePaid` | 是否為模擬付款 | `1` when the callback was sent by the "simulate payment" button. See [below](#simulate-paid). |
| `CustomField1` to `CustomField4` | 自訂名稱欄位 | Whatever you sent in these fields. |
| `CheckMacValue` | 檢查碼 | The [signature](check-mac-value.md#verifying). |

With `NeedExtraPaidInfo=Y` in the checkout, more fields arrive, and some of their names are lowercase. They are part of the signature like any other field.

## What to answer {#answer}

Answer with HTTP 200 and a plain text body of exactly:

```
1|OK
```

ECPay treats anything else as a failed delivery and sends the callback again later. That includes an HTML error page, a redirect, and `1|OK` followed by a newline and a debug message. Answer `1|OK` whenever you have recorded the result, including for failed payments and for callbacks you have already processed.

## Reading the result {#rtn-code}

| `RtnCode` | Meaning |
| --- | --- |
| `1` | Paid. |
| `2` | An ATM virtual account was issued. The customer has not paid yet. |
| `10100073` | A convenience store code or barcode was issued. The customer has not paid yet. |
| Anything else | The payment failed. `RtnMsg` says why. See [Error codes](errors.md). |

## Simulated payments {#simulate-paid}

ECPay's merchant back office has a "simulate payment" (模擬付款) button, in production as well as on stage. It sends a callback with `RtnCode=1` and `SimulatePaid=1`. No money has moved.

> An order is paid only when `RtnCode` is `1` **and** `SimulatePaid` is not `1`. Code that checks `RtnCode` alone will ship goods for free to anyone with access to that button.
{: .warning}

## A safe handler {#handler}

1. **Verify `CheckMacValue`** before reading anything else. If it does not match, answer with an error status and stop. See [Verifying what ECPay sends](check-mac-value.md#verifying).
2. **Find the order** by `MerchantTradeNo`.
3. **Compare `TradeAmt`** with the amount you expected for that order.
4. **Check the order's current state.** The same callback can arrive more than once, so a paid order must stay paid without being fulfilled twice.
5. **Record the result**, including `TradeNo`.
6. **Answer `1|OK`.** Send emails and start fulfilment from a background job. ECPay does not wait long for the answer.

In Ruby, with the taiwan_payments gem, steps 1 and 6 look like this:

{{example ecpay/receive}}

## Payments that are not instant {#payment-codes}

For ATM, CVS and BARCODE payments, two callbacks arrive:

1. At `PaymentInfoURL`, as soon as the customer has chosen the method: the instructions for paying.
2. At `ReturnURL`, once the customer has paid: the result, with `RtnCode=1`.

If the customer never pays, the second callback is never sent. Expire the order yourself after the `ExpireDate` that the first callback gave you.

An ATM callback at `PaymentInfoURL`:

{{file ecpay/callback_atm.fields.txt}}

A convenience store code callback at `PaymentInfoURL`:

{{file ecpay/callback_cvs.fields.txt}}

| Field | Chinese name | Meaning |
| --- | --- | --- |
| `BankCode` | 繳費銀行代碼 | ATM: the bank code of the account to transfer to. |
| `vAccount` | 繳費虛擬帳號 | ATM: the virtual account number. |
| `PaymentNo` | 繳費代碼 | CVS: the code the customer types into the store kiosk. |
| `Barcode1` to `Barcode3` | 條碼 | BARCODE: the three barcodes the customer shows at the counter. |
| `ExpireDate` | 繳費期限 | The payment deadline. A date for ATM, a date and time for the others. |

Verify and answer these the same way: check `CheckMacValue`, then answer `1|OK`.

## The browser's copy {#order-result-url}

With `OrderResultURL`, ECPay posts the result to your site through the customer's browser after payment. Three details cause trouble:

- **It is a cross-site POST.** Browsers do not send cookies marked `SameSite=Lax`, which is the default in most frameworks, with a POST that comes from another site. Your customer looks logged out for that one request.
- **CSRF protection will reject it.** The request carries no token from your site. Exempt this endpoint, and rely on `CheckMacValue`.
- **It is not proof of payment for your records.** Verify the signature, then redirect to a normal page for the order. The redirect is a GET from your own site, so cookies are sent again. Leave marking the order as paid to `ReturnURL`.

## Trying your endpoint {#testing}

These send your endpoint the same fields ECPay sends after a card payment, signed with the public test keys. An endpoint that verifies with the test merchant's keys answers `1|OK`.

{{example ecpay/callback}}

Change one character of any field and send it again. Your endpoint should now refuse it.

## When a callback never arrives {#missing}

Networks fail, deployments restart servers, and tunnels close. For any order that is still waiting after about ten minutes, [ask ECPay directly](query.md).
