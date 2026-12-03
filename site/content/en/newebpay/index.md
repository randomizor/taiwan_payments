---
title: NewebPay payments
nav: Overview
description: How NewebPay's MPG payment API differs from ECPay's. The hosts, the endpoints, the encrypted TradeInfo and what its callback looks like.
---

> These pages are written from NewebPay's integration manual. The encryption and hash on the next page reproduce the manual's sample values exactly, but the requests have not yet been run against NewebPay's servers. Treat field lists as a starting point, and check them against the current manual from your merchant back office.
{: .warning}

NewebPay (藍新金流) calls its hosted payment page MPG, for "multi payment gateway". The shape is the same as ECPay's: the customer's browser posts a signed order to NewebPay, the customer pays there, and NewebPay's server tells yours what happened. The way messages are protected is different.

## Compared with ECPay {#compared}

| | ECPay | NewebPay |
| --- | --- | --- |
| How a request is protected | Fields in the clear, with a [CheckMacValue](../ecpay/check-mac-value.md) hash | Fields encrypted into [`TradeInfo`](trade-info.md), with a `TradeSha` hash of the ciphertext |
| Cipher | None for payments | AES-256-CBC |
| `HashKey` and `HashIV` length | 16 and 16 characters | 32 and 16 characters |
| Test merchant | Public and shared | You register your own |
| Answer to a callback | The text `1\|OK` | Any HTTP 200 |
| Where the server callback goes | `ReturnURL` | `NotifyURL`. NewebPay's `ReturnURL` is where the customer's browser comes back. |

## Environments {#environments}

| | Testing | Production |
| --- | --- | --- |
| API host | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| Merchant site | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

There is no shared test merchant. Register a member account on the test site, create a store, and copy its merchant ID (it starts with `MS`), `HashKey` and `HashIV` from the store's API settings. The sites are in Chinese only, and registration expects a Taiwanese mobile number. [Sandbox setup](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md) walks through the steps.

## Endpoints {#endpoints}

| Path | Who calls it | Purpose |
| --- | --- | --- |
| `/MPG/mpg_gateway` | The customer's browser | Start a payment |
| `/API/QueryTradeInfo` | Your server | Ask for the state of an order |
| `/API/CreditCard/Cancel` | Your server | Cancel a card authorisation |
| `/API/CreditCard/Close` | Your server | Capture or refund a card payment |

## Starting a payment {#checkout}

The browser posts a form with four fields to `/MPG/mpg_gateway`:

| Field | Value |
| --- | --- |
| `MerchantID` | Your merchant ID |
| `TradeInfo` | The order, encrypted. See [TradeInfo and TradeSha](trade-info.md). |
| `TradeSha` | The hash of `TradeInfo` |
| `Version` | `2.0` |

The order itself goes inside `TradeInfo`, as a URL-encoded query string. The fields every order needs:

| Field | Rule |
| --- | --- |
| `MerchantID` | Your merchant ID, again |
| `RespondType` | `JSON`. It selects the format of what NewebPay sends back. |
| `TimeStamp` | Unix time in seconds. NewebPay refuses a request that is more than 120 seconds off. |
| `Version` | `2.0` |
| `MerchantOrderNo` | Your order number. Letters, digits and underscores, up to 30 characters, and unique. |
| `Amt` | Whole New Taiwan dollars |
| `ItemDesc` | A description of the order, up to 50 characters |
| `NotifyURL` | Where NewebPay's server posts the result |
| `ReturnURL` | Where the customer's browser is sent after paying |

> Never use the same address for `NotifyURL` and `ReturnURL`. One is called by NewebPay's server, and the other by the customer's browser. Both carry the result, and one endpoint would process the order twice.
{: .warning}

## The callback {#callback}

NewebPay's server posts a form to your `NotifyURL`:

| Field | Meaning |
| --- | --- |
| `Status` | `SUCCESS` when the payment worked. Otherwise an error code. |
| `MerchantID` | Your merchant ID |
| `TradeInfo` | The result, encrypted the same way as a request |
| `TradeSha` | The hash of `TradeInfo` |
| `Version` | The API version |

Handle it in this order:

1. **Recompute `TradeSha`** from the `TradeInfo` you received and your own key and IV. If it does not match, stop.
2. **Decrypt `TradeInfo`.** With `RespondType` `JSON` it holds a JSON object with `Status`, `Message` and a `Result` that carries `MerchantOrderNo`, `Amt`, `TradeNo`, `PaymentType` and `PayTime`.
3. **Trust the decrypted `Status`**, not the one outside. Only the encrypted part is protected by the hash.
4. **Compare `Amt`** with what you expected, and make the update idempotent.
5. **Answer with HTTP 200.**

## Querying an order {#query}

`/API/QueryTradeInfo` takes plain form fields: `MerchantID`, `Version` `1.3`, `RespondType`, `TimeStamp`, `MerchantOrderNo`, `Amt` and a `CheckValue`. It does not use `TradeInfo`. The hash is built from a fixed sequence of fields, and the request and the answer use different sequences:

| | String to hash with SHA-256, then uppercase |
| --- | --- |
| `CheckValue`, which you send | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| `CheckCode`, which NewebPay returns | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

Note that both start with the IV and end with the key, the reverse of `TradeSha`, and that the two do not even use the same names for them. Verify `CheckCode` before you believe the answer.
