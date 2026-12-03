---
title: Card capture and refund
description: The ECPay call that captures or refunds a credit card payment, undoes a capture or releases an authorisation, and what could and could not be verified about it.
---

One endpoint handles everything that happens to a credit card payment after it was authorised: capturing it, refunding it, undoing a capture and releasing the authorisation. It applies to credit card payments only.

> This is the one part of the guide that has not been run to a successful result. A capture or refund needs a completed card payment, and that takes a person in a browser. The request format follows ECPay's documentation, and the refusal shown below is a real answer from the stage environment. Try a refund on a small real payment before you depend on it.
{: .warning}

## The request {#request}

| | |
| --- | --- |
| Method | `POST` |
| Stage | `https://payment-stage.ecpay.com.tw/CreditDetail/DoAction` |
| Production | `https://payment.ecpay.com.tw/CreditDetail/DoAction` |
| Body | `application/x-www-form-urlencoded` |

| Field | Rule |
| --- | --- |
| `MerchantID` | Your merchant ID. |
| `MerchantTradeNo` | Your order number. |
| `TradeNo` | ECPay's transaction number, from the callback or a query. |
| `Action` | What to do. See the table below. |
| `TotalAmount` | The amount to capture or refund, in whole New Taiwan dollars. |
| `CheckMacValue` | The [signature](check-mac-value.md) over the other fields. |

## Actions {#actions}

| `Action` | Chinese name | What it does |
| --- | --- | --- |
| `C` | 關帳 | Capture: collect the money for an authorised payment. Only needed when automatic capture is switched off for your merchant. |
| `R` | 退刷 | Refund part or all of a captured payment. |
| `E` | 取消關帳 | Undo a capture that has not been settled yet. |
| `N` | 放棄 | Release an authorisation that will never be captured. |

Most merchants are set up to capture automatically and only ever send `R`.

## Example {#example}

{{example ecpay/refund}}

## The answer {#response}

One line of `Name=Value` pairs. On the stage environment, a refund for a transaction that was never paid is refused like this:

{{file ecpay/refund.response.txt}}

`RtnCode=1` means the action was accepted. Anything else is a refusal, and `RtnMsg` says why. Here it says 訂單不存在, "the order does not exist". The answers seen on stage carry no `CheckMacValue`.

## Rules worth knowing {#rules}

- **Instalment and reward point payments can only be refunded in full.**
- **Partial refunds** send the amount to give back in `TotalAmount`, not the amount that remains.
- **ATM and convenience store payments cannot be refunded through this endpoint.** You arrange those refunds with the customer directly, usually by bank transfer.
- **A refund is not a void of the invoice.** If you issued an e-invoice for the sale, void it or issue an allowance as well. See [Voiding and allowances](../ecpay-invoice/void-and-allowance.md).
