---
title: ECPay e-invoice error codes
nav: Error codes
description: The ECPay e-invoice codes you are most likely to meet, at both levels of the answer, with ECPay's own message and a plain explanation of each.
---

## Two levels {#levels}

An e-invoice answer can fail in two places. See [Reading the answer](encryption.md#answer).

| Level | Field | Where | Meaning |
| --- | --- | --- | --- |
| Envelope | `TransCode` | In the JSON body | Whether ECPay could read your request. `1` is yes. |
| Operation | `RtnCode` | Inside the decrypted `Data` | Whether the operation worked. `1` is yes. |

In the table below, envelope codes are written as `TransCode 110`. Everything else is an `RtnCode`. The taiwan_payments gem reports envelope codes with a `T` in front, as `T110`.

## Codes {#codes}

{{errors ecpay_invoice}}

## Symptoms {#symptoms}

| What you see | Usual cause |
| --- | --- |
| `TransCode` 110 on every call | Wrong key or IV, usually the payment product's, or the JSON was not [URL-encoded before encrypting](encryption.md#pitfalls) |
| `TransCode` 104 | The server's clock is more than 10 minutes off, early or late |
| `5070357` after a timeout | The first attempt did go through. [Look the invoice up](issue.md#idempotency) and carry on. |
| `1500047` or `5070350` at the start of a two-month period | The new invoice number track (字軌) has not been set up |
| `5070450` when voiding | The invoice has an allowance. [Void the allowance first.](void-and-allowance.md#pitfalls) |
| `RtnCode` 2 from a lookup | There is no such invoice |
