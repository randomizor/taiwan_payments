---
title: Querying an order
description: How to ask ECPay for the current state of an order, read the plain text answer, and verify its signature.
---

A query asks ECPay what it knows about one of your order numbers. Use it to reconcile orders whose callback never arrived. It is a server-to-server call.

## The request {#request}

| | |
| --- | --- |
| Method | `POST` |
| Stage | `https://payment-stage.ecpay.com.tw/Cashier/QueryTradeInfo/V5` |
| Production | `https://payment.ecpay.com.tw/Cashier/QueryTradeInfo/V5` |
| Body | `application/x-www-form-urlencoded` |

| Field | Rule |
| --- | --- |
| `MerchantID` | Your merchant ID. |
| `MerchantTradeNo` | The order number to look up. |
| `TimeStamp` | The current Unix time in seconds. ECPay refuses a request that is more than 3 minutes old. |
| `CheckMacValue` | The [signature](check-mac-value.md) over the other three fields. |

## Example {#example}

Pass an order number from the [checkout example](checkout.md#example).

{{example ecpay/query}}

## The answer {#response}

The body is one line of `Name=Value` pairs joined by `&`. This is the answer for an order whose customer has opened the payment page but not paid:

{{file ecpay/query.response.txt}}

| Field | Chinese name | Meaning |
| --- | --- | --- |
| `TradeStatus` | 交易狀態 | `0` unpaid, `1` paid. Anything else is a failure code. See [Error codes](errors.md). |
| `TradeNo` | 綠界的交易編號 | ECPay's number for the transaction. Empty when the query itself failed. |
| `TradeAmt` | 交易金額 | The amount in New Taiwan dollars. |
| `PaymentDate` | 付款時間 | When the customer paid. Empty until then. |
| `PaymentType` | 付款方式 | The method used. Empty until the customer has chosen one. |
| `TradeDate` | 訂單成立時間 | When ECPay created the transaction. |
| `PaymentTypeChargeFee` | 交易手續費金額 | ECPay's fee for the transaction. |
| `HandlingCharge` | 手續費合計 | The total handling charge. |
| `ItemName` | 商品名稱 | The item names you sent. |
| `CustomField1` to `CustomField4` | 自訂名稱欄位 | Whatever you sent in these fields. |
| `CheckMacValue` | 檢查碼 | The signature over the rest of the body. |

## Reading it safely {#reading}

**The values are not URL-encoded.** The example above contains spaces as they are. An item name that contains `&` or `=` makes the line impossible to split into fields with certainty. Read the fields you need, such as `TradeStatus`, `TradeNo` and `TradeAmt`, which never contain those characters, and do not trust the boundaries of free text fields.

**Verify the signature on the raw body.** The fields are already in signing order. Take everything before `&CheckMacValue=`, put `HashKey=...&` in front and `&HashIV=...` behind, then URL-encode, lowercase and hash as usual. See [Verifying what ECPay sends](check-mac-value.md#verifying).

**Failures have an empty `TradeNo`.** When ECPay cannot answer the question, it still answers with HTTP 200 and the same shape, with the reason in `TradeStatus`:

| `TradeStatus` | `TradeNo` | Meaning |
| --- | --- | --- |
| `10200047` | empty | ECPay has no such order. This is normal when the customer never reached the payment page. |
| `10200073` | empty | Your `CheckMacValue` was wrong. |
| `10200084` | empty | Your `TimeStamp` was more than 3 minutes old. Check the server's clock. |

When your keys are wrong, you cannot verify the answer either. So look at `TradeStatus` and `TradeNo` first, and treat a failure as a failure without needing its signature to match. Only an answer that says the order exists needs to pass verification before you act on it.

## Things that go wrong {#pitfalls}

- **Polling.** ECPay answers HTTP 403 to a merchant that queries too often, and keeps refusing for a while. Query each waiting order once after about ten minutes, and space the calls out.
- **Using a query in place of the callback.** The callback is the primary signal. The query is the safety net.
- **A clock that runs slow.** ECPay refuses a `TimeStamp` more than 3 minutes behind its own clock. One that is ahead is accepted. Keep the server's clock synchronised.
