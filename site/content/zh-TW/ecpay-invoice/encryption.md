---
title: 加密 Data
description: 綠界電子發票每一次呼叫都會包上的外層 JSON，以及其中的 Data 如何經過 URL 編碼、AES-128-CBC 加密，再以 Base64 表示。
---

電子發票的請求沒有簽章。請求欄位是用你的 `HashKey` 與 `HashIV` 加密的，而能夠產生可以正確解密的內容，就證明了這個請求確實來自你。

## 外層 JSON {#envelope}

請求內容長得像這樣。作業本身的欄位都在 `Data` 裡面。

{{file ecpay-invoice/issue.request.json}}

| 欄位 | 中文名稱 | 說明 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的電子發票特店編號。 |
| `RqHeader.Timestamp` | 傳入時間 | 以秒為單位的 Unix 時間。與綠界的時間相差超過 10 分鐘，綠界就會拒絕這個請求。 |
| `Data` | 加密資料 | 請求欄位，依下方說明的方式加密。 |

送出時請帶上 `Content-Type: application/json`。

## 加密 {#encrypting}

1. 把請求欄位寫成 **JSON** 文字。
2. 對 JSON 文字做 **URL 編碼**。
3. 以 **AES-128-CBC** 搭配 PKCS7 填充加密。金鑰是你的 `HashKey` 的 16 個位元組，初始向量（IV）是你的 `HashIV` 的 16 個位元組。
4. 把結果以 **Base64** 表示。

解密就是反過來做：Base64 還原成位元組、AES 解密、URL 解碼、解析 JSON。

綠界公布了一組測試向量。用測試特店的金鑰與 IV，`{"Name":"Test","ID":"A123456789"}` 加密後會得到下方輸出的第一行。每個分頁都會把它加密、印出結果，再解密回來。

{{example ecpay-invoice/encrypt}}

## 讀取回應 {#answer}

回應也是同樣的外層 JSON 結構：

{{file ecpay-invoice/issue.response.json}}

讀取時分兩步。

**先看 `TransCode`。** `1` 表示綠界讀得懂你的請求。如果是其他值，`Data` 會是 null，而 `TransMsg` 會說明哪裡出錯。以下是金鑰錯誤時的回應：

{{file ecpay-invoice/error.response.json}}

**再看 `Data` 裡的 `RtnCode`。** 把 `Data` 解密，就能得到這次作業的結果：

{{file ecpay-invoice/issue.result.json}}

`RtnCode` 為 `1` 表示成功。其他值都代表被拒絕，綠界給的原因在 `RtnMsg`。請見[錯誤代碼](errors.md)。

## 常見錯誤 {#pitfalls}

- **跳過 URL 編碼。** JSON 文字必須先做 URL 編碼再加密。直接加密 JSON 會得到 `TransCode` 110，與金鑰錯誤時的回應一模一樣。
- **`+` 解碼錯誤。** 綠界回傳的內容會把空白寫成 `+`。JavaScript 的 `decodeURIComponent` 不會處理 `+`，所以要先把它換成空白。PHP 的 `urldecode` 與 Python 的 `unquote_plus` 則已經會處理。
- **以為 IV 是隨機的。** IV 就是你的 `HashIV`，每一則訊息都相同。密文前面不會附加任何東西。
- **用了金流的金鑰。** 電子發票有自己的一組特店編號、金鑰與 IV。
- **伺服器時間不準。** 時間戳記與綠界的時間相差超過 10 分鐘，不論快慢，都會得到 `TransCode` 104，HTTP 狀態碼是 500。
- **誤信資料型別。** 你送出的 `MerchantID` 是字串，綠界回傳時卻是數字。`RtnCode` 也是數字。請先轉換型別再比較。
- **過度擔心編碼函式的差異。** 不管送來的是什麼，綠界都會做 URL 解碼，所以空白寫成 `%20` 或 `+` 都可以。只有官方公布的測試向量與確切的編碼形式有關：它預期十六進位數字是大寫，也就是 PHP 的 `urlencode` 產生的結果。

使用 Ruby 嗎？在終端機執行 `taiwan_payments ecpay decrypt`，就能解開加密過的內容。
