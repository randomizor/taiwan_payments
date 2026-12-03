---
title: 查詢訂單
description: 如何向綠界查詢訂單目前的狀態、讀取純文字的回應，並驗證它的簽章。
---

查詢是拿你的訂單編號去問綠界，它那邊記錄的狀態是什麼。沒收到通知的訂單，就用它來核對。這是伺服器對伺服器的呼叫。

## 請求 {#request}

| | |
| --- | --- |
| 方法 | `POST` |
| 測試環境 | `https://payment-stage.ecpay.com.tw/Cashier/QueryTradeInfo/V5` |
| 正式環境 | `https://payment.ecpay.com.tw/Cashier/QueryTradeInfo/V5` |
| 內容格式 | `application/x-www-form-urlencoded` |

| 欄位 | 規則 |
| --- | --- |
| `MerchantID` | 你的特店編號。 |
| `MerchantTradeNo` | 要查詢的訂單編號。 |
| `TimeStamp` | 目前的 Unix 時間，單位是秒。超過 3 分鐘的請求會被綠界拒絕。 |
| `CheckMacValue` | 由另外三個欄位算出的[簽章](check-mac-value.md)。 |

## 範例 {#example}

請傳入[結帳範例](checkout.md#example)產生的訂單編號。

{{example ecpay/query}}

## 回應 {#response}

回應內容只有一行，是以 `&` 串接的 `Name=Value` 組合。以下是消費者已經開啟付款頁、但尚未付款的訂單所得到的回應：

{{file ecpay/query.response.txt}}

| 欄位 | 中文名稱 | 說明 |
| --- | --- | --- |
| `TradeStatus` | 交易狀態 | `0` 未付款，`1` 已付款。其他值都是失敗代碼。請見[錯誤代碼](errors.md)。 |
| `TradeNo` | 綠界的交易編號 | 綠界的交易編號。查詢本身失敗時為空白。 |
| `TradeAmt` | 交易金額 | 新台幣金額。 |
| `PaymentDate` | 付款時間 | 消費者付款的時間。付款之前為空白。 |
| `PaymentType` | 付款方式 | 使用的付款方式。消費者選定之前為空白。 |
| `TradeDate` | 訂單成立時間 | 綠界建立這筆交易的時間。 |
| `PaymentTypeChargeFee` | 交易手續費金額 | 綠界對這筆交易收取的手續費。 |
| `HandlingCharge` | 手續費合計 | 手續費的總額。 |
| `ItemName` | 商品名稱 | 你送出的商品名稱。 |
| `CustomField1` 到 `CustomField4` | 自訂名稱欄位 | 你在這些欄位送出的內容。 |
| `CheckMacValue` | 檢查碼 | 由回應內容其餘部分算出的簽章。 |

## 安全地讀取回應 {#reading}

**值沒有經過 URL 編碼。** 上面的範例裡，空白就是原樣出現。如果商品名稱裡有 `&` 或 `=`，就無法確定該怎麼把這一行拆成欄位。請只讀取你需要的欄位，例如 `TradeStatus`、`TradeNo` 與 `TradeAmt`，這些欄位絕不會包含那些字元；至於自由輸入的文字欄位，不要相信它們的邊界。

**用原始的回應內容驗證簽章。** 欄位已經照簽章的順序排好。取出 `&CheckMacValue=` 之前的全部內容，前面加上 `HashKey=...&`，後面加上 `&HashIV=...`，然後照一般流程做 URL 編碼、轉小寫、雜湊。請見[驗證綠界送來的內容](check-mac-value.md#verifying)。

**失敗時 `TradeNo` 是空白的。** 綠界無法回答這個查詢時，仍然會回應 HTTP 200，格式也相同，原因則放在 `TradeStatus`：

| `TradeStatus` | `TradeNo` | 說明 |
| --- | --- | --- |
| `10200047` | 空白 | 綠界查無此訂單。如果消費者根本沒有進到付款頁，這是正常的。 |
| `10200073` | 空白 | 你的 `CheckMacValue` 不正確。 |
| `10200084` | 空白 | 你的 `TimeStamp` 已經是 3 分鐘以前的時間。請檢查伺服器的時間。 |

金鑰錯誤時，你也無法驗證回應。所以請先看 `TradeStatus` 與 `TradeNo`：失敗就當作失敗處理，不必要求簽章相符。只有表示訂單存在的回應，才需要先通過驗證，再據以處理。

## 常見錯誤 {#pitfalls}

- **輪詢。** 特店查詢得太頻繁時，綠界會回應 HTTP 403，而且會持續拒絕一段時間。每一筆等待中的訂單，在大約十分鐘後查詢一次就好，各次呼叫之間也要隔開。
- **用查詢取代通知。** 通知才是主要的依據，查詢只是最後一道保險。
- **伺服器時間變慢。** `TimeStamp` 比綠界的時間慢超過 3 分鐘就會被拒絕，比綠界快則不會。請讓伺服器的時間保持同步。
