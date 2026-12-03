---
title: Issuing an invoice
description: The fields of an ECPay e-invoice, how to say where the buyer's copy goes, a runnable example, and how to issue safely when a request times out.
---

## The request {#request}

`POST /B2CInvoice/Issue`, with these fields inside the encrypted [`Data`](encryption.md):

{{file ecpay-invoice/issue.data.json}}

## Fields {#fields}

| Field | Chinese name | Rule |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your e-invoice merchant ID, again. It appears both in the envelope and inside `Data`. |
| `RelateNumber` | 特店自訂編號 | Your unique reference for the invoice, up to 50 characters. Usually the order number. |
| `CustomerIdentifier` | 統一編號 | The buyer's 8-digit company tax ID. Leave it out for a consumer. |
| `CustomerName` | 客戶名稱 | The buyer's name. Required on a printed invoice. |
| `CustomerAddr` | 客戶地址 | The buyer's address. Required on a printed invoice. |
| `CustomerEmail` | 客戶電子信箱 | ECPay sends the invoice notice here. Either this or `CustomerPhone` is required. |
| `CustomerPhone` | 客戶手機號碼 | The buyer's mobile number, digits only. |
| `Print` | 列印註記 | `1` when the buyer gets a paper invoice, otherwise `0`. |
| `Donation` | 捐贈註記 | `1` when the invoice is donated to a charity, otherwise `0`. |
| `LoveCode` | 捐贈碼 | The charity's donation code, 3 to 7 digits. Only with `Donation` `1`. |
| `CarrierType` | 載具類別 | Where a paperless invoice is kept. See [the next section](#buyer). |
| `CarrierNum` | 載具編號 | The carrier's number. Empty for ECPay's member carrier. |
| `TaxType` | 課稅類別 | `1` taxable, `2` zero-rated, `3` exempt, `9` mixed. |
| `ClearanceMark` | 通關方式 | Zero-rated sales only. `1` did not go through customs, `2` went through customs. |
| `ZeroTaxRateReason` | 零稅率原因 | Zero-rated sales only. The statutory reason, a code from `71` to `79`. |
| `SalesAmount` | 發票總金額 | The invoice total in New Taiwan dollars, tax included. |
| `InvoiceRemark` | 發票備註 | A note printed on the invoice. |
| `InvType` | 字軌類別 | `07` for general tax, which is nearly everyone. `08` for special tax. |
| `vat` | 商品單價是否含稅 | `1` when item prices include tax. |
| `Items` | 商品 | The invoice lines. See [below](#items). |

## Where the buyer's copy goes {#buyer}

Every invoice goes to exactly one place. Ask the buyer at checkout, and set the fields to match:

| The buyer wants | `Print` | `Donation` | `CarrierType` | `CarrierNum` | Also |
| --- | --- | --- | --- | --- | --- |
| Nothing special. ECPay keeps it and emails the buyer. | `0` | `0` | `1` | empty | |
| To keep it under their mobile barcode | `0` | `0` | `3` | The barcode, such as `/ABC+123` | |
| To keep it under their citizen digital certificate | `0` | `0` | `2` | Two letters and 14 digits | |
| To donate it to a charity | `0` | `1` | empty | empty | `LoveCode` |
| A paper invoice | `1` | `0` | empty | empty | `CustomerName`, `CustomerAddr` |
| A company invoice, on paper | `1` | `0` | empty | empty | `CustomerIdentifier`, `CustomerName`, `CustomerAddr` |
| A company invoice, to a mobile barcode | `0` | `0` | `3` | The barcode | `CustomerIdentifier` |

ECPay refuses combinations that make no sense: a donated invoice with a tax ID, a printed invoice that also has a carrier, or an invoice with a tax ID that has neither a carrier nor `Print` `1`.

## Items {#items}

| Field | Chinese name | Rule |
| --- | --- | --- |
| `ItemSeq` | 商品序號 | The line number, starting at 1. |
| `ItemName` | 商品名稱 | The description. |
| `ItemCount` | 商品數量 | The quantity. |
| `ItemWord` | 商品單位 | The unit, up to 6 characters. 式 is the customary catch-all. |
| `ItemPrice` | 商品單價 | The unit price, tax included when `vat` is `1`. May be negative for a discount line. |
| `ItemTaxType` | 商品課稅別 | The line's tax type. It only differs between lines when `TaxType` is `9`. |
| `ItemAmount` | 商品合計 | The line total: `ItemCount` times `ItemPrice`. |

`SalesAmount` must equal the sum of every `ItemAmount`, rounded to a whole dollar. ECPay checks this and answers with code `5000022` when it does not add up.

## Example {#example}

Both tabs issue an invoice for NT$1,050 on the stage environment.

{{example ecpay-invoice/issue}}

The decrypted answer:

{{file ecpay-invoice/issue.result.json}}

Store `InvoiceNo` and the date part of `InvoiceDate`. Every later operation on the invoice needs both. `RandomNumber` is the four-digit code printed on the invoice.

## Issuing exactly once {#idempotency}

ECPay refuses a second invoice with the same `RelateNumber`, with code `5070357`. That makes `RelateNumber` a safe idempotency key:

1. Use one `RelateNumber` per sale, and never generate a new one for a retry.
2. If the request times out, [look the invoice up](lookup.md) by `RelateNumber` before trying again.
3. Treat `5070357` as "already issued", and fetch the existing invoice.

## Issuing later {#later}

`POST /B2CInvoice/DelayIssue` takes the same fields plus a few more, and creates the invoice later:

| Field | Rule |
| --- | --- |
| `DelayFlag` | `1` issues automatically after `DelayDay` days. `2` holds the invoice until you trigger it. |
| `DelayDay` | Days to wait, from 1 to 15. `0` with `DelayFlag` `2`. |
| `Tsr` | Your handle for the pending invoice, up to 30 characters. |
| `PayType` | Always `2`. |
| `PayAct` | Always `ECPAY`. |
| `NotifyURL` | Optional. ECPay posts here once the invoice has been issued. |

`POST /B2CInvoice/TriggerIssue` with `Tsr` and `PayType` `2` issues a held invoice. The answer does not contain the invoice number. Fetch it with a [lookup](lookup.md) by `RelateNumber`.

This is useful when the invoice should wait for shipping or for a return period to end.

## Things that go wrong {#pitfalls}

- **No way to reach the buyer.** `CustomerEmail` and `CustomerPhone` cannot both be empty. Code `1200024`.
- **A tax ID with nowhere to send the invoice.** A company invoice needs a carrier or `Print` `1`. Code `5000028`.
- **A tax ID that fails its checksum.** Check it before you call. Code `5000034`.
- **Invoice numbers running out.** Invoice numbers come from a number track (字軌) that the tax office allots for each two-month period. If none is set up for the current period, or it is used up, ECPay answers `1500047` or `5070350`.
- **Zero-rated sales without a reason.** From 2026 the Ministry of Finance requires `ZeroTaxRateReason` on zero-rated invoices. The stage environment currently accepts one without it. Send it anyway.
