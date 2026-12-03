---
title: ECPay 電子発票
nav: 概要
description: ECPay の B2C 電子発票 API の全体像です。ホスト、エンドポイント、テスト加盟店、そしてすべての呼び出しで使う暗号化された JSON エンベロープを説明します。
---

台湾では、すべての販売に統一発票（統一發票）が必要です。ECPay（綠界科技）の電子発票（電子發票）サービスは、加盟店に代わって発票を発行し、財政部に報告します。B2C API は、消費者向けの発票と、購入者の会社の統一編号（統一編號）が入った発票に対応しています。オンラインショップが発行する発票は、これですべてです。

キャリア（載具）、寄付コード（愛心碼）、統一編号になじみがない場合は、先に[台湾決済入門](../concepts.md)を読んでください。これらを知らないと、この API はほとんど理解できません。

## 決済 API とは別物です {#different}

電子発票の製品と [ECPay 決済](../ecpay/index.md)に共通しているのは、会社名だけです。

| | 決済 | 電子発票 |
| --- | --- | --- |
| 加盟店 ID とキー | 1 組 | 別の 1 組 |
| リクエストボディ | フォームのフィールド | JSON |
| 保護の方法 | [CheckMacValue](../ecpay/check-mac-value.md) の署名 | [AES 暗号化](encryption.md) |
| 呼び出しを始める側 | ブラウザーとサーバー | サーバーのみ |

最もよくある間違いは、ここで決済用のキーを使うことです。その場合、ECPay は `TransCode` 110 を返します。

## 環境 {#environments}

| | テスト環境（stage） | 本番環境 |
| --- | --- | --- |
| ホスト | `https://einvoice-stage.ecpay.com.tw` | `https://einvoice.ecpay.com.tw` |
| 認証情報 | 下記の公開テスト加盟店 | 管理画面で取得する自社のもの |

ECPay は、テスト環境用のテスト加盟店を公開しています。次の値は ECPay のドキュメントに掲載されているもので、秘密情報ではありません。

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `2000132` | `ejCk326UnaZWKisg` | `q9jcZX8Ib9LM8wYk` |

> テスト環境は、ECPay と連携するすべての開発者が共用しています。実在する購入者のデータを送らないでください。
{: .warning}

## エンドポイント {#endpoints}

どの呼び出しも、次のいずれかのパスに JSON ボディを `POST` します。

| パス | 用途 | ページ |
| --- | --- | --- |
| `/B2CInvoice/Issue` | 発票をすぐに発行する | [発票の発行](issue.md) |
| `/B2CInvoice/DelayIssue` | 発票の発行を予約する。または、トリガーするまで保留する | [発票の発行](issue.md#later) |
| `/B2CInvoice/TriggerIssue` | 保留中の発票を発行する | [発票の発行](issue.md#later) |
| `/B2CInvoice/Invalid` | 発票を無効化（作廢）する | [無効化と折譲](void-and-allowance.md) |
| `/B2CInvoice/Allowance` | 折譲（折讓、発行後の減額）で発票の一部を減額する | [無効化と折譲](void-and-allowance.md#allowance) |
| `/B2CInvoice/AllowanceInvalid` | 折譲を無効化する | [無効化と折譲](void-and-allowance.md#void-allowance) |
| `/B2CInvoice/GetIssue` | 発票を照会する | [照会と確認](lookup.md) |
| `/B2CInvoice/CheckBarcode` | モバイルバーコード（手機條碼）を確認する | [照会と確認](lookup.md#check) |
| `/B2CInvoice/CheckLoveCode` | 寄付コードを確認する | [照会と確認](lookup.md#check) |
| `/B2CInvoice/InvoicePrint` | 印刷用の発票へのリンクを取得する | [照会と確認](lookup.md#print) |

## すべての呼び出しに共通するルール {#rules}

- **ボディは JSON のエンベロープです。** 加盟店 ID、タイムスタンプ、そして `Data` という名前の暗号化された文字列 1 つが入ります。実際のリクエストフィールドは `Data` の中にあります。[Data の暗号化](encryption.md)を参照してください。
- **タイムスタンプには有効期限があります。** `RqHeader.Timestamp` は秒単位の Unix 時間で、ECPay の時刻との差が 10 分を超えるリクエストは、進んでいても遅れていても拒否されます。
- **成功には 2 つの段階があります。** `TransCode` は、ECPay がエンベロープを読み取れたかどうかを表します。復号した `Data` の中にある `RtnCode` は、操作が成功したかどうかを表します。どちらも `1` でなければなりません。
- **金額は税込の新台湾ドル（TWD）です。** 台湾の消費者向け価格は、5% の営業税（營業稅）を含めて表示されます。このガイドの例も、同じように税込の価格を送信します。
- **日付は台湾時間です**（UTC+8）。

## フィールド名 {#fields}

[ECPay 電子発票のフィールド一覧](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-invoice.ja.md)では、すべてのフィールドについて、中国語名とわかりやすい説明を確認できます。
