---
title: 藍新金流
nav: 總覽
description: 藍新金流的 MPG 付款 API 與綠界有什麼不同：主機、端點、加密的 TradeInfo，以及付款結果通知的內容。
---

> 這幾頁是依據藍新金流的串接手冊寫成的。下一頁的加密與雜湊能完全重現手冊中的範例值，但這些請求尚未實際對藍新的伺服器送出過。請把欄位清單當作起點，並對照你從藍新商店後台取得的最新版手冊。
{: .warning}

藍新金流（NewebPay）把它代管的付款頁稱為 MPG，也就是「multi payment gateway」。整體流程與綠界相同：消費者的瀏覽器把簽好的訂單 POST 到藍新，消費者在那裡付款，藍新的伺服器再把結果通知你的伺服器。不同的是保護訊息的方式。

## 與綠界的比較 {#compared}

| | 綠界 | 藍新 |
| --- | --- | --- |
| 請求的保護方式 | 欄位以明文傳送，加上 [CheckMacValue](../ecpay/check-mac-value.md) 雜湊 | 欄位加密成 [`TradeInfo`](trade-info.md)，再加上密文的雜湊 `TradeSha` |
| 加密演算法 | 金流沒有加密 | AES-256-CBC |
| `HashKey` 與 `HashIV` 的長度 | 16 與 16 個字元 | 32 與 16 個字元 |
| 測試帳號 | 公開共用 | 需自行註冊 |
| 對通知的回應 | 文字 `1\|OK` | 任何 HTTP 200 回應 |
| 伺服器通知送到哪裡 | `ReturnURL` | `NotifyURL`。藍新的 `ReturnURL` 是消費者的瀏覽器返回的網址。 |

## 環境 {#environments}

| | 測試環境 | 正式環境 |
| --- | --- | --- |
| API 主機 | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| 商店後台網站 | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

藍新沒有公開共用的測試商店。請在測試網站註冊會員、開立商店，再從商店的 API 設定複製商店代號（以 `MS` 開頭）、`HashKey` 與 `HashIV`。註冊時需要台灣的手機號碼。詳細步驟請見[測試環境設定說明](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md)（英文）。

## API 端點 {#endpoints}

| 路徑 | 由誰呼叫 | 用途 |
| --- | --- | --- |
| `/MPG/mpg_gateway` | 消費者的瀏覽器 | 開始付款 |
| `/API/QueryTradeInfo` | 你的伺服器 | 查詢訂單狀態 |
| `/API/CreditCard/Cancel` | 你的伺服器 | 取消信用卡授權 |
| `/API/CreditCard/Close` | 你的伺服器 | 信用卡請款或退款 |

## 開始付款 {#checkout}

瀏覽器把一份有四個欄位的表單 POST 到 `/MPG/mpg_gateway`：

| 欄位 | 值 |
| --- | --- |
| `MerchantID` | 你的商店代號 |
| `TradeInfo` | 加密後的訂單。請見 [TradeInfo 與 TradeSha](trade-info.md)。 |
| `TradeSha` | `TradeInfo` 的雜湊 |
| `Version` | `2.0` |

訂單本身放在 `TradeInfo` 裡面，格式是經過 URL 編碼的查詢字串。每一筆訂單都需要的欄位：

| 欄位 | 規則 |
| --- | --- |
| `MerchantID` | 同樣是你的商店代號 |
| `RespondType` | `JSON`。它決定藍新回傳內容的格式。 |
| `TimeStamp` | 以秒為單位的 Unix 時間。誤差超過 120 秒的請求會被藍新拒絕。 |
| `Version` | `2.0` |
| `MerchantOrderNo` | 你的訂單編號。只能使用英文字母、數字與底線，最多 30 個字元，不可重複。 |
| `Amt` | 新台幣整數金額 |
| `ItemDesc` | 訂單的描述，最多 50 個字元 |
| `NotifyURL` | 藍新的伺服器會把結果 POST 到這個網址 |
| `ReturnURL` | 消費者付款後，瀏覽器會被導向這個網址 |

> `NotifyURL` 與 `ReturnURL` 絕對不要用同一個網址。前者由藍新的伺服器呼叫，後者由消費者的瀏覽器呼叫。兩者都帶有結果，共用同一個端點會把訂單處理兩次。
{: .warning}

## 付款結果通知 {#callback}

藍新的伺服器會把一份表單 POST 到你的 `NotifyURL`：

| 欄位 | 說明 |
| --- | --- |
| `Status` | 付款成功時為 `SUCCESS`，否則是錯誤代碼。 |
| `MerchantID` | 你的商店代號 |
| `TradeInfo` | 付款結果，加密方式與請求相同 |
| `TradeSha` | `TradeInfo` 的雜湊 |
| `Version` | API 版本 |

請依照以下順序處理：

1. 用收到的 `TradeInfo` 與你自己的金鑰、IV **重新計算 `TradeSha`**。如果不符，就停止處理。
2. **解密 `TradeInfo`。** `RespondType` 為 `JSON` 時，裡面是一個 JSON 物件，包含 `Status`、`Message`，以及帶有 `MerchantOrderNo`、`Amt`、`TradeNo`、`PaymentType` 與 `PayTime` 的 `Result`。
3. **以解密後的 `Status` 為準**，不要相信外面的那一個。只有加密的部分受到雜湊保護。
4. **比對 `Amt`** 與你預期的金額，並讓更新訂單的動作具有冪等性。
5. **回應 HTTP 200。**

## 查詢訂單 {#query}

`/API/QueryTradeInfo` 接受的是未加密的表單欄位：`MerchantID`、`Version` `1.3`、`RespondType`、`TimeStamp`、`MerchantOrderNo`、`Amt` 以及 `CheckValue`。它不使用 `TradeInfo`。雜湊是由固定順序的欄位組成，而且請求與回應使用的順序不同：

| | 要做 SHA-256 雜湊的字串（結果再轉成大寫） |
| --- | --- |
| 你送出的 `CheckValue` | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| 藍新回傳的 `CheckCode` | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

請注意，兩個字串都以 IV 開頭、以金鑰結尾，順序與 `TradeSha` 相反，而且兩者連金鑰與 IV 的名稱都不一樣。請先驗證 `CheckCode`，再採信回應的內容。
