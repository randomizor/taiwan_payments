---
title: Taiwan Payments Guide
nav: Overview
description: How ECPay, NewebPay and ezPay work on the wire. The requests, the signatures, the callbacks and the error codes, with examples you can run in any language.
---

Taiwan's payment providers document their APIs in Chinese, publish sample code for only a few languages, and sign every message with a hash key and IV scheme that is easy to get almost right. This guide explains the protocols themselves, so you can integrate from PHP, Node.js, Python, Go, Ruby or anything else that can make an HTTP request.

## What is in the guide {#contents}

{{cards}}

## How the pieces fit {#flow}

Every online shop in Taiwan ends up building the same loop:

1. Your server builds an order and **signs** it with the keys the provider gave you.
2. The customer's browser posts the signed order to the provider's payment page, and the customer pays there.
3. The provider's server calls yours with the result. You **verify** the signature, record the payment and answer with the exact text the provider expects.
4. You issue an **e-invoice** (電子發票) for the sale, which the provider reports to the Ministry of Finance.

Steps 1 and 3 are where integrations break. A signature that is one character off is rejected with no hint about why, and a callback that is not verified lets anyone mark an order as paid. Most of this guide is about getting those two steps exactly right.

## Examples you can run {#examples}

Code on this site is not typed into the pages. Each example is a file in the repository that is run by the test suite, either against a test vector the provider publishes or against the provider's test environment.

- The **curl** and **Shell** tabs need only `bash`, `curl`, `jq` and `openssl`.
- The **Ruby** tabs use the [taiwan_payments](https://github.com/randomizor/taiwan_payments) gem.
- The signing and encryption steps also come in **PHP**, **Node.js**, **Python** and **Go**.

ECPay publishes test merchants that anyone may use, so the ECPay examples work as they are. There is nothing to sign up for.

## What has been verified {#verified}

| Section | How it was checked |
| --- | --- |
| ECPay payments | Run against ECPay's stage environment. A successful card capture or refund is the exception, because it needs a person to complete a card payment in a browser first. |
| ECPay e-invoices | Run against ECPay's stage environment: issue, look up, allowance and void. |
| NewebPay | The encryption and hash match the sample values in NewebPay's manual, and every example decrypts the callback the manual prints. The requests have not yet been run against NewebPay. |
| ezPay e-invoices | The encryption and hashes match the sample values in ezPay's manuals. The requests have not yet been run against ezPay. |

## New to payments in Taiwan? {#new}

Start with [Taiwan payments 101](concepts.md). It explains convenience store payment codes, virtual bank accounts, uniform invoices, carriers, donation codes and company tax IDs, which are the ideas behind most of the fields you are about to meet.

> This is an independent, open-source guide. It is not affiliated with ECPay, NewebPay or ezPay, and it is not tax or legal advice. The providers' own documents are the final word. The [Libraries](libraries.md) page links to them.
{: .note}
