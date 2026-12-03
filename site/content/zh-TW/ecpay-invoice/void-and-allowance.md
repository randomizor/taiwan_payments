---
title: 作廢與折讓
description: 如何把綠界電子發票整張作廢、以折讓沖減部分金額，以及作廢折讓。
---

已開立的發票是稅務紀錄，所以不能修改。要更正只有兩種方式：

- 整筆交易取消時，把發票**作廢**。這張發票就此失效。
- 開立**折讓**，沖減部分金額。發票仍然有效，只是金額變少。部分退款要用的就是這個。

發票以兩個月為一期申報。發票所屬的那一期申報之後，就不適合再用作廢，即使是全額也要開立折讓。

## 作廢發票 {#void}

`POST /B2CInvoice/Invalid`，以下欄位放在 [`Data`](encryption.md) 裡面：

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的電子發票特店編號。 |
| `InvoiceNo` | 發票號碼 | 發票號碼，兩碼英文加八碼數字。 |
| `InvoiceDate` | 發票開立日期 | 發票開立的日期（台灣時間），格式為 `yyyy-MM-dd`。 |
| `Reason` | 作廢原因 | 作廢的原因，最多 20 個字元。 |

{{example ecpay-invoice/void}}

同一張發票作廢第二次會被拒絕，代碼是 `5070453`。

## 開立折讓 {#allowance}

`POST /B2CInvoice/Allowance`：

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的電子發票特店編號。 |
| `InvoiceNo` | 發票號碼 | 要折讓的發票。 |
| `InvoiceDate` | 發票開立日期 | 發票開立的日期，格式為 `yyyy-MM-dd`。 |
| `AllowanceNotify` | 通知類別 | 通知買受人的方式：`E` 電子郵件，`S` 簡訊，`A` 兩者都通知，`N` 不通知。 |
| `NotifyMail` | 通知電子信箱 | 電子信箱，搭配 `E` 或 `A` 使用。 |
| `NotifyPhone` | 通知手機號碼 | 手機號碼，搭配 `S` 或 `A` 使用。 |
| `AllowanceAmount` | 折讓單總金額 | 這次折讓的總金額，含稅。 |
| `Items` | 商品 | 要折讓的商品明細，[格式與發票相同](issue.md#items)。 |

{{example ecpay-invoice/allowance}}

解密後的回應：

{{file ecpay-invoice/allowance.result.json}}

請把 `IA_Allow_No` 存下來，作廢這張折讓單時會用到。`IA_Remain_Allowance_Amt` 是這張發票剩餘可折讓的金額。

## 作廢折讓 {#void-allowance}

`POST /B2CInvoice/AllowanceInvalid`：

| 欄位 | 中文名稱 | 規則 |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 你的電子發票特店編號。 |
| `InvoiceNo` | 發票號碼 | 這張折讓單所屬的發票。 |
| `AllowanceNo` | 折讓編號 | 你存下來的 `IA_Allow_No`。 |
| `Reason` | 作廢原因 | 作廢的原因，最多 20 個字元。 |

## 常見錯誤 {#pitfalls}

- **作廢已有折讓單的發票。** 綠界會拒絕，代碼是 `5070450`。請先作廢所有折讓單，再作廢發票。
- **折讓金額超過剩餘金額。** 同一張發票的折讓加起來不能超過發票總金額。請檢查 `IA_Remain_Allowance_Amt`，或是[查詢](lookup.md)回傳的 `IIS_Remain_Allowance_Amt`。
- **日期錯誤。** `InvoiceDate` 是台灣的日期。台灣時間 00:30 開立的發票，以 UTC 來看還是前一天。
- **原因太長。** `Reason` 最多 20 個字元。
- **忘了退款。** 作廢發票或開立折讓都不會把款項退給消費者。請見[信用卡關帳與退刷](../ecpay/card-actions.md)。
