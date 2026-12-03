---
title: ライブラリ
description: ECPay、NewebPay、ezPay に対応した、保守されているライブラリをプログラミング言語ごとにまとめています。それぞれの対応範囲と最新リリースの時期、各プロバイダーの公式ドキュメントへのリンクも掲載しています。
---

このガイドをもとに、すべてを自分で実装する必要はありません。ここでは、言語ごとに検討する価値のあるライブラリを挙げ、それぞれの対応範囲を率直に記しています。保守されているライブラリがない言語については、その旨を記載しています。

掲載しているのは、プロバイダー自身が公開しているライブラリと、過去 2 年以内にリリースのあったライブラリです。それより古いライブラリは、その言語にほかの選択肢がない場合にだけ掲載し、備考にその旨を記しています。

{{libraries}}

## 公式ドキュメント {#official}

どのフィールドについても、最終的な基準は各プロバイダー自身のドキュメントです。

| プロバイダー | 製品 | ドキュメント |
| --- | --- | --- |
| ECPay（綠界科技） | 開発者向けサイト | [developers.ecpay.com.tw](https://developers.ecpay.com.tw/)（[英語](https://developers.ecpay.com.tw/index_eng/)） |
| ECPay（綠界科技） | 決済（全方位金流） | [中国語](https://developers.ecpay.com.tw/2509/)、[英語](https://developers.ecpay.com.tw/16427/) |
| ECPay（綠界科技） | B2C 電子発票（電子發票） | [中国語](https://developers.ecpay.com.tw/7809/)、[英語](https://developers.ecpay.com.tw/21934/) |
| NewebPay（藍新金流） | 決済 | [API マニュアルのダウンロード](https://www.newebpay.com/website/Page/content/download_api)（中国語） |
| ezPay（簡單付） | 電子発票 | [API マニュアルのダウンロード](https://inv.ezpay.com.tw/Invoice_index/download)（中国語） |

NewebPay と ezPay は、マニュアルを PDF ファイルで公開しており、SDK は公開していません。

## 知っておきたいこと {#notes}

- **ECPay は、古い SDK リポジトリのほとんどを GitHub から削除しました。** 現在、ECPay の開発者向けサイトに掲載されている SDK は、PHP、Python、.NET 用だけです。古いチュートリアルにある Node.js と Java の SDK へのリンクは切れています。
- **ライブラリが電子発票のどのエンドポイントを呼び出しているかを確認してください。** ECPay の現行の B2C API は `/B2CInvoice/` の下にあります。いまも `/Invoice/` に POST しているライブラリは、1 世代前の API を使っています。
- **名称が変わっています。** NewebPay は以前 Spgateway（智付通）と呼ばれ、ezPay の電子発票サービスは Pay2go（智付寶）と呼ばれていました。これらの名前が付いたライブラリは、同じ API を対象にしています。

## 項目の追加と修正 {#contribute}

この表は、[`site/data/libraries.yml`](https://github.com/randomizor/taiwan_payments/blob/main/site/data/libraries.yml) という 1 つのファイルから生成しています。ライブラリの追加、リリース情報の更新、備考の修正は、プルリクエストでお送りください。作者の方が自分のライブラリを掲載することも歓迎します。
