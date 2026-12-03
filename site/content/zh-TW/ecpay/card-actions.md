---
title: 信用卡關帳與退刷
description: 對信用卡交易進行關帳、退刷、取消關帳或放棄授權的綠界 API，以及其中哪些部分已經驗證、哪些還無法驗證。
---

信用卡交易在授權之後的所有動作，都由同一個端點處理：關帳（請款）、退刷（退款）、取消關帳，以及放棄授權。它只適用於信用卡付款。

> 整份指南中，只有這一部分沒有實際執行到成功的結果。關帳或退刷需要一筆已完成的刷卡交易，而那必須有人在瀏覽器中操作。請求格式依照綠界的文件，下方的拒絕回應則是測試環境實際回傳的內容。正式採用之前，請先用一筆小額的真實交易試一次退刷。
{: .warning}

## 請求 {#request}

| | |
| --- | --- |
| 方法 | `POST` |
| 測試環境 | `https://payment-stage.ecpay.com.tw/CreditDetail/DoAction` |
| 正式環境 | `https://payment.ecpay.com.tw/CreditDetail/DoAction` |
| 內容格式 | `application/x-www-form-urlencoded` |

| 欄位 | 規則 |
| --- | --- |
| `MerchantID` | 你的特店編號。 |
| `MerchantTradeNo` | 你的訂單編號。 |
| `TradeNo` | 綠界的交易編號，來自通知或查詢。 |
| `Action` | 要執行的動作。請見下表。 |
| `TotalAmount` | 要關帳或退刷的金額，新台幣整數。 |
| `CheckMacValue` | 由其他欄位算出的[簽章](check-mac-value.md)。 |

## 動作 {#actions}

| `Action` | 中文名稱 | 作用 |
| --- | --- | --- |
| `C` | 關帳 | 請款（capture）：向銀行請領一筆已授權交易的款項。只有在你的特店關閉自動關帳時才需要。 |
| `R` | 退刷 | 對已關帳的交易退還部分或全部金額。 |
| `E` | 取消關帳 | 取消一筆尚未完成結算的關帳。 |
| `N` | 放棄 | 釋放一筆不會再請款的授權。 |

大多數特店都設定為自動關帳，實際上只會送出 `R`。

## 範例 {#example}

{{example ecpay/refund}}

## 回應 {#response}

回應是一行 `Name=Value` 組合。在測試環境中，對一筆從未付款的交易退刷，會像這樣被拒絕：

{{file ecpay/refund.response.txt}}

`RtnCode=1` 表示動作已被接受。其他值都代表被拒絕，原因在 `RtnMsg`，這裡的訊息是「訂單不存在」。在測試環境看到的回應都沒有帶 `CheckMacValue`。

## 值得知道的規則 {#rules}

- **分期與紅利折抵的交易只能全額退刷。**
- **部分退刷**時，`TotalAmount` 填的是要退還的金額，不是退刷後剩下的金額。
- **ATM 與超商付款無法透過這個端點退款。** 這類退款要直接與消費者處理，通常是用銀行轉帳。
- **退刷不等於作廢發票。** 如果這筆交易已經開立電子發票，還要另外作廢發票或開立折讓單。請見[作廢與折讓](../ecpay-invoice/void-and-allowance.md)。
