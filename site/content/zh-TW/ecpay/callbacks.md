---
title: 付款結果通知
description: 綠界如何把付款結果通知你的伺服器：五個網址、欄位、綠界要求的回應，以及避免未付款訂單被標成已付款的檢查。
---

綠界會把付款結果 POST 到你建立結帳請求時指定的網址。在整個串接中，沒有什麼比正確處理這個請求更重要：這是唯一能證明消費者真的付了錢的依據。

## 五個網址 {#addresses}

| 欄位 | 由誰呼叫 | 用途 |
| --- | --- | --- |
| `ReturnURL` | 綠界的伺服器 | 付款結果。**真正重要的是這一個。** |
| `PaymentInfoURL` | 綠界的伺服器 | 取號結果：已產生的 ATM 虛擬帳號或超商代碼 |
| `OrderResultURL` | 消費者的瀏覽器，以表單 POST | 同一份付款結果，讓你顯示自己的結果頁 |
| `ClientRedirectURL` | 消費者的瀏覽器，以表單 POST | 同一份取號結果，讓你顯示自己的繳費資訊頁 |
| `ClientBackURL` | 消費者的瀏覽器，透過連結 | 沒有任何資料，只是一個「返回商店」的連結。 |

只能依據 `ReturnURL` 收到的通知把訂單標成已付款。瀏覽器不一定會回來，而一個連結什麼也證明不了。

每一個網址都必須能從公開網路連上，並使用 80 或 443 埠。

## 綠界送來的內容 {#fields}

一個 `POST` 請求，內容格式是 `application/x-www-form-urlencoded`。信用卡付款之後，會帶有以下欄位：

{{file ecpay/callback.fields.txt}}

| 欄位 | 中文名稱 | 說明 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的特店編號。 |
| `MerchantTradeNo` | 特店訂單編號 | 你送出的訂單編號。 |
| `StoreID` | 特店旗下店舖代號 | 你送出的店舖代號（如果有的話）。 |
| `RtnCode` | 交易狀態 | 結果。請見[下方說明](#rtn-code)。 |
| `RtnMsg` | 交易訊息 | 綠界對這個結果的說明訊息，通常是中文。 |
| `TradeNo` | 綠界的交易編號 | 綠界自己的交易編號。請存下來，退刷時會用到。 |
| `TradeAmt` | 交易金額 | 新台幣金額。 |
| `PaymentDate` | 付款時間 | 消費者付款的時間（台灣時間）。 |
| `PaymentType` | 付款方式 | 實際使用的付款方式（含細項），例如 `Credit_CreditCard` 或 `ATM_LAND`。 |
| `PaymentTypeChargeFee` | 交易手續費金額 | 綠界對這筆交易收取的手續費。 |
| `TradeDate` | 訂單成立時間 | 綠界建立這筆交易的時間。 |
| `SimulatePaid` | 是否為模擬付款 | 通知是由「模擬付款」按鈕送出時為 `1`。請見[下方說明](#simulate-paid)。 |
| `CustomField1` 到 `CustomField4` | 自訂名稱欄位 | 你在這些欄位送出的內容。 |
| `CheckMacValue` | 檢查碼 | [簽章](check-mac-value.md#verifying)。 |

如果結帳請求帶了 `NeedExtraPaidInfo=Y`，通知會多出一些欄位，其中有些欄位名稱是小寫的。它們和其他欄位一樣，都在簽章範圍內。

## 該回應什麼 {#answer}

回應 HTTP 200，內容是純文字，而且必須一字不差：

```
1|OK
```

除此之外的任何回應，綠界都會視為通知失敗，稍後再重送一次。HTML 錯誤頁、重新導向，或是 `1|OK` 後面多了換行與除錯訊息，都算在內。只要你已經把結果記錄下來，就回應 `1|OK`，付款失敗的通知與已經處理過的通知也一樣。

## 判讀結果 {#rtn-code}

| `RtnCode` | 說明 |
| --- | --- |
| `1` | 已付款。 |
| `2` | ATM 虛擬帳號取號成功，消費者尚未繳費。 |
| `10100073` | 超商代碼或超商條碼取號成功，消費者尚未繳費。 |
| 其他值 | 付款失敗，原因在 `RtnMsg`。請見[錯誤代碼](errors.md)。 |

## 模擬付款 {#simulate-paid}

綠界的廠商後台有一個「模擬付款」按鈕，測試環境有，正式環境也有。它會送出一筆帶有 `RtnCode=1` 與 `SimulatePaid=1` 的通知，實際上沒有任何金流。

> 只有在 `RtnCode` 是 `1` **而且** `SimulatePaid` 不是 `1` 的時候，訂單才算已付款。只檢查 `RtnCode` 的程式，會讓任何能按到這個按鈕的人免費拿到商品。
{: .warning}

## 安全的處理流程 {#handler}

1. **先驗證 `CheckMacValue`**，再讀取其他任何內容。如果不符，就回應錯誤狀態碼並停止處理。請見[驗證綠界送來的內容](check-mac-value.md#verifying)。
2. 用 `MerchantTradeNo` **找出訂單**。
3. **比對 `TradeAmt`** 與這筆訂單應收的金額。
4. **檢查訂單目前的狀態。** 同一筆通知可能送來不只一次，所以已付款的訂單要維持已付款，而且不能重複出貨。
5. **記錄結果**，包含 `TradeNo`。
6. **回應 `1|OK`。** 寄信與出貨請交給背景工作處理，綠界不會等太久。

用 Ruby 搭配 taiwan_payments gem 時，第 1 步與第 6 步寫起來像這樣：

{{example ecpay/receive}}

## 非即時的付款 {#payment-codes}

ATM、CVS 與 BARCODE 付款會收到兩筆通知：

1. 消費者一選定付款方式，`PaymentInfoURL` 就會收到繳費資訊。
2. 消費者繳費之後，`ReturnURL` 會收到結果，其中 `RtnCode=1`。

如果消費者一直沒有繳費，第二筆通知就不會送出。過了第一筆通知帶來的 `ExpireDate` 之後，請自行讓訂單過期。

`PaymentInfoURL` 收到的 ATM 通知：

{{file ecpay/callback_atm.fields.txt}}

`PaymentInfoURL` 收到的超商代碼通知：

{{file ecpay/callback_cvs.fields.txt}}

| 欄位 | 中文名稱 | 說明 |
| --- | --- | --- |
| `BankCode` | 繳費銀行代碼 | ATM：轉入帳號的銀行代碼。 |
| `vAccount` | 繳費虛擬帳號 | ATM：虛擬帳號。 |
| `PaymentNo` | 繳費代碼 | CVS：消費者在超商機台輸入的代碼。 |
| `Barcode1` 到 `Barcode3` | 條碼 | BARCODE：消費者在櫃檯出示的三段條碼。 |
| `ExpireDate` | 繳費期限 | 繳費期限。ATM 只有日期，其他則是日期加時間。 |

這些通知的驗證與回應方式都一樣：先檢查 `CheckMacValue`，再回應 `1|OK`。

## 瀏覽器帶回的付款結果 {#order-result-url}

設定 `OrderResultURL` 之後，綠界會在付款後透過消費者的瀏覽器，把結果 POST 到你的網站。有三個細節容易出問題：

- **這是跨站的 POST。** 對於來自其他網站的 POST，瀏覽器不會送出標記為 `SameSite=Lax` 的 cookie，而這正是大多數框架的預設值。所以在這一個請求裡，消費者看起來會像是登出了。
- **CSRF 防護會擋下它。** 這個請求沒有帶你網站的 token。請把這個端點排除在 CSRF 檢查之外，改以 `CheckMacValue` 驗證。
- **它不能當作你記錄付款的依據。** 驗證簽章之後，重新導向到這筆訂單的一般頁面。重新導向是從你自己的網站發出的 GET，所以 cookie 又會正常送出。把訂單標成已付款這件事，請留給 `ReturnURL`。

## 測試你的端點 {#testing}

以下範例會把綠界在信用卡付款後送出的相同欄位送到你的端點，並用公開的測試金鑰簽章。如果你的端點是用測試特店的金鑰驗證，就會回應 `1|OK`。

{{example ecpay/callback}}

把任何一個欄位改掉一個字元，再送一次，這次你的端點應該要拒絕。

## 一直沒收到通知時 {#missing}

網路會斷線，部署會重啟伺服器，通道也會關閉。只要訂單過了大約十分鐘還在等待，就[直接向綠界查詢](query.md)。
