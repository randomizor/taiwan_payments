---
title: Voiding and allowances
description: How to cancel an ECPay e-invoice completely, credit part of it with an allowance, and undo an allowance.
---

An issued invoice is a tax record, so you cannot edit it. There are two ways to correct one:

- **Void** it (作廢) when the whole sale is cancelled. The invoice stops counting.
- Issue an **allowance** (折讓) to credit part of it. The invoice stays valid for a smaller amount. This is what a partial refund needs.

Invoices are reported in two-month periods. Once the period of an invoice has been filed, voiding is no longer the right tool, and an allowance is used even for the full amount.

## Voiding an invoice {#void}

`POST /B2CInvoice/Invalid`, with these fields inside [`Data`](encryption.md):

| Field | Chinese name | Rule |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your e-invoice merchant ID. |
| `InvoiceNo` | 發票號碼 | The invoice number, two letters and eight digits. |
| `InvoiceDate` | 發票開立日期 | The day it was issued in Taiwan time, as `yyyy-MM-dd`. |
| `Reason` | 作廢原因 | Why, in up to 20 characters. |

{{example ecpay-invoice/void}}

Voiding an invoice a second time is refused with code `5070453`.

## Issuing an allowance {#allowance}

`POST /B2CInvoice/Allowance`:

| Field | Chinese name | Rule |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your e-invoice merchant ID. |
| `InvoiceNo` | 發票號碼 | The invoice to credit. |
| `InvoiceDate` | 發票開立日期 | The day it was issued, as `yyyy-MM-dd`. |
| `AllowanceNotify` | 通知類別 | How to tell the buyer: `E` email, `S` SMS, `A` both, `N` no notice. |
| `NotifyMail` | 通知電子信箱 | The email address, with `E` or `A`. |
| `NotifyPhone` | 通知手機號碼 | The mobile number, with `S` or `A`. |
| `AllowanceAmount` | 折讓單總金額 | The total being credited, tax included. |
| `Items` | 商品 | The lines being credited, in the [same shape](issue.md#items) as on an invoice. |

{{example ecpay-invoice/allowance}}

The decrypted answer:

{{file ecpay-invoice/allowance.result.json}}

Store `IA_Allow_No`. You need it to void the allowance. `IA_Remain_Allowance_Amt` is what can still be credited against the invoice.

## Voiding an allowance {#void-allowance}

`POST /B2CInvoice/AllowanceInvalid`:

| Field | Chinese name | Rule |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your e-invoice merchant ID. |
| `InvoiceNo` | 發票號碼 | The invoice the allowance belongs to. |
| `AllowanceNo` | 折讓編號 | The `IA_Allow_No` you stored. |
| `Reason` | 作廢原因 | Why, in up to 20 characters. |

## Things that go wrong {#pitfalls}

- **Voiding an invoice that has allowances.** ECPay refuses with code `5070450`. Void every allowance first, then the invoice.
- **Crediting more than is left.** The allowances on an invoice cannot add up to more than its total. Check `IA_Remain_Allowance_Amt`, or `IIS_Remain_Allowance_Amt` from a [lookup](lookup.md).
- **The wrong date.** `InvoiceDate` is the calendar day in Taiwan. An invoice issued at 00:30 Taiwan time belongs to the previous day in UTC.
- **A reason that is too long.** `Reason` is limited to 20 characters.
- **Forgetting the money.** Voiding an invoice or issuing an allowance does not refund the payment. See [Card capture and refund](../ecpay/card-actions.md).
