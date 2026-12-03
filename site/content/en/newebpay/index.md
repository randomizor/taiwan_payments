---
title: NewebPay payments
nav: Overview
description: How NewebPay's MPG payment API differs from ECPay's. The hosts, the endpoints, the encrypted TradeInfo, what its callback looks like, and where NewebPay's manual and its servers disagree.
---

> These pages are written from NewebPay's integration manual, version `NDNF-1.2.6`, and from what NewebPay's own plugin and other integrations show about its servers. The encryption and hash on the next page reproduce the manual's sample values exactly, but we have not yet run these requests against NewebPay ourselves. Read [where the manual and NewebPay differ](#drift), and check field lists against the current manual from your merchant back office.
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
| A callback your server fails to answer | Sent again later | Sent again three times, then never |
| Where the server callback goes | `ReturnURL` | `NotifyURL`. NewebPay's `ReturnURL` is where the customer's browser comes back. |

## Environments {#environments}

| | Testing | Production |
| --- | --- | --- |
| API host | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| Merchant site | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

There is no shared test merchant. Register a member account on the test site, create a store, and copy its merchant ID (it starts with `MS`), `HashKey` and `HashIV` from the store's API settings. The sites are in Chinese only, and registration expects a Taiwanese mobile number. [Sandbox setup](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md#newebpay-register-a-test-merchant) walks through the steps.

## Endpoints {#endpoints}

| Path | Who calls it | Purpose |
| --- | --- | --- |
| `/MPG/mpg_gateway` | The customer's browser | Start a payment |
| `/API/QueryTradeInfo` | Your server | Ask for the state of an order |
| `/API/CreditCard/Cancel` | Your server | Cancel a card authorisation |
| `/API/CreditCard/Close` | Your server | Capture or refund a card payment |
| `/API/EWallet/refund` | Your server | Refund an e-wallet payment |

## Starting a payment {#checkout}

The browser posts a form with four fields to `/MPG/mpg_gateway`:

| Field | Value |
| --- | --- |
| `MerchantID` | Your merchant ID |
| `TradeInfo` | The order, encrypted. See [TradeInfo and TradeSha](trade-info.md). |
| `TradeSha` | The hash of `TradeInfo` |
| `Version` | `2.3` |

The form has to be submitted by the customer's browser, as a page of its own. NewebPay answers `MPG02005` when the request comes from a server, through a proxy or inside an iframe.

The order itself goes inside `TradeInfo`, as a URL-encoded query string. The fields every order needs:

| Field | Rule |
| --- | --- |
| `MerchantID` | Your merchant ID, again |
| `RespondType` | `JSON`. It selects the format of what NewebPay sends back. |
| `TimeStamp` | Unix time in seconds. NewebPay refuses a request that is more than 120 seconds off. |
| `Version` | `2.3`, the same as outside |
| `MerchantOrderNo` | Your order number. Letters, digits and underscores, up to 30 characters, and unique. A number is used up even by an attempt nobody paid for: sent again, it is refused with `MPG03008`. |
| `Amt` | Whole New Taiwan dollars |
| `ItemDesc` | A description of the order, up to 50 characters |
| `NotifyURL` | Where NewebPay's server posts the result |
| `ReturnURL` | Where the customer's browser is sent after paying |

Payment methods are switched on one at a time, with fields such as `CREDIT`, `WEBATM`, `VACC`, `CVS` and `BARCODE` set to `1`. Send none of them and the page offers every method that is switched on for the store in NewebPay's back office.

> Never use the same address for `NotifyURL` and `ReturnURL`. One is called by NewebPay's server, and the other by the customer's browser. Both carry the result, and one endpoint would process the order twice.
{: .warning}

## The callback {#callback}

NewebPay's server posts a form to your `NotifyURL`:

| Field | Meaning |
| --- | --- |
| `Status` | `SUCCESS` or an error code. A copy of the one inside `TradeInfo`, and not covered by the hash. |
| `MerchantID` | Your merchant ID |
| `TradeInfo` | The result, encrypted the same way as a request |
| `TradeSha` | The hash of `TradeInfo` |
| `Version` | The API version |

Handle it in this order:

1. **Recompute `TradeSha`** from the `TradeInfo` you received and your own key and IV. If it does not match, stop.
2. **Decrypt `TradeInfo`**, and take the padding off yourself, as [the next page](trade-info.md#reading) explains. With `RespondType` `JSON` it holds a JSON object with `Status`, `Message` and a `Result` that carries `MerchantOrderNo`, `Amt`, `TradeNo`, `PaymentType` and `PayTime`.
3. **Trust the decrypted `Status`**, not the one outside. Only the encrypted part is protected by the hash.
4. **Check that money moved.** `Status` is `SUCCESS` for a completed payment, and also when an ATM account or a convenience store code was issued and nothing has been paid yet. Count an order as paid only when `Status` is `SUCCESS` and `PayTime` holds a time. A buy now, pay later payment also needs `TradeStatus` `1`.
5. **Compare `Amt`** with what you expected, and make the update idempotent.
6. **Answer with HTTP 200.** The body does not matter. A redirect counts as a failure.

NewebPay tries a notification that was not answered with 200 three more times, emails the merchant, and then gives up for good. Integrations that have watched it report the retries arriving within seconds of each other, so a deploy at the wrong moment loses the notification. Ask NewebPay about any order that stays unpaid, as the next section shows.

## Querying an order {#query}

`/API/QueryTradeInfo` takes plain form fields: `MerchantID`, `Version` `1.3`, `RespondType`, `TimeStamp`, `MerchantOrderNo`, `Amt` and a `CheckValue`. It does not use `TradeInfo`. The hash is built from a fixed sequence of fields, and the request and the answer use different sequences:

| | String to hash with SHA-256, then uppercase |
| --- | --- |
| `CheckValue`, which you send | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| `CheckCode`, which NewebPay returns | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

Note that both start with the IV and end with the key, the reverse of `TradeSha`, and that the two do not even use the same names for them. Verify `CheckCode` before you believe the answer.

The answer's `TradeStatus` is `0` for unpaid, `1` for paid, `2` for failed, `3` for cancelled and `6` for refunded. NewebPay answers `TRA10021` for an order number it has never seen, which is normal when the customer never reached the payment page. Ask too often within an hour about numbers it does not know and it answers `TRA10071` and locks the merchant out of queries for four hours, so query only the orders whose customer was sent to NewebPay.

## Where the manual and NewebPay differ {#drift}

NewebPay's manual and its servers do not always agree. The differences below come from NewebPay's own WooCommerce plugin and from callbacks and incident reports that other integrations have published. We have not yet confirmed them against NewebPay ourselves.

| Topic | The manual says | What integrations see |
| --- | --- | --- |
| Padding | AES-256-CBC with PKCS7 | What NewebPay sends is padded to a 32-byte block, as its own plugin does. About half of all callbacks end in 17 to 32 bytes of padding, which a library's own unpadding rejects. |
| Paid | `Status` is `SUCCESS` when the payment worked | `SUCCESS` also arrives when a payment code was issued, with no `PayTime` |
| `Status` | `SUCCESS` or an error code | NewebPay's plugin also handles `CUSTOM`, for a payment code that was issued |
| `ExpireTime` | `235959` | `23:59:59` |
| `PayTime` of an unpaid order, in a query | Not mentioned | `0000-00-00 00:00:00`, not an empty value |
| `Version` | Asks for `2.3`, with `MPG02010` for older versions, while its samples send `2.0` | `2.0` still seems to be accepted. Send `2.3`. |
| Wallet names | `EZPALIPAY` and `EZPWECHAT` in one section, `EZALIPAY` and `EZWECHAT` in another | Accept both spellings in `PaymentType` |
| Requests from your server | Nothing | NewebPay's network edge answers HTTP 403, with an HTML page, to the default `User-Agent` of several HTTP libraries. Send one of your own. |

The [taiwan_payments notes on NewebPay](https://github.com/randomizor/taiwan_payments/blob/main/docs/newebpay-payments.md) list more, with what the gem does about each.
