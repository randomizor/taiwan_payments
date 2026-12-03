---
title: 藍新金流
nav: 總覽
description: 藍新金流的 MPG 付款 API 與綠界有什麼不同：主機、端點、加密的 TradeInfo、付款結果通知的內容，以及藍新的手冊與實際行為不一致的地方。
---

> 這幾頁是依據藍新金流的串接手冊（版本 `NDNF-1.2.6`），以及藍新官方外掛與其他串接專案所呈現的實際行為寫成的。下一頁的加密與雜湊能完全重現手冊中的範例值，但我們自己尚未實際對藍新送出過這些請求。請先讀[手冊與實際行為的差異](#drift)，並對照你從藍新商店後台取得的最新版手冊來確認欄位清單。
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
| 你的伺服器沒有成功回應通知時 | 之後會再送 | 再送三次，之後就不再送 |
| 伺服器通知送到哪裡 | `ReturnURL` | `NotifyURL`。藍新的 `ReturnURL` 是消費者的瀏覽器返回的網址。 |

## 環境 {#environments}

| | 測試環境 | 正式環境 |
| --- | --- | --- |
| API 主機 | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| 商店後台網站 | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

藍新沒有公開共用的測試商店。請在測試網站註冊會員、開立商店，再從商店的 API 設定複製商店代號（以 `MS` 開頭）、`HashKey` 與 `HashIV`。註冊時需要台灣的手機號碼。詳細步驟請見[測試環境設定說明](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md#newebpay-register-a-test-merchant)（英文）。

## API 端點 {#endpoints}

| 路徑 | 由誰呼叫 | 用途 |
| --- | --- | --- |
| `/MPG/mpg_gateway` | 消費者的瀏覽器 | 開始付款 |
| `/API/QueryTradeInfo` | 你的伺服器 | 查詢訂單狀態 |
| `/API/CreditCard/Cancel` | 你的伺服器 | 取消信用卡授權 |
| `/API/CreditCard/Close` | 你的伺服器 | 信用卡請款或退款 |
| `/API/EWallet/refund` | 你的伺服器 | 電子錢包退款 |

## 開始付款 {#checkout}

瀏覽器把一份有四個欄位的表單 POST 到 `/MPG/mpg_gateway`：

| 欄位 | 值 |
| --- | --- |
| `MerchantID` | 你的商店代號 |
| `TradeInfo` | 加密後的訂單。請見 [TradeInfo 與 TradeSha](trade-info.md)。 |
| `TradeSha` | `TradeInfo` 的雜湊 |
| `Version` | `2.3` |

這份表單必須由消費者的瀏覽器送出，並且是獨立的一頁。請求如果來自伺服器、經過 proxy，或放在 iframe 裡，藍新會回覆 `MPG02005`。

訂單本身放在 `TradeInfo` 裡面，格式是經過 URL 編碼的查詢字串。每一筆訂單都需要的欄位：

| 欄位 | 規則 |
| --- | --- |
| `MerchantID` | 同樣是你的商店代號 |
| `RespondType` | `JSON`。它決定藍新回傳內容的格式。 |
| `TimeStamp` | 以秒為單位的 Unix 時間。誤差超過 120 秒的請求會被藍新拒絕。 |
| `Version` | `2.3`，與外層相同 |
| `MerchantOrderNo` | 你的訂單編號。只能使用英文字母、數字與底線，最多 30 個字元，不可重複。即使那次交易沒有人付款，編號也算用過：再送一次會被拒絕，錯誤代碼是 `MPG03008`。 |
| `Amt` | 新台幣整數金額 |
| `ItemDesc` | 訂單的描述，最多 50 個字元 |
| `NotifyURL` | 藍新的伺服器會把結果 POST 到這個網址 |
| `ReturnURL` | 消費者付款後，瀏覽器會被導向這個網址 |

付款方式要一項一項開啟，做法是把 `CREDIT`、`WEBATM`、`VACC`、`CVS`、`BARCODE` 這類欄位設為 `1`。一個都不送的話，付款頁會列出商店在藍新後台啟用的所有付款方式。

> `NotifyURL` 與 `ReturnURL` 絕對不要用同一個網址。前者由藍新的伺服器呼叫，後者由消費者的瀏覽器呼叫。兩者都帶有結果，共用同一個端點會把訂單處理兩次。
{: .warning}

## 付款結果通知 {#callback}

藍新的伺服器會把一份表單 POST 到你的 `NotifyURL`：

| 欄位 | 說明 |
| --- | --- |
| `Status` | `SUCCESS` 或錯誤代碼。它只是 `TradeInfo` 裡面那一個的副本，不受雜湊保護。 |
| `MerchantID` | 你的商店代號 |
| `TradeInfo` | 付款結果，加密方式與請求相同 |
| `TradeSha` | `TradeInfo` 的雜湊 |
| `Version` | API 版本 |

請依照以下順序處理：

1. 用收到的 `TradeInfo` 與你自己的金鑰、IV **重新計算 `TradeSha`**。如果不符，就停止處理。
2. **解密 `TradeInfo`**，並且自己移除填充，做法請見[下一頁](trade-info.md#reading)的說明。`RespondType` 為 `JSON` 時，裡面是一個 JSON 物件，包含 `Status`、`Message`，以及帶有 `MerchantOrderNo`、`Amt`、`TradeNo`、`PaymentType` 與 `PayTime` 的 `Result`。
3. **以解密後的 `Status` 為準**，不要相信外面的那一個。只有加密的部分受到雜湊保護。
4. **確認錢真的進來了。** 付款完成時 `Status` 是 `SUCCESS`，但取得 ATM 虛擬帳號或超商代碼、還沒有人付款時，它也是同一個值。只有在 `Status` 為 `SUCCESS` 而且 `PayTime` 帶有時間時，才能把訂單視為已付款。先買後付的交易還需要 `TradeStatus` 為 `1`。
5. **比對 `Amt`** 與你預期的金額，並讓更新訂單的動作具有冪等性。
6. **回應 HTTP 200。** 回應的內容不重要。重新導向會被視為失敗。

通知沒有得到 200 回應時，藍新會再試三次、寄信通知商店，然後就完全放棄。觀察過這個行為的串接專案指出，這幾次重試彼此只隔幾秒，所以如果剛好碰上部署，通知就收不到了。遇到一直沒有付款的訂單，請主動向藍新查詢，做法見下一節。

## 查詢訂單 {#query}

`/API/QueryTradeInfo` 接受的是未加密的表單欄位：`MerchantID`、`Version` `1.3`、`RespondType`、`TimeStamp`、`MerchantOrderNo`、`Amt` 以及 `CheckValue`。它不使用 `TradeInfo`。雜湊是由固定順序的欄位組成，而且請求與回應使用的順序不同：

| | 要做 SHA-256 雜湊的字串（結果再轉成大寫） |
| --- | --- |
| 你送出的 `CheckValue` | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| 藍新回傳的 `CheckCode` | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

請注意，兩個字串都以 IV 開頭、以金鑰結尾，順序與 `TradeSha` 相反，而且兩者連金鑰與 IV 的名稱都不一樣。請先驗證 `CheckCode`，再採信回應的內容。

回應中的 `TradeStatus` 為 `0` 代表未付款，`1` 代表已付款，`2` 代表付款失敗，`3` 代表已取消，`6` 代表已退款。查詢藍新從未見過的訂單編號時，它會回覆 `TRA10021`；消費者根本沒有到達付款頁時，這是正常的。一小時內查詢不存在的編號太多次，藍新會回覆 `TRA10071`，並把商店的查詢功能鎖住四小時，所以只查詢消費者確實被導向藍新的訂單。

## 手冊與實際行為的差異 {#drift}

藍新的手冊與它的伺服器並不總是一致。以下的差異來自藍新官方的 WooCommerce 外掛，以及其他串接專案公開的通知內容與事故紀錄。我們自己尚未實際向藍新驗證過。

| 主題 | 手冊的說法 | 串接專案實際看到的情況 |
| --- | --- | --- |
| 填充 | AES-256-CBC 搭配 PKCS7 | 藍新送來的內容是以 32 個位元組為區塊填充的，官方外掛也是這樣做。大約一半的通知結尾有 17 到 32 個位元組的填充，函式庫的自動移除會拒絕。 |
| 已付款 | 付款成功時 `Status` 為 `SUCCESS` | 取得繳費代碼時也會收到 `SUCCESS`，但沒有 `PayTime` |
| `Status` | `SUCCESS` 或錯誤代碼 | 藍新的外掛還處理了 `CUSTOM`，用在取得繳費代碼的情況 |
| `ExpireTime` | `235959` | `23:59:59` |
| 查詢時未付款訂單的 `PayTime` | 沒有提到 | 是 `0000-00-00 00:00:00`，不是空值 |
| `Version` | 要求 `2.3`，較舊的版本會得到 `MPG02010`，但手冊的範例送的是 `2.0` | `2.0` 似乎仍被接受。請送 `2.3`。 |
| 電子錢包的名稱 | 一個章節寫 `EZPALIPAY` 與 `EZPWECHAT`，另一個章節寫 `EZALIPAY` 與 `EZWECHAT` | `PaymentType` 的兩種拼法都要接受 |
| 從你的伺服器送出的請求 | 沒有提到 | 對於好幾種 HTTP 函式庫預設的 `User-Agent`，藍新的網路邊緣會回覆 HTTP 403 與一頁 HTML。請改送你自己的名稱。 |

[taiwan_payments 的藍新金流說明](https://github.com/randomizor/taiwan_payments/blob/main/docs/newebpay-payments.md)（英文）列出了更多差異，以及這個 gem 對每一項的處理方式。
