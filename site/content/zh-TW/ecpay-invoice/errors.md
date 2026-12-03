---
title: 綠界電子發票錯誤代碼
nav: 錯誤代碼
description: 串接綠界電子發票時最常遇到的代碼，涵蓋回應的兩個層級，附上綠界原本的訊息與淺顯的說明。
---

## 兩個層級 {#levels}

電子發票的回應可能在兩個地方失敗。請見[讀取回應](encryption.md#answer)。

| 層級 | 欄位 | 位置 | 說明 |
| --- | --- | --- | --- |
| 外層 | `TransCode` | JSON 內容中 | 綠界是否讀得懂你的請求。`1` 表示讀得懂。 |
| 作業 | `RtnCode` | 解密後的 `Data` 裡面 | 這次作業是否成功。`1` 表示成功。 |

下表中，外層的代碼寫成 `TransCode 110`，其餘都是 `RtnCode`。taiwan_payments gem 回報外層代碼時會在前面加上 `T`，例如 `T110`。

## 代碼 {#codes}

{{errors ecpay_invoice}}

## 症狀 {#symptoms}

| 你看到的現象 | 常見原因 |
| --- | --- |
| 每一次呼叫都得到 `TransCode` 110 | 金鑰或 IV 錯誤（通常是用了金流的那一組），或是 JSON [加密之前沒有先做 URL 編碼](encryption.md#pitfalls) |
| `TransCode` 104 | 伺服器的時間與綠界相差超過 10 分鐘，不論快慢 |
| 逾時之後出現 `5070357` | 第一次請求其實已經成功。[查詢這張發票](issue.md#idempotency)，然後繼續後面的流程。 |
| 新的一期（兩個月）剛開始時出現 `1500047` 或 `5070350` | 新一期的字軌尚未設定 |
| 作廢時出現 `5070450` | 這張發票有折讓單。[請先作廢折讓單。](void-and-allowance.md#pitfalls) |
| 查詢時得到 `RtnCode` 2 | 查無此發票 |
