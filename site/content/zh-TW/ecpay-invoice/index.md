---
title: 綠界電子發票
nav: 總覽
description: 綠界 B2C 電子發票 API 的整體架構：主機、端點、測試特店，以及每一次呼叫都會用到的加密外層 JSON。
---

在台灣，每一筆銷售都要開立統一發票。綠界科技（ECPay）的電子發票服務會替你開立發票，並上傳到財政部。它的 B2C API 涵蓋開給一般消費者的發票，以及帶有買受人統一編號的發票，網路商店會開立的發票都在這個範圍內。

如果你還不熟悉載具、捐贈碼與統一編號，請先讀[台灣金流入門](../concepts.md)。不懂這些觀念，就很難看懂這套 API。

## 與金流 API 完全不同 {#different}

電子發票這項產品與[綠界金流](../ecpay/index.md)除了公司名稱之外，沒有任何共通之處：

| | 金流 | 電子發票 |
| --- | --- | --- |
| 特店編號與金鑰 | 一組 | 另外一組 |
| 請求內容 | 表單欄位 | JSON |
| 保護方式 | [CheckMacValue](../ecpay/check-mac-value.md) 簽章 | [AES 加密](encryption.md) |
| 由誰發起呼叫 | 瀏覽器與伺服器 | 只有伺服器 |

最常見的錯誤，就是在這裡用了金流的金鑰。這時綠界會回應 `TransCode` 110。

## 環境 {#environments}

| | 測試環境（stage） | 正式環境（production） |
| --- | --- | --- |
| 主機 | `https://einvoice-stage.ecpay.com.tw` | `https://einvoice.ecpay.com.tw` |
| 特店編號與金鑰 | 下方的公開測試特店 | 你自己的，從廠商後台取得 |

綠界為測試環境提供了一組公開的測試特店。以下的值來自綠界的文件，並不是機密：

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `2000132` | `ejCk326UnaZWKisg` | `q9jcZX8Ib9LM8wYk` |

> 測試環境由所有串接綠界的開發者共用，請不要送出真實的消費者資料。
{: .warning}

## API 端點 {#endpoints}

每一次呼叫都是對以下其中一個路徑發出 `POST`，內容是 JSON。

| 路徑 | 用途 | 說明頁 |
| --- | --- | --- |
| `/B2CInvoice/Issue` | 立即開立發票 | [開立發票](issue.md) |
| `/B2CInvoice/DelayIssue` | 延遲開立發票，或先保留到觸發時才開立 | [開立發票](issue.md#later) |
| `/B2CInvoice/TriggerIssue` | 觸發開立先前保留的發票 | [開立發票](issue.md#later) |
| `/B2CInvoice/Invalid` | 作廢發票 | [作廢與折讓](void-and-allowance.md) |
| `/B2CInvoice/Allowance` | 折讓發票的部分金額 | [作廢與折讓](void-and-allowance.md#allowance) |
| `/B2CInvoice/AllowanceInvalid` | 作廢折讓 | [作廢與折讓](void-and-allowance.md#void-allowance) |
| `/B2CInvoice/GetIssue` | 查詢發票 | [查詢與驗證](lookup.md) |
| `/B2CInvoice/CheckBarcode` | 驗證手機條碼 | [查詢與驗證](lookup.md#check) |
| `/B2CInvoice/CheckLoveCode` | 驗證捐贈碼 | [查詢與驗證](lookup.md#check) |
| `/B2CInvoice/InvoicePrint` | 取得發票列印頁的連結 | [查詢與驗證](lookup.md#print) |

## 每一次呼叫都遵守的規則 {#rules}

- **請求內容是一個外層 JSON（envelope）。** 裡面有你的特店編號、時間戳記，以及一個名為 `Data` 的加密字串。真正的請求欄位都在 `Data` 裡面。請見[加密 Data](encryption.md)。
- **時間戳記會過期。** `RqHeader.Timestamp` 是以秒為單位的 Unix 時間，與綠界的時間相差超過 10 分鐘的請求，不論快慢都會被拒絕。
- **成功與否要看兩層。** `TransCode` 表示綠界是否讀得懂外層 JSON。`Data` 解密之後裡面的 `RtnCode`，則表示這次作業是否成功。兩者都必須是 `1`。
- **金額是含稅的新台幣。** 台灣標示給消費者的價格已經內含 5% 營業稅，本指南的範例也是以含稅價送出。
- **日期一律是台灣時間**（UTC+8）。

## 欄位名稱 {#fields}

[綠界電子發票欄位對照表](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-invoice.md)列出每一個欄位的中文名稱與淺顯的說明。
