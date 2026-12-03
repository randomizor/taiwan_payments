---
title: PostData_ 與 CheckCode
description: 逐步說明 ezPay 如何用 AES-256-CBC 與 32 位元組的填充區塊把請求加密成 PostData_，以及如何驗證回應的 CheckCode，並附上 ezPay 手冊中的範例值。
---

ezPay 不接受以明文傳送的發票欄位。這些欄位會加密成單一欄位 `PostData_`。它的回應則是可以直接閱讀的內容，並附上 `CheckCode`，證明這個回應是用你的金鑰產生的。

## 產生 PostData_ {#post-data}

1. 把欄位寫成**經過 URL 編碼的查詢字串**，就像表單內容一樣：以 `&` 串接的 `Name=Value` 組合。
2. **填充到 32 位元組的倍數。** 算出還缺幾個位元組（1 到 32），就補上幾個位元組，每個位元組的值都是這個數字。這就是 PKCS7 的規則，只是區塊大小是 32，而 AES 本身用的是 16。
3. 以 **AES-256-CBC** 加密，不再做其他填充。金鑰是你的 `HashKey` 的 32 個位元組，初始向量（IV）是你的 `HashIV` 的 16 個位元組。
4. 把結果以**小寫十六進位**表示，不是 Base64。

## 驗證 CheckCode {#check-code}

1. 從 `Result` 取出五個欄位，寫成以 `&` 串接的 `Name=Value` 組合，順序如下：`InvoiceTransNo`、`MerchantID`、`MerchantOrderNo`、`RandomNum`、`TotalAmt`。
2. 在前面加上 `HashIV=<your IV>&`，後面加上 `&HashKey=<your key>`。
3. 計算這個字串的 SHA-256 雜湊值，並以**大寫十六進位**表示。
4. 與 `Result` 裡的 `CheckCode` 比對。

這一步完全不需要 URL 編碼。IV 在前、金鑰在後，與藍新的 `TradeSha` 正好相反。

這個公式需要全部五個欄位，而只有描述單一張發票的回應才有這些欄位：開立發票、觸發暫緩開立的發票，以及查詢發票。作廢與折讓的回應也帶有 `CheckCode`，但手冊沒有提供它的計算公式。

## 程式碼 {#code}

ezPay 的手冊在 PHP 範例旁印出了範例值：一組 `HashKey` 與 `HashIV`、一張發票的欄位，另外在別處還有回應的五個欄位與對應的 `CheckCode`。每個分頁都會印出 `PostData_`、`CheckCode`，以及把 `PostData_` 解密回來所得到的查詢字串。前兩行與手冊中的值相符。

{{example ezpay/post_data}}

程式碼送出的 `Version` 是 `1.4`，金額也不符合 5% 的稅率，因為手冊的範例就是這樣，輸出必須與它相符。你自己的請求請送 `1.5` 與正確的金額。把一段 `PostData_` 當作第一個參數傳給任何一個分頁，它就會改為解密那一段，想讀懂從紀錄中複製出來的請求時很方便。Ruby 分頁使用 taiwan_payments gem，它對 ezPay 的支援目前仍是實驗性質，需要 0.3.0 以上的版本。

## 為什麼要自己處理填充 {#padding}

加密函式庫會自動把 AES 的輸入填充到 16 位元組。ezPay 的範例則是填充到 32 位元組，手冊也寫明以其他方式填充的請求會被 `KEY10002` 拒絕。當訊息在最後一個 32 位元組區塊中剩下 1 到 16 個位元組的空位時，兩種做法的結果相同，否則就不同。所以讓函式庫自動填充的程式，有些測試會過、有些不會，完全取決於訊息的長度。

因此上面每個分頁都關閉函式庫的填充、自己補上位元組，解密後也自己移除。讀取時請接受 1 到 32 的任何數字：函式庫自己的移除功能最多只接受 16。

也有串接者回報，填充到 16 位元組同樣能用。不過 ezPay 文件寫的是 32，所以這是比較保險的做法。

## 兩支驗證 API {#checks}

`/Api_inv_application/checkBarCode` 與 `/Api_inv_application/checkLoveCode` 會向財政部查詢手機條碼或捐贈碼是否存在。它們使用同樣的加密方式，但包裝不同：

| 表單欄位 | 值 |
| --- | --- |
| `MerchantID_` | 你的商店代號 |
| `Version` | `1.0` |
| `RespondType` | `JSON` |
| `PostData_` | `TimeStamp` 加上 `CellphoneBarcode` 或 `LoveCode`，依上面的方式加密 |
| `CheckValue` | `HashKey=<your key>&<PostData_>&HashIV=<your IV>` 的 SHA-256，以大寫十六進位表示 |

回應的 `Result` 與 `PostData_` 以同樣的方式加密，它的 `CheckCode` 則是 `HashIV=<your IV>&<Result>&HashKey=<your key>` 的 SHA-256，以大寫十六進位表示。先驗證雜湊，再解密 `Result`，然後讀取 `IsExist`：`Y` 或 `N`。回應中捐贈碼的欄位名稱是 `Lovecode`，c 是小寫。

## 常見錯誤 {#pitfalls}

- **漏掉底線。** 表單欄位是 `MerchantID_` 與 `PostData_`。少了底線，ezPay 會回 `KEY10010` 或 `KEY10011`。
- **用了 AES-128。** 金鑰是 32 個字元，對應的是 AES-256。從綠界串接程式複製過來的程式碼，用的會是錯的加密演算法。
- **用了 Base64。** `PostData_` 是十六進位。
- **用了藍新的金鑰。** 長度一樣，但就是不能用。ezPay 會另外核發自己的金鑰。
- **把 `CheckCode` 的欄位排序或編碼。** 欄位的順序是固定的，值也要原封不動地放進去。
- **品項名稱裡有 `|`。** 它是發票各品項之間的分隔符號，名稱裡出現一個，每個清單都會錯位。
- **把 `CarrierNum` 編碼兩次。** 手機條碼可能含有 `+`，在查詢字串中會變成 `%2B`。在那之前先編碼一次是手冊描述的做法，ezPay 官方外掛卻不是這樣做。
- **金鑰帶了空白字元。** 貼上金鑰時如果尾端多了空白或換行，就不再是 32 個位元組。
