---
title: 函式庫
description: 各種程式語言中仍在維護的綠界、藍新金流與 ezPay 函式庫，包含各自的支援範圍與最新版本的發布時間，以及各家廠商官方文件的連結。
---

你不必照著這份指南從頭全部自己寫。以下是各種程式語言中值得參考的函式庫，並如實註明每一個涵蓋的範圍。如果某種語言沒有任何仍在維護的函式庫，這一頁也會直接說明。

收錄的條件是：由廠商官方發布，或是最近兩年內發布過新版本。更舊的函式庫只有在該語言沒有其他選擇時才會列出，並會在備註中說明。

{{libraries}}

## 官方文件 {#official}

每一個欄位都以廠商自己的文件為準。

| 廠商 | 產品 | 文件 |
| --- | --- | --- |
| ECPay 綠界科技 | 開發者中心 | [developers.ecpay.com.tw](https://developers.ecpay.com.tw/)（[英文](https://developers.ecpay.com.tw/index_eng/)） |
| ECPay 綠界科技 | 全方位金流 | [中文](https://developers.ecpay.com.tw/2509/)、[英文](https://developers.ecpay.com.tw/16427/) |
| ECPay 綠界科技 | B2C 電子發票 | [中文](https://developers.ecpay.com.tw/7809/)、[英文](https://developers.ecpay.com.tw/21934/) |
| NewebPay 藍新金流 | 金流 | [API 手冊下載](https://www.newebpay.com/website/Page/content/download_api)（中文） |
| ezPay 簡單付 | 電子發票 | [API 手冊下載](https://inv.ezpay.com.tw/Invoice_index/download)（中文） |

藍新金流與 ezPay 的手冊以 PDF 檔案提供，官方沒有發布 SDK。

## 注意事項 {#notes}

- **綠界已經把大部分舊的 SDK 儲存庫從 GitHub 移除。** 開發者中心目前只列出 PHP、Python 與 .NET 的 SDK。舊教學文章裡的 Node.js 與 Java SDK 連結都已失效。
- **確認函式庫呼叫的是哪一組電子發票端點。** 綠界目前的 B2C API 位於 `/B2CInvoice/` 之下。仍然 POST 到 `/Invoice/` 的函式庫，用的是上一代的 API。
- **名稱改過。** 藍新金流的舊名是 Spgateway（智付通），ezPay 電子發票的舊名是 Pay2go（智付寶）。以這些名稱命名的函式庫，串接的是同一套 API。

## 新增或修正條目 {#contribute}

這張表由單一檔案 [`site/data/libraries.yml`](https://github.com/randomizor/taiwan_payments/blob/main/site/data/libraries.yml) 產生。想新增函式庫、更新版本資訊或修正備註，請開 pull request。也歡迎作者把自己的作品加進來。
