---
title: ECPay payment error codes
nav: Error codes
description: The ECPay payment codes you are most likely to meet, with ECPay's own message and a plain explanation of each.
---

## Where codes appear {#where}

| Place | Field | Success value |
| --- | --- | --- |
| [Callbacks](callbacks.md) | `RtnCode` | `1`, or `2` and `10100073` when a payment code was issued |
| [Query](query.md) answers | `TradeStatus` | `1` paid, `0` unpaid |
| [Card action](card-actions.md) answers | `RtnCode` | `1` |
| ECPay's payment page | None. The message is shown to the customer. | |

`RtnMsg` carries ECPay's message, which is usually Chinese. ECPay has several hundred codes. The table below lists the ones an integration is most likely to produce.

## Codes {#codes}

{{errors ecpay_payment}}

## Symptoms {#symptoms}

| What you see | Usual cause |
| --- | --- |
| ECPay's page says `CheckMacValue Error`, or code `10200073` | A [signing mistake](check-mac-value.md#pitfalls), or keys from the e-invoice product or the other environment |
| ECPay's page says the order number is duplicated | `MerchantTradeNo` was used before, even by an attempt that failed |
| The callback never arrives | `ReturnURL` is not reachable from the internet, or a firewall blocks ECPay |
| The same callback keeps arriving | Your endpoint did not answer with exactly `1\|OK` |
| Orders are marked paid that nobody paid for | The handler ignores [`SimulatePaid`](callbacks.md#simulate-paid), or does not verify `CheckMacValue` |
| HTTP 403 from the query endpoint | Too many queries. Wait, then slow down. |
| Code `10200084` | The server's clock is wrong |
