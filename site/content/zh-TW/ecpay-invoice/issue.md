---
title: 開立發票
description: 綠界電子發票的欄位、如何指定買受人的發票要存到哪裡、可執行的範例，以及請求逾時的時候如何安全地開立。
---

## 請求 {#request}

`POST /B2CInvoice/Issue`，以下欄位放在加密的 [`Data`](encryption.md) 裡面：

{{file ecpay-invoice/issue.data.json}}

## 欄位 {#fields}

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 同樣是你的電子發票特店編號。外層 JSON 與 `Data` 裡面各出現一次。 |
| `RelateNumber` | 特店自訂編號 | 你為這張發票指定的唯一編號，最多 50 個字元。通常就是訂單編號。 |
| `CustomerIdentifier` | 統一編號 | 買受人的 8 碼統一編號。開給一般消費者時不要填。 |
| `CustomerName` | 客戶名稱 | 買受人的名稱。列印發票時必填。 |
| `CustomerAddr` | 客戶地址 | 買受人的地址。列印發票時必填。 |
| `CustomerEmail` | 客戶電子信箱 | 綠界會把發票通知寄到這裡。這個欄位與 `CustomerPhone` 至少要填一個。 |
| `CustomerPhone` | 客戶手機號碼 | 買受人的手機號碼，只能有數字。 |
| `Print` | 列印註記 | 買受人要紙本發票時為 `1`，否則為 `0`。 |
| `Donation` | 捐贈註記 | 發票捐贈給受捐贈單位時為 `1`，否則為 `0`。 |
| `LoveCode` | 捐贈碼 | 受捐贈單位的捐贈碼，3 到 7 碼數字。只有 `Donation` 為 `1` 時才填。 |
| `CarrierType` | 載具類別 | 無紙化發票要存到哪裡。請見[下一節](#buyer)。 |
| `CarrierNum` | 載具編號 | 載具的號碼。使用綠界的會員載具時留空。 |
| `TaxType` | 課稅類別 | `1` 應稅，`2` 零稅率，`3` 免稅，`9` 混合。 |
| `ClearanceMark` | 通關方式 | 只用於零稅率。`1` 非經海關出口，`2` 經海關出口。 |
| `ZeroTaxRateReason` | 零稅率原因 | 只用於零稅率。法定的零稅率原因，代碼為 `71` 到 `79`。 |
| `SalesAmount` | 發票總金額 | 發票總金額，新台幣，含稅。 |
| `InvoiceRemark` | 發票備註 | 印在發票上的備註。 |
| `InvType` | 字軌類別 | `07` 一般稅額，幾乎所有商店都是這一種。`08` 特種稅額。 |
| `vat` | 商品單價是否含稅 | 商品單價含稅時為 `1`。 |
| `Items` | 商品 | 發票的商品明細。請見[下方說明](#items)。 |

## 買受人的發票要存到哪裡 {#buyer}

每一張發票只會有一個去處。請在結帳時詢問買受人，再依照答案設定欄位：

| 買受人想要 | `Print` | `Donation` | `CarrierType` | `CarrierNum` | 另外需要 |
| --- | --- | --- | --- | --- | --- |
| 沒有特別要求。由綠界保管，並寄信通知買受人。 | `0` | `0` | `1` | 空白 | |
| 存入自己的手機條碼 | `0` | `0` | `3` | 手機條碼，例如 `/ABC+123` | |
| 存入自己的自然人憑證 | `0` | `0` | `2` | 兩碼英文加 14 碼數字 | |
| 捐贈給受捐贈單位 | `0` | `1` | 空白 | 空白 | `LoveCode` |
| 紙本發票 | `1` | `0` | 空白 | 空白 | `CustomerName`、`CustomerAddr` |
| 打統編的公司發票，索取紙本 | `1` | `0` | 空白 | 空白 | `CustomerIdentifier`、`CustomerName`、`CustomerAddr` |
| 打統編的公司發票，存入手機條碼 | `0` | `0` | `3` | 手機條碼 | `CustomerIdentifier` |

不合理的組合會被綠界拒絕：捐贈的發票卻有統一編號、列印的發票同時又指定載具，或是有統一編號的發票既沒有載具、`Print` 也不是 `1`。

## 商品明細 {#items}

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `ItemSeq` | 商品序號 | 明細的序號，從 1 開始。 |
| `ItemName` | 商品名稱 | 品名。 |
| `ItemCount` | 商品數量 | 數量。 |
| `ItemWord` | 商品單位 | 單位，最多 6 個字元。不知道該填什麼時，慣例是填「式」。 |
| `ItemPrice` | 商品單價 | 單價；`vat` 為 `1` 時是含稅價。折扣項目可以是負數。 |
| `ItemTaxType` | 商品課稅別 | 這一項的課稅別。只有 `TaxType` 為 `9` 時，各項才會不同。 |
| `ItemAmount` | 商品合計 | 這一項的合計：`ItemCount` 乘以 `ItemPrice`。 |

`SalesAmount` 必須等於所有 `ItemAmount` 的總和，並四捨五入到整數元。綠界會檢查這一點，對不上時會回應代碼 `5000022`。

## 範例 {#example}

兩個分頁都會在測試環境開立一張新台幣 1,050 元的發票。

{{example ecpay-invoice/issue}}

解密後的回應：

{{file ecpay-invoice/issue.result.json}}

請把 `InvoiceNo` 與 `InvoiceDate` 的日期部分存下來，之後對這張發票的任何操作都需要這兩個值。`RandomNumber` 是印在發票上的四碼隨機碼。

## 確保只開立一次 {#idempotency}

用同一個 `RelateNumber` 開立第二張發票時，綠界會拒絕，並回應代碼 `5070357`。因此 `RelateNumber` 可以安全地當作冪等鍵（idempotency key）使用：

1. 每一筆銷售使用一個 `RelateNumber`，重試時絕對不要產生新的。
2. 如果請求逾時，重試之前先用 `RelateNumber` [查詢發票](lookup.md)。
3. 把 `5070357` 視為「已經開立」，並取回既有的發票。

## 延遲開立 {#later}

`POST /B2CInvoice/DelayIssue` 使用相同的欄位，再加上以下幾個，發票會在之後才開立：

| 欄位 | 規則 |
| --- | --- |
| `DelayFlag` | `1` 表示在 `DelayDay` 天之後自動開立。`2` 表示先保留發票，等你觸發才開立。 |
| `DelayDay` | 要等待的天數，1 到 15。`DelayFlag` 為 `2` 時填 `0`。 |
| `Tsr` | 你用來識別這張待開立發票的交易單號，最多 30 個字元。 |
| `PayType` | 固定為 `2`。 |
| `PayAct` | 固定為 `ECPAY`。 |
| `NotifyURL` | 選填。發票開立之後，綠界會 POST 到這個網址。 |

以 `Tsr` 與 `PayType` `2` 呼叫 `POST /B2CInvoice/TriggerIssue`，就會開立先前保留的發票。回應裡沒有發票號碼，請用 `RelateNumber` [查詢](lookup.md)取得。

如果發票要等到出貨，或等到鑑賞期結束才開立，這個做法就很實用。

## 常見錯誤 {#pitfalls}

- **沒有任何方式能聯絡買受人。** `CustomerEmail` 與 `CustomerPhone` 不能同時空白。代碼 `1200024`。
- **有統一編號，發票卻沒有去處。** 打統編的發票必須指定載具，或是 `Print` 為 `1`。代碼 `5000028`。
- **統一編號不符合檢查規則。** 請在呼叫之前先自行檢查。代碼 `5000034`。
- **發票號碼用完。** 發票號碼來自國稅局每一期（兩個月）配給的字軌。如果當期的字軌尚未設定，或已經用完，綠界會回應 `1500047` 或 `5070350`。
- **零稅率發票沒有填原因。** 自 2026 年起，財政部要求零稅率發票必須帶 `ZeroTaxRateReason`。測試環境目前仍然接受沒有帶的發票，但還是請你送出。
