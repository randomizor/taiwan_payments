---
title: 建立結帳請求
description: 消費者的瀏覽器為了開始付款而 POST 到綠界的表單：必填欄位、付款方式、可執行的範例，以及會讓訂單被拒絕的常見錯誤。
---

結帳請求是一份由消費者的瀏覽器 POST 到綠界的 HTML 表單。綠界的回應就是它的付款頁，所以這個請求不能由你的伺服器發出。你的伺服器要做的是組出欄位、加上簽章，並輸出一份會自動送出的表單。

## 請求 {#request}

| | |
| --- | --- |
| 方法 | `POST`，由瀏覽器送出 |
| 測試環境 | `https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| 正式環境 | `https://payment.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| 內容格式 | `application/x-www-form-urlencoded` |
| 回應 | 綠界的付款頁（HTML） |

## 必填欄位 {#required}

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的特店編號。 |
| `MerchantTradeNo` | 特店訂單編號 | 你的訂單編號。1 到 20 碼英數字，不可重複。只要是綠界看過的編號就會被拒絕，即使那一次沒有成功也一樣。 |
| `MerchantTradeDate` | 特店交易時間 | 訂單建立的時間，使用台灣時間，格式為 `yyyy/MM/dd HH:mm:ss`。 |
| `PaymentType` | 交易類型 | 固定為 `aio`。 |
| `TotalAmount` | 交易金額 | 新台幣整數金額，不含小數點。 |
| `TradeDesc` | 交易描述 | 訂單的描述。長度上限是 200 個字元。保險起見請以位元組計算：一個中文字佔三個位元組。 |
| `ItemName` | 商品名稱 | 顯示在付款頁上的商品名稱。長度上限是 400 個字元，計算方式相同。多項商品以 `#` 分隔。 |
| `ReturnURL` | 付款完成通知回傳網址 | 綠界的伺服器會把付款結果 POST 到這個網址。請見[付款結果通知](callbacks.md)。 |
| `ChoosePayment` | 選擇預設付款方式 | 要提供的付款方式。`ALL` 表示讓消費者自己選。 |
| `EncryptType` | CheckMacValue 加密類型 | 固定為 `1`，代表 SHA-256。 |
| `CheckMacValue` | 檢查碼 | 由其他所有欄位算出的[簽章](check-mac-value.md)。 |

## 付款方式 {#methods}

| `ChoosePayment` | 消費者看到的內容 |
| --- | --- |
| `ALL` | 你的合約允許的所有付款方式，由消費者自己選一種。 |
| `Credit` | 信用卡 |
| `ATM` | 轉帳到一次性的虛擬帳號 |
| `CVS` | 超商代碼，在超商機台輸入後繳費 |
| `BARCODE` | 超商條碼，在超商櫃檯繳費 |
| `WebATM` | 金融卡搭配讀卡機 |
| `ApplePay` | Apple Pay |
| `TWQR` | TWQR 行動支付 |
| `BNPL` | 先買後付（無卡分期） |
| `WeiXin` | 微信支付 |
| `DigitalPayment` | 其他電子錢包 |

實際能用哪些付款方式，取決於你與綠界的合約。使用 `ALL` 時，可以傳入 `IgnorePayment` 隱藏其中幾種，例如 `IgnorePayment=BARCODE#WebATM`。

ATM、CVS 與 BARCODE 不是即時付款。消費者會先拿到繳費資訊，之後才繳費，有時是好幾天之後。這種情況下你會收到什麼，請見[付款結果通知](callbacks.md#payment-codes)。

## 選填欄位 {#optional}

| 欄位 | 用途 |
| --- | --- |
| `ClientBackURL` | 在綠界的頁面上加一個「返回商店」的連結。不會帶回任何付款結果。 |
| `OrderResultURL` | 付款之後，消費者的瀏覽器會帶著結果被 POST 到這個網址，取代綠界自己的結果頁。不可以與 `ReturnURL` 是同一個網址。 |
| `PaymentInfoURL` | 綠界的伺服器會把它產生的 ATM 虛擬帳號或超商代碼 POST 到這個網址。 |
| `ClientRedirectURL` | 消費者的瀏覽器會帶著 ATM 虛擬帳號或超商代碼被 POST 到這個網址，取代綠界自己的頁面。 |
| `IgnorePayment` | `ChoosePayment` 為 `ALL` 時要隱藏的付款方式，以 `#` 串接。 |
| `Language` | 付款頁的語言：`ENG`、`JPN`、`KOR`，或代表簡體中文的 `CHI`。省略時為繁體中文。 |
| `CustomField1` 到 `CustomField4` | 你自己的資料，每個欄位最多 50 個字元，會在通知中原樣回傳。 |
| `NeedExtraPaidInfo` | 設為 `Y` 時，通知會多帶信用卡部分卡號、銀行代碼等詳細資訊。 |
| `ExpireDate` | ATM 轉帳允許的繳費天數，1 到 60。 |
| `StoreExpireDate` | 超商繳費的期限。`CVS` 以分鐘為單位，`BARCODE` 以天為單位。 |
| `CreditInstallment` | 要提供的分期期數，例如 `3,6,12`。 |
| `StoreID` | 你自己的分店或店舖代號，會在通知中原樣回傳。 |

其餘欄位請見[欄位對照表](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.md)。

## 範例 {#example}

兩個分頁都會用綠界的測試特店建立一筆新台幣 100 元的訂單，並寫出 `checkout.html`。用瀏覽器開啟這個檔案，就會進入綠界的付款頁。

{{example ecpay/checkout}}

簽章正確時，綠界會回應它的付款頁，標題是「選擇支付方式」。簽章錯誤時，綠界仍然回應 HTTP 200，但頁面標題是「交易失敗」，內容寫著 `CheckMacValue Error.`。不要靠狀態碼來分辨這兩種情況。

## 常見錯誤 {#pitfalls}

- **從你的伺服器送出請求。** 回應是給人看的網頁，表單必須由消費者的瀏覽器送出。
- **重複使用訂單編號。** 消費者重新付款時，需要一個新的 `MerchantTradeNo`。可以為每一次嘗試加上後綴，並保存它與你自己訂單的對應關係。
- **送出帶小數的金額。** `TotalAmount` 只接受整數。請送出 `100`，不要送 `100.0`。
- **使用伺服器的本地時間或 UTC 時間。** `MerchantTradeDate` 要用台灣時間。
- **綠界連不到你的 `ReturnURL`。** 它必須是公開的網址，並使用 80 或 443 埠。`localhost` 行不通。開發時請架一條通道，並傳入通道的網址。
- **`ReturnURL` 與 `OrderResultURL` 用同一個網址。** 兩者收到的欄位相同。同一個端點會把訂單處理兩次，消費者還會在畫面上看到 `1|OK` 這串文字。
- **文字超過長度上限。** 綠界會在簽章算好之後才截短 `TradeDesc` 與 `ItemName`，然後判定簽章不符。請在簽章之前先自己截短。
- **沒有對表單內容做跳脫。** Shell 分頁用的值可以直接寫進 HTML，真實的商品名稱則不行。輸出表單時，每個值都要跳脫（escape）。
