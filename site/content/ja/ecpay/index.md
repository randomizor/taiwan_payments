---
title: ECPay 決済
nav: 概要
description: ECPay のオールインワン決済 API の全体像です。ホスト、エンドポイント、テスト加盟店、そしてすべてのリクエストに共通するルールを説明します。
---

ECPay（綠界科技）は、この製品を全方位金流、または「all in one」を略して AIO と呼んでいます。購入者を、ECPay がホストする決済ページへ送ります。購入者はそこで支払い方法を選んで支払い、ECPay がその結果をサーバーに知らせます。

## 流れ {#flow}

1. サーバーが注文のフィールドを組み立て、[CheckMacValue](check-mac-value.md) の署名を付けます。
2. 購入者のブラウザーが、そのフィールドを ECPay に POST します。[決済リクエストの作成](checkout.md)を参照してください。
3. 購入者が ECPay のページで支払います。
4. ECPay のサーバーが、結果を `ReturnURL` に POST します。自社のサーバーでこれを検証し、`1|OK` と応答します。[コールバック](callbacks.md)を参照してください。
5. コールバックが届かない場合は、[照会](query.md)で ECPay に問い合わせます。

## 環境 {#environments}

| | テスト環境（stage） | 本番環境 |
| --- | --- | --- |
| ホスト | `https://payment-stage.ecpay.com.tw` | `https://payment.ecpay.com.tw` |
| 加盟店の管理画面 | `https://vendor-stage.ecpay.com.tw` | `https://vendor.ecpay.com.tw` |
| 認証情報 | 下記の公開テスト加盟店 | 管理画面で取得する自社のもの |

ECPay は、テスト環境用のテスト加盟店を公開しています。次の値は ECPay のドキュメントに掲載されているもので、秘密情報ではありません。

| MerchantID | HashKey | HashIV |
| --- | --- | --- |
| `3002607` | `pwFHCqoQZGmho4w6` | `EkRm7iFT261dpevs` |

テスト環境で支払うには、ECPay のテストカードを使います。カード番号は `4311-9522-2222-2222`、有効期限は将来の任意の年月、セキュリティコードは `222`、SMS の認証コードは `1234` です。

> テスト環境は、ECPay と連携するすべての開発者が共用しています。実在する購入者のデータを送らないでください。
{: .warning}

## エンドポイント {#endpoints}

| パス | 呼び出し元 | 用途 | ページ |
| --- | --- | --- | --- |
| `/Cashier/AioCheckOut/V5` | 購入者のブラウザー | 決済を開始する | [決済リクエストの作成](checkout.md) |
| `/Cashier/QueryTradeInfo/V5` | 自社のサーバー | 注文の状態を問い合わせる | [注文の照会](query.md) |
| `/CreditDetail/DoAction` | 自社のサーバー | カード決済の売上確定（請款）または返金を行う | [カードの売上確定と返金](card-actions.md) |

ECPay の側からも、決済リクエストの作成時に渡した URL に対して呼び出しがあります。これについては[コールバック](callbacks.md)で説明します。

## すべてのメッセージに共通するルール {#rules}

- **リクエストはフォームの POST です。** メソッドは `POST`、ボディは UTF-8 の `application/x-www-form-urlencoded` です。JSON は一切使いません。
- **すべてに署名が付きます。** リクエスト、コールバック、照会のレスポンスのそれぞれに、ほかのすべてのフィールドから計算した `CheckMacValue` が付きます。[CheckMacValue](check-mac-value.md) を参照してください。
- **サーバー間のレスポンスはプレーンテキストです。** 照会に対しては、`Name=Value` の組を `&` でつないだものが返ります。値は URL エンコードされていません。
- **金額は新台湾ドル（TWD）の整数です。** 補助単位はありません。`1200` と送り、`1200.00` とは送らないでください。
- **時刻は台湾時間です**（UTC+8、夏時間なし）。形式は `yyyy/MM/dd HH:mm:ss` です。
- **キーは、製品と環境の組み合わせごとに別のものです。** 決済用のキーは[電子発票](../ecpay-invoice/index.md)（電子發票）には使えず、テスト環境のキーは本番環境では使えません。

## フィールド名 {#fields}

ECPay のパラメーター名は英語ですが、それを説明するドキュメントはほとんどが中国語です。[ECPay 決済のフィールド一覧](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.ja.md)では、すべてのフィールドについて、中国語名とわかりやすい説明を確認できます。
