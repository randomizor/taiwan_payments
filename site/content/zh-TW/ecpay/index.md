---
title: 綠界金流
nav: 總覽
description: 綠界全方位金流 API 的整體架構：主機、端點、測試特店，以及每一筆請求都要遵守的規則。
---

綠界科技（ECPay）把這項產品稱為全方位金流，英文是 AIO，也就是「all in one」。你把消費者導向綠界代管的付款頁，消費者在那裡選擇付款方式並付款，綠界再把結果通知你的伺服器。

## 流程 {#flow}

1. 你的伺服器組出訂單欄位，並加上 [CheckMacValue](check-mac-value.md) 簽章。
2. 消費者的瀏覽器把這些欄位 POST 到綠界。請見[建立結帳請求](checkout.md)。
3. 消費者在綠界的頁面付款。
4. 綠界的伺服器把結果 POST 到你的 `ReturnURL`。你驗證之後回應 `1|OK`。請見[付款結果通知](callbacks.md)。
5. 如果一直沒收到通知，就用[查詢](query.md)主動詢問綠界。

## 環境 {#environments}

| | 測試環境（stage） | 正式環境（production） |
| --- | --- | --- |
| 主機 | `https://payment-stage.ecpay.com.tw` | `https://payment.ecpay.com.tw` |
| 廠商後台 | `https://vendor-stage.ecpay.com.tw` | `https://vendor.ecpay.com.tw` |
| 特店編號與金鑰 | 下方的公開測試特店 | 你自己的，從廠商後台取得 |

綠界為測試環境提供了一組公開的測試特店。以下的值來自綠界的文件，並不是機密：

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `3002607` | `pwFHCqoQZGmho4w6` | `EkRm7iFT261dpevs` |

在測試環境付款時，請使用綠界的測試信用卡：卡號 `4311-9522-2222-2222`，有效期限填任何未來的日期，安全碼 `222`，簡訊驗證碼填 `1234`。

> 測試環境由所有串接綠界的開發者共用，請不要送出真實的消費者資料。
{: .warning}

## API 端點 {#endpoints}

| 路徑 | 由誰呼叫 | 用途 | 說明頁 |
| --- | --- | --- | --- |
| `/Cashier/AioCheckOut/V5` | 消費者的瀏覽器 | 開始付款 | [建立結帳請求](checkout.md) |
| `/Cashier/QueryTradeInfo/V5` | 你的伺服器 | 查詢訂單狀態 | [查詢訂單](query.md) |
| `/CreditDetail/DoAction` | 你的伺服器 | 信用卡關帳或退刷 | [信用卡關帳與退刷](card-actions.md) |

綠界也會反過來呼叫你，網址就是你建立結帳請求時傳入的那幾個。詳見[付款結果通知](callbacks.md)。

## 每一則訊息都遵守的規則 {#rules}

- **請求一律是表單 POST。** 方法是 `POST`，內容是 UTF-8 編碼的 `application/x-www-form-urlencoded`。這裡完全沒有 JSON。
- **所有訊息都有簽章。** 每一筆請求、每一筆通知、每一筆查詢回應，都帶有由其他所有欄位計算出來的 `CheckMacValue`。請見 [CheckMacValue](check-mac-value.md)。
- **伺服器之間的回應是純文字。** 查詢的回應是以 `&` 串接的 `Name=Value` 組合，值沒有經過 URL 編碼。
- **金額是新台幣整數。** 沒有小數。請送出 `1200`，不要送 `1200.00`。
- **時間一律是台灣時間**（UTC+8，沒有日光節約時間），格式為 `yyyy/MM/dd HH:mm:ss`。
- **金鑰只屬於一項產品、一個環境。** 金流的金鑰不能用在[電子發票](../ecpay-invoice/index.md)，測試環境的金鑰也不能用在正式環境。

## 欄位名稱 {#fields}

綠界的參數名稱是英文縮寫，光看名稱不一定猜得出用途。[綠界金流欄位對照表](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.md)列出每一個欄位的中文名稱與淺顯的說明。
