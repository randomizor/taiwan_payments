---
title: 查詢與驗證
description: 如何查詢綠界電子發票、在開立之前驗證買受人的手機條碼或捐贈碼，以及取得可列印的發票。
---

## 查詢發票 {#find}

`POST /B2CInvoice/GetIssue`，在 [`Data`](encryption.md) 裡面放入以下兩組欄位的其中一組：

| 查詢依據 | 送出 |
| --- | --- |
| 你的自訂編號 | `MerchantID`、`RelateNumber` |
| 發票號碼 | `MerchantID`、`InvoiceNo`、`InvoiceDate`（格式為 `yyyy-MM-dd`） |

{{example ecpay-invoice/find}}

curl 分頁只印出最重要的幾個欄位：

{{file ecpay-invoice/find.result.json}}

完整的回應大約有四十個欄位，以下是比較有用的：

| 欄位 | 中文名稱 | 說明 |
| --- | --- | --- |
| `IIS_Number` | 發票號碼 | 發票號碼。 |
| `IIS_Relate_Number` | 特店自訂編號 | 你的自訂編號。 |
| `IIS_Sales_Amount` | 發票金額 | 發票總金額。 |
| `IIS_Create_Date` | 發票開立時間 | 發票開立的時間（台灣時間）。 |
| `IIS_Invalid_Status` | 發票作廢狀態 | 發票已作廢時為 `1`。 |
| `IIS_Remain_Allowance_Amt` | 剩餘可折讓金額 | 還可以折讓的金額。 |
| `IIS_Upload_Status` | 發票上傳狀態 | 發票上傳到財政部之後為 `1`。 |
| `IIS_Identifier` | 買方統編 | 買受人的統一編號。開給一般消費者的發票會是十個 0。 |
| `IIS_Tax_Amount` | 稅金 | 稅額。開給一般消費者的發票不會分開列示稅額，所以是 `0`。 |
| `IIS_Random_Number` | 隨機碼 | 印在發票上的四碼隨機碼。 |
| `IIS_Award_Flag` | 中獎旗標 | 統一發票的對獎結果。開獎前為空白，`0` 未中獎，`1` 中獎，`X` 不能對獎。 |
| `Items` | 商品 | 發票的商品明細。 |

**查無發票，在第一層並不算錯誤。** `TransCode` 仍然是 `1`。`Data` 裡面的 `RtnCode` 則是 `2`，其他欄位全部是 null。

## 驗證買受人輸入的內容 {#check}

有兩支 API 可以讓你在結帳時、開立任何發票之前，先驗證載具或捐贈碼。

| 路徑 | 送出 | 回應 |
| --- | --- | --- |
| `/B2CInvoice/CheckBarcode` | `MerchantID`、`BarCode` | 手機條碼已向財政部申請時，`IsExist` 為 `Y` |
| `/B2CInvoice/CheckLoveCode` | `MerchantID`、`LoveCode` | 捐贈碼屬於已登記的受捐贈單位時，`IsExist` 為 `Y` |

請先自己檢查格式，可以省下一次網路呼叫：

- 手機條碼共 8 個字元：`/` 開頭，後面接 7 個字元，可以是 `0-9`、`A-Z`、`+`、`-` 與 `.`。
- 捐贈碼是 3 到 7 碼數字。

這兩支 API 都是經由綠界向財政部查詢。財政部的服務中斷時，綠界回應的是 `9000001` 之類的錯誤代碼，而不是 `N`。不要把服務中斷當成買受人打錯字。遇到這種情況，大多數商店會先接受這個值，交給開立發票時再判定。

> 只要格式正確，測試環境對任何手機條碼與捐贈碼都會回應 `Y`。
{: .note}

## 可列印的發票 {#print}

以 `MerchantID`、`InvoiceNo`、`InvoiceDate` 與 `PrintStyle` `1` 呼叫 `POST /B2CInvoice/InvoicePrint`，回應中的 `InvoiceHtml` 就是綠界發票列印頁的連結。

- 只有開立時 `Print` 為 `1` 的發票才有列印頁。其他發票，綠界會回應代碼 `7`。
- 這個連結會過期。請在買受人需要時才取得，不要存下來。
