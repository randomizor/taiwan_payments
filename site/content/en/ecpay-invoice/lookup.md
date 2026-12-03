---
title: Looking up and checking
description: How to fetch an ECPay e-invoice, check a buyer's mobile barcode or donation code before issuing, and get a printable copy.
---

## Looking up an invoice {#find}

`POST /B2CInvoice/GetIssue`, with one of two sets of fields inside [`Data`](encryption.md):

| To search by | Send |
| --- | --- |
| Your own reference | `MerchantID`, `RelateNumber` |
| The invoice number | `MerchantID`, `InvoiceNo`, `InvoiceDate` as `yyyy-MM-dd` |

{{example ecpay-invoice/find}}

The curl tab prints only the fields that matter most:

{{file ecpay-invoice/find.result.json}}

The full answer has about forty fields. The useful ones:

| Field | Chinese name | Meaning |
| --- | --- | --- |
| `IIS_Number` | 發票號碼 | The invoice number. |
| `IIS_Relate_Number` | 特店自訂編號 | Your reference. |
| `IIS_Sales_Amount` | 發票金額 | The invoice total. |
| `IIS_Create_Date` | 發票開立時間 | When it was issued, in Taiwan time. |
| `IIS_Invalid_Status` | 發票作廢狀態 | `1` when the invoice has been voided. |
| `IIS_Remain_Allowance_Amt` | 剩餘可折讓金額 | What can still be credited with an allowance. |
| `IIS_Upload_Status` | 發票上傳狀態 | `1` once the invoice has been reported to the Ministry of Finance. |
| `IIS_Identifier` | 買方統編 | The buyer's tax ID. On a consumer invoice ECPay sends ten zeros. |
| `IIS_Tax_Amount` | 稅金 | The tax portion. `0` on consumer invoices, where tax is not shown separately. |
| `IIS_Random_Number` | 隨機碼 | The four-digit code printed on the invoice. |
| `IIS_Award_Flag` | 中獎旗標 | The receipt lottery result. Empty before the draw, `0` no prize, `1` a prize, `X` not eligible. |
| `Items` | 商品 | The invoice lines. |

**An unknown invoice is not an error at the first level.** `TransCode` is still `1`. Inside `Data`, `RtnCode` is `2`, and every other field is null.

## Checking what the buyer typed {#check}

Two calls let you check a carrier or donation code at checkout, before you issue anything.

| Path | Send | Answer |
| --- | --- | --- |
| `/B2CInvoice/CheckBarcode` | `MerchantID`, `BarCode` | `IsExist` is `Y` when the mobile barcode is registered with the Ministry of Finance |
| `/B2CInvoice/CheckLoveCode` | `MerchantID`, `LoveCode` | `IsExist` is `Y` when the donation code belongs to a registered charity |

Check the format yourself first, and save the network call:

- A mobile barcode is 8 characters: `/` followed by 7 characters from `0-9`, `A-Z`, `+`, `-` and `.`.
- A donation code is 3 to 7 digits.

Both calls go through ECPay to the Ministry of Finance. When that service is down, ECPay answers with an error code such as `9000001`, not with `N`. Do not treat an outage as a typo. Most shops accept the value in that case and let issuing decide.

> The stage environment answers `Y` to every well-formed barcode and donation code.
{: .note}

## A printable copy {#print}

`POST /B2CInvoice/InvoicePrint` with `MerchantID`, `InvoiceNo`, `InvoiceDate` and `PrintStyle` `1` answers with `InvoiceHtml`, a link to ECPay's printable page for the invoice.

- It exists only for invoices issued with `Print` `1`. For the others ECPay answers with code `7`.
- The link expires. Fetch it when the buyer asks, and do not store it.
