---
title: ezPay e-invoices
nav: Overview
description: How ezPay's e-invoice API differs from ECPay's. The hosts, the endpoints, the encrypted PostData_, the fields of an invoice, the CheckCode of an answer, and where ezPay's manual and its servers disagree.
---

> These pages are written from ezPay's manuals `EZP_INVI_1.2.2` and `EZP_BDV_1.0.1`, and from what ezPay's own plugin and other integrations show about its servers. The encryption and hash on the next page reproduce the manuals' sample values exactly, but we have not yet run these requests against ezPay ourselves. Read [where the manual and ezPay differ](#drift), and check field lists against the current manual.
{: .warning}

ezPay (簡單付) is NewebPay's sister company, and its e-invoice platform is where most shops that take payments through NewebPay issue their uniform invoices (統一發票). It does the same job as [ECPay's e-invoice service](../ecpay-invoice/index.md): it assigns the invoice number, reports the invoice to the Ministry of Finance and notifies the buyer. Only your server talks to it. There is no callback.

If carriers, donation codes and tax IDs are new to you, read [Taiwan payments 101](../concepts.md) first.

## Compared with ECPay {#compared}

| | ECPay | ezPay |
| --- | --- | --- |
| Request body | JSON, with the fields encrypted into `Data` | A form with two fields, `MerchantID_` and [`PostData_`](post-data.md) |
| Cipher | AES-128-CBC, written as Base64 | AES-256-CBC, written as hexadecimal |
| `HashKey` and `HashIV` length | 16 and 16 characters | 32 and 16 characters |
| The answer | Encrypted, like the request | Readable JSON, with a `CheckCode` hash to verify |
| Test merchant | Public and shared | You register your own |
| The lines of an invoice | An array of objects | One field per column, with the lines joined by `\|` |
| A mobile barcode carrier | `CarrierType` `3` | `CarrierType` `0` |
| Line prices on a company's invoice | Tax included | Before tax |

## Environments {#environments}

| | Testing | Production |
| --- | --- | --- |
| API host and merchant site | `https://cinv.ezpay.com.tw` | `https://inv.ezpay.com.tw` |

There is no shared test merchant. Register a member account on the test site, create a store, and copy its merchant ID, `HashKey` and `HashIV`. ezPay reviews the account before the API answers, and the store needs an invoice number track (字軌) for the current two-month period before it can issue anything. A NewebPay account does not carry over, and neither do its keys. [Sandbox setup](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md#ezpay-register-a-test-merchant) walks through the steps.

## Endpoints {#endpoints}

Every call is a form POST from your server. Each API has a version of its own, which goes into the request as `Version`.

| Path | `Version` | Purpose |
| --- | --- | --- |
| `/Api/invoice_issue` | `1.5` | Issue an invoice, now or later |
| `/Api/invoice_touch_issue` | `1.0` | Issue an invoice that was held |
| `/Api/invoice_invalid` | `1.0` | Void an invoice |
| `/Api/allowance_issue` | `1.3` | Issue an allowance (折讓), which is a credit note |
| `/Api/allowance_touch_issue` | `1.0` | Confirm or cancel an allowance |
| `/Api/allowanceInvalid` | `1.0` | Void an allowance |
| `/Api/invoice_search` | `1.3` | Look an invoice up |
| `/Api_inv_application/checkBarCode` | `1.0` | Ask whether a mobile barcode exists |
| `/Api_inv_application/checkLoveCode` | `1.0` | Ask whether a donation code exists |

## The request {#request}

The form has two fields, and both names end in an underscore:

| Field | Value |
| --- | --- |
| `MerchantID_` | Your merchant ID |
| `PostData_` | Everything else, encrypted. See [PostData_ and CheckCode](post-data.md). |

Inside `PostData_` is a URL-encoded query string. Every call starts it with the same three fields:

| Field | Rule |
| --- | --- |
| `RespondType` | `JSON`. It selects the format of the answer. |
| `Version` | The version of the API being called, from the table above |
| `TimeStamp` | Unix time in seconds |

## Issuing an invoice {#issue}

The fields of `/Api/invoice_issue` that every invoice needs:

| Field | Rule |
| --- | --- |
| `MerchantOrderNo` | Your order number. Letters, digits and underscores, up to 20 characters, and unique. |
| `Status` | `1` issues the invoice now. `0` holds it until you trigger it. `3` issues it on the day in `CreateStatusTime`. |
| `Category` | `B2C` for a consumer, `B2B` for a company with a tax ID |
| `BuyerName` | The buyer's name. Required, for a consumer too. |
| `BuyerUBN` | The company's 8-digit tax ID, for `B2B` |
| `BuyerEmail` | Where ezPay sends the notice |
| `CarrierType` | `0` mobile barcode, `1` citizen digital certificate, `2` ezPay's own carrier. Empty for none. `B2C` only. |
| `CarrierNum` | The carrier's number. For ezPay's own carrier, any name of yours for the buyer, such as the email. |
| `LoveCode` | A donation code, in place of a carrier |
| `PrintFlag` | `Y` when the buyer gets paper. It must be `Y` for `B2B`, and for `B2C` with neither a carrier nor a donation code. |
| `TaxType` | `1` taxable, `2` zero-rated, `3` exempt, `9` mixed |
| `TaxRate` | `5` for taxable and mixed invoices, `0` otherwise |
| `Amt` | The sale before tax, in whole New Taiwan dollars |
| `TaxAmt` | The tax. A consumer's invoice states it too. |
| `TotalAmt` | What the buyer pays. It must equal `Amt` plus `TaxAmt`. |
| `ItemName` | The description of each line, up to 30 characters, joined by `\|` |
| `ItemCount` | The quantity of each line |
| `ItemUnit` | The unit of each line, such as `個` |
| `ItemPrice` | The unit price of each line. Tax included for `B2C`, before tax for `B2B`. |
| `ItemAmt` | The total of each line. It must equal `ItemCount` times `ItemPrice`. |

The five item fields are lists: the first value of each belongs to the first line, the second to the second, and so on. A `|` inside a name would shift every list, so remove it.

ezPay checks the arithmetic of what you send and nothing more. Working out `Amt` and `TaxAmt` is up to you: take the total the buyer pays, divide by 1.05 and round to get `Amt`, and the rest is `TaxAmt`.

## The answer {#answer}

Every API answers with the same envelope:

{{file ezpay/issue.response.json}}

Read it in three steps.

**First, `Status`.** `SUCCESS` means the call worked. Anything else is an error code, `Message` explains it in Chinese, and `Result` is empty:

{{file ezpay/error.response.json}}

**Then, `Result`.** It is a JSON document inside a string, so it has to be parsed a second time:

{{file ezpay/issue.result.json}}

**Then, `CheckCode`.** Recompute it from five of these fields and your keys, as [the next page](post-data.md#check-code) shows, and compare. A mismatch means the answer did not come from ezPay.

Store `InvoiceNumber` and `RandomNum`. Together with your order number and the total, they are what ezPay asks for when you void, credit or look up the invoice.

## The other calls {#other-calls}

| Call | Fields, beside the three every call has |
| --- | --- |
| Trigger a held invoice | `InvoiceTransNo` from the answer that held it, `MerchantOrderNo`, `TotalAmt` |
| Void an invoice | `InvoiceNumber`, `InvalidReason` |
| Issue an allowance | `InvoiceNo`, `MerchantOrderNo`, the five item fields, `ItemTaxAmt`, `TotalAmt`, and `Status` `1` to confirm it at once |
| Confirm or cancel an allowance | `AllowanceStatus` `C` or `D`, `AllowanceNo`, `MerchantOrderNo`, `TotalAmt` |
| Void an allowance | `AllowanceNo`, `InvalidReason` |
| Look an invoice up | `SearchType` `1` with `MerchantOrderNo` and `TotalAmt`, or `SearchType` `0` with `InvoiceNumber` and `RandomNum` |

An allowance prices its lines before tax and carries the tax of each line in `ItemTaxAmt`. Its `TotalAmt` is the sum of both. A lookup answers `INV20006` when there is no such invoice.

The two checks are wrapped differently. They send `Version` and `RespondType` beside `PostData_` instead of inside it, add a `CheckValue` hash of the request, and encrypt the `Result` of the answer. [The next page](post-data.md#checks) has the details.

## Where the manual and ezPay differ {#drift}

ezPay's manual and its servers do not always agree. The differences below come from ezPay's own WooCommerce plugin, from libraries whose test suites run against ezPay's test site, and from what their users have reported. We have not yet confirmed them against ezPay ourselves.

| Topic | The manual says | What integrations see |
| --- | --- | --- |
| Padding | Pad to a 32-byte block, or be refused with `KEY10002` | Ordinary padding to 16 bytes is in production use too. Pad to 32 when you send, and accept either when you read. |
| `BuyerName` | Required | An empty one is refused, on a consumer's invoice too. Integrations send `消費者` when they have no name. |
| `CarrierNum` | Run it through `rawurlencode()` before building the query string, which encodes it twice | ezPay's own plugin encodes it once, and so does a library tested against the test site |
| Line prices for `B2B` | Before tax, with each subtotal equal to quantity times price | A price before tax is seldom a whole number. Plugins in production send decimals. |
| `CheckCode` | Points every answer at one formula | Only the answers to issuing, triggering and looking up hold the five fields the formula needs |
| `Version` | `1.5` to issue | ezPay's own plugin still sends `1.4`. A version ezPay does not know is refused with `INV10013`. |
| Voiding | Refused with `LIB10009` until the invoice is uploaded, the morning after it is issued | Test suites void right after issuing on the test site |
| Error codes | A fixed list | `LIB10001` when no invoice number track is left, and `LIB10014` when the same invoice is voided twice within 24 hours |
| The two checks on the test site | Always answer no | One test suite got a yes for a real donation code |

The [taiwan_payments notes on ezPay](https://github.com/randomizor/taiwan_payments/blob/main/docs/ezpay-invoices.md) list more, with what the gem does about each.
