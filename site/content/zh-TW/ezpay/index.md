---
title: ezPay 電子發票
nav: 總覽
description: ezPay 的電子發票 API 與綠界有什麼不同：主機、端點、加密的 PostData_、發票的欄位、回應的 CheckCode，以及 ezPay 的手冊與實際行為不一致的地方。
---

> 這幾頁是依據 ezPay 的手冊 `EZP_INVI_1.2.2` 與 `EZP_BDV_1.0.1`，以及 ezPay 官方外掛與其他串接專案所呈現的實際行為寫成的。下一頁的加密與雜湊能完全重現手冊中的範例值，但我們自己尚未實際對 ezPay 送出過這些請求。請先讀[手冊與實際行為的差異](#drift)，並對照最新版手冊來確認欄位清單。
{: .warning}

ezPay 簡單付是藍新金流的關係企業，使用藍新收款的商店大多透過它的電子發票平台開立統一發票。它做的事與[綠界的電子發票服務](../ecpay-invoice/index.md)相同：配發票號碼、把發票上傳到財政部，並通知買受人。只有你的伺服器會呼叫它，它不會反過來通知你的伺服器。

如果你還不熟悉載具、捐贈碼與統一編號，請先讀[台灣金流入門](../concepts.md)。

## 與綠界的比較 {#compared}

| | 綠界 | ezPay |
| --- | --- | --- |
| 請求內容 | JSON，欄位加密後放在 `Data` | 只有兩個欄位的表單：`MerchantID_` 與 [`PostData_`](post-data.md) |
| 加密演算法 | AES-128-CBC，以 Base64 表示 | AES-256-CBC，以十六進位表示 |
| `HashKey` 與 `HashIV` 的長度 | 16 與 16 個字元 | 32 與 16 個字元 |
| 回應 | 與請求一樣經過加密 | 可直接閱讀的 JSON，附上需要驗證的 `CheckCode` 雜湊 |
| 測試商店 | 公開共用 | 需自行註冊 |
| 發票的品項 | 由物件組成的陣列 | 每一種資料各用一個欄位，各品項的值以 `\|` 串接 |
| 手機條碼載具 | `CarrierType` `3` | `CarrierType` `0` |
| 打統編發票的品項單價 | 含稅 | 未稅 |

## 環境 {#environments}

| | 測試環境 | 正式環境 |
| --- | --- | --- |
| API 主機與商店後台網站 | `https://cinv.ezpay.com.tw` | `https://inv.ezpay.com.tw` |

ezPay 沒有公開共用的測試商店。請在測試網站註冊會員、建立商店，再複製商店代號、`HashKey` 與 `HashIV`。帳號要先經過 ezPay 審核，API 才會有回應；商店也必須先設定當期（兩個月為一期）的發票字軌，才能開立發票。藍新的帳號與金鑰都不能沿用。詳細步驟請見[測試環境設定說明](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md#ezpay-register-a-test-merchant)（英文）。

## API 端點 {#endpoints}

每一支 API 都是由你的伺服器以表單 POST 呼叫。每支 API 各有自己的版本號，放在請求的 `Version` 欄位。

| 路徑 | `Version` | 用途 |
| --- | --- | --- |
| `/Api/invoice_issue` | `1.5` | 開立發票，立即開立或延後開立 |
| `/Api/invoice_touch_issue` | `1.0` | 開立先前暫緩的發票 |
| `/Api/invoice_invalid` | `1.0` | 作廢發票 |
| `/Api/allowance_issue` | `1.3` | 開立折讓單 |
| `/Api/allowance_touch_issue` | `1.0` | 確認或取消折讓 |
| `/Api/allowanceInvalid` | `1.0` | 作廢折讓 |
| `/Api/invoice_search` | `1.3` | 查詢發票 |
| `/Api_inv_application/checkBarCode` | `1.0` | 查詢手機條碼是否存在 |
| `/Api_inv_application/checkLoveCode` | `1.0` | 查詢捐贈碼是否存在 |

## 請求 {#request}

表單有兩個欄位，名稱結尾都有底線：

| 欄位 | 值 |
| --- | --- |
| `MerchantID_` | 你的商店代號 |
| `PostData_` | 其餘所有內容，經過加密。請見 [PostData_ 與 CheckCode](post-data.md)。 |

`PostData_` 裡面是一段經過 URL 編碼的查詢字串。每一支 API 都以同樣的三個欄位開頭：

| 欄位 | 規則 |
| --- | --- |
| `RespondType` | `JSON`。它決定回應的格式。 |
| `Version` | 所呼叫 API 的版本，見上表 |
| `TimeStamp` | Unix 時間，以秒為單位 |

## 開立發票 {#issue}

`/Api/invoice_issue` 中每張發票都需要的欄位：

| 欄位 | 規則 |
| --- | --- |
| `MerchantOrderNo` | 你的訂單編號。限英文字母、數字與底線，最多 20 個字元，而且不可重複。 |
| `Status` | `1` 立即開立。`0` 暫緩開立，等你觸發。`3` 在 `CreateStatusTime` 指定的日期開立。 |
| `Category` | 買受人是個人時為 `B2C`，是有統一編號的營業人時為 `B2B` |
| `BuyerName` | 買受人名稱。必填，買受人是個人時也一樣。 |
| `BuyerUBN` | 營業人的 8 碼統一編號，`B2B` 時使用 |
| `BuyerEmail` | ezPay 寄送通知的電子信箱 |
| `CarrierType` | `0` 手機條碼，`1` 自然人憑證，`2` ezPay 電子發票載具。不使用載具時留空。僅限 `B2C`。 |
| `CarrierNum` | 載具編號。使用 ezPay 電子發票載具時，填入你用來識別買受人的任何代號，例如電子信箱。 |
| `LoveCode` | 捐贈碼，與載具二擇一 |
| `PrintFlag` | 買受人索取紙本時為 `Y`。`B2B`，以及既沒有載具也沒有捐贈碼的 `B2C`，都必須為 `Y`。 |
| `TaxType` | `1` 應稅，`2` 零稅率，`3` 免稅，`9` 混合 |
| `TaxRate` | 應稅與混合的發票為 `5`，其餘為 `0` |
| `Amt` | 未稅銷售額，新台幣整數 |
| `TaxAmt` | 稅額。開給個人的發票也要填。 |
| `TotalAmt` | 買受人實際支付的金額，必須等於 `Amt` 加上 `TaxAmt`。 |
| `ItemName` | 各品項的名稱，每個最多 30 個字元，以 `\|` 串接 |
| `ItemCount` | 各品項的數量 |
| `ItemUnit` | 各品項的單位，例如 `個` |
| `ItemPrice` | 各品項的單價。`B2C` 為含稅價，`B2B` 為未稅價。 |
| `ItemAmt` | 各品項的小計，必須等於 `ItemCount` 乘以 `ItemPrice`。 |

五個品項欄位都是清單：每個欄位的第一個值屬於第一個品項，第二個值屬於第二個品項，依此類推。名稱裡如果有 `|`，每個清單都會錯位，所以請先移除。

ezPay 只檢查你送出的數字算得對不對，其他一概不管。`Amt` 與 `TaxAmt` 要自己算：把買受人支付的總額除以 1.05 再四捨五入就是 `Amt`，剩下的就是 `TaxAmt`。

## 回應 {#answer}

每一支 API 的回應都是同樣的外層結構：

{{file ezpay/issue.response.json}}

分三個步驟讀取。

**先看 `Status`。** `SUCCESS` 表示呼叫成功。其他值都是錯誤代碼，`Message` 會以中文說明原因，`Result` 則是空的：

{{file ezpay/error.response.json}}

**再看 `Result`。** 它是放在字串裡的 JSON 文件，所以必須再解析一次：

{{file ezpay/issue.result.json}}

**最後是 `CheckCode`。** 用其中五個欄位與你的金鑰重新計算，做法見[下一頁](post-data.md#check-code)，再與回應中的值比對。不相符就表示這個回應不是 ezPay 送來的。

請把 `InvoiceNumber` 與 `RandomNum` 存下來。作廢、折讓或查詢這張發票時，ezPay 會要求這兩個值，再加上你的訂單編號與發票金額。

## 其他 API {#other-calls}

| API | 除了每支 API 都有的三個欄位之外，還需要的欄位 |
| --- | --- |
| 觸發暫緩開立的發票 | 暫緩開立時回應中的 `InvoiceTransNo`，以及 `MerchantOrderNo`、`TotalAmt` |
| 作廢發票 | `InvoiceNumber`、`InvalidReason` |
| 開立折讓 | `InvoiceNo`、`MerchantOrderNo`、五個品項欄位、`ItemTaxAmt`、`TotalAmt`，以及 `Status`；填 `1` 表示立即確認 |
| 確認或取消折讓 | `AllowanceStatus` 填 `C` 或 `D`，以及 `AllowanceNo`、`MerchantOrderNo`、`TotalAmt` |
| 作廢折讓 | `AllowanceNo`、`InvalidReason` |
| 查詢發票 | `SearchType` 填 `1` 並附上 `MerchantOrderNo` 與 `TotalAmt`，或 `SearchType` 填 `0` 並附上 `InvoiceNumber` 與 `RandomNum` |

折讓的品項以未稅價計算，各品項的稅額另外放在 `ItemTaxAmt`，`TotalAmt` 則是兩者的總和。查不到發票時，查詢 API 會回 `INV20006`。

手機條碼與捐贈碼這兩支驗證 API 的包裝方式不同：`Version` 與 `RespondType` 放在 `PostData_` 外面而不是裡面，請求要多帶一個 `CheckValue` 雜湊，回應的 `Result` 也經過加密。細節請見[下一頁](post-data.md#checks)。

## 手冊與實際行為的差異 {#drift}

ezPay 的手冊與它的伺服器並不總是一致。下表的差異來自 ezPay 官方的 WooCommerce 外掛、會對 ezPay 測試網站實際執行測試的其他函式庫，以及這些專案的使用者回報的問題。我們自己尚未對 ezPay 實際驗證過。

| 項目 | 手冊的說法 | 串接者實際看到的 |
| --- | --- | --- |
| 填充 | 必須填充到 32 位元組的區塊，否則會被 `KEY10002` 拒絕 | 一般的 16 位元組填充也有人在正式環境使用。送出時請填充到 32 位元組，讀取時兩種都要接受。 |
| `BuyerName` | 必填 | 空值會被拒絕，開給個人的發票也一樣。沒有姓名時，串接者會送 `消費者`。 |
| `CarrierNum` | 組查詢字串之前先用 `rawurlencode()` 處理，等於編碼兩次 | ezPay 官方外掛只編碼一次，一個對測試網站實測過的函式庫也是如此 |
| `B2B` 的品項單價 | 未稅，而且每個小計都等於數量乘以單價 | 未稅單價很少是整數，正式環境中的外掛送的是小數。 |
| `CheckCode` | 所有回應都指向同一個公式 | 只有開立、觸發開立與查詢的回應，才有公式所需的五個欄位 |
| `Version` | 開立發票為 `1.5` | ezPay 官方外掛仍然送 `1.4`。ezPay 不認得的版本會被 `INV10013` 拒絕。 |
| 作廢 | 發票要等開立隔天早上上傳之後才能作廢，在那之前會回 `LIB10009` | 有測試在測試網站上一開立就立刻作廢 |
| 錯誤代碼 | 固定的一份清單 | 當期字軌用完時會出現 `LIB10001`，24 小時內重複作廢同一張發票時會出現 `LIB10014` |
| 測試網站上的兩支驗證 API | 一律回答不存在 | 有一組測試拿真實的捐贈碼查詢，得到存在的回答 |

[taiwan_payments 關於 ezPay 的說明](https://github.com/randomizor/taiwan_payments/blob/main/docs/ezpay-invoices.md)（英文）列出了更多差異，以及這個 gem 的處理方式。
