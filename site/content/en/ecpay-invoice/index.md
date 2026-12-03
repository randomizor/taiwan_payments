---
title: ECPay e-invoices
nav: Overview
description: How ECPay's B2C e-invoice API is put together. The hosts, the endpoints, the test merchant, and the encrypted JSON envelope every call uses.
---

Every sale in Taiwan needs a uniform invoice (統一發票). ECPay's e-invoice service issues them for you and reports them to the Ministry of Finance. Its B2C API covers invoices for consumers and invoices that carry a buyer's company tax ID, which is everything an online shop issues.

If carriers, donation codes and tax IDs are new to you, read [Taiwan payments 101](../concepts.md) first. The API makes little sense without them.

## Not the payment API {#different}

The e-invoice product shares nothing with [ECPay payments](../ecpay/index.md) except the company name:

| | Payments | E-invoices |
| --- | --- | --- |
| Merchant ID and keys | One set | A different set |
| Request body | Form fields | JSON |
| Protection | [CheckMacValue](../ecpay/check-mac-value.md) signature | [AES encryption](encryption.md) |
| Who starts the call | Browser and server | Server only |

Using the payment keys here is the most common mistake. ECPay answers it with `TransCode` 110.

## Environments {#environments}

| | Stage (testing) | Production |
| --- | --- | --- |
| Host | `https://einvoice-stage.ecpay.com.tw` | `https://einvoice.ecpay.com.tw` |
| Credentials | The public test merchant below | Your own, from the back office |

ECPay publishes a test merchant for the stage environment. These values come from ECPay's documentation and are not secrets:

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `2000132` | `ejCk326UnaZWKisg` | `q9jcZX8Ib9LM8wYk` |

> The stage environment is shared by every developer integrating with ECPay. Do not send it real customer data.
{: .warning}

## Endpoints {#endpoints}

Every call is a `POST` with a JSON body to one of these paths.

| Path | Purpose | Page |
| --- | --- | --- |
| `/B2CInvoice/Issue` | Issue an invoice now | [Issuing an invoice](issue.md) |
| `/B2CInvoice/DelayIssue` | Schedule an invoice, or hold it until triggered | [Issuing an invoice](issue.md#later) |
| `/B2CInvoice/TriggerIssue` | Issue a held invoice | [Issuing an invoice](issue.md#later) |
| `/B2CInvoice/Invalid` | Void an invoice | [Voiding and allowances](void-and-allowance.md) |
| `/B2CInvoice/Allowance` | Credit part of an invoice | [Voiding and allowances](void-and-allowance.md#allowance) |
| `/B2CInvoice/AllowanceInvalid` | Void an allowance | [Voiding and allowances](void-and-allowance.md#void-allowance) |
| `/B2CInvoice/GetIssue` | Look up an invoice | [Looking up and checking](lookup.md) |
| `/B2CInvoice/CheckBarcode` | Check a mobile barcode | [Looking up and checking](lookup.md#check) |
| `/B2CInvoice/CheckLoveCode` | Check a donation code | [Looking up and checking](lookup.md#check) |
| `/B2CInvoice/InvoicePrint` | Get a link to a printable invoice | [Looking up and checking](lookup.md#print) |

## Rules every call follows {#rules}

- **The body is a JSON envelope.** It holds your merchant ID, a timestamp and one encrypted string named `Data`. The real request fields are inside `Data`. See [Encrypting Data](encryption.md).
- **The timestamp expires.** `RqHeader.Timestamp` is Unix time in seconds, and ECPay refuses a request whose timestamp is more than 10 minutes from its own clock, early or late.
- **Success has two levels.** `TransCode` tells you whether ECPay could read the envelope. `RtnCode`, inside the decrypted `Data`, tells you whether the operation worked. Both must be `1`.
- **Amounts are New Taiwan dollars with tax included.** Consumer prices in Taiwan are quoted with the 5% business tax already in them, and the examples in this guide send prices the same way.
- **Dates are Taiwan time** (UTC+8).

## Field names {#fields}

The [ECPay e-invoice glossary](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-invoice.md) lists every field with its Chinese name and a plain explanation.
