---
title: NewebPay 決済
nav: 概要
description: NewebPay の MPG 決済 API が ECPay とどう違うかを説明します。ホスト、エンドポイント、暗号化された TradeInfo、そしてコールバックの内容を取り上げます。
---

> これらのページは、NewebPay の連携マニュアルをもとに書いています。次のページの暗号化とハッシュは、マニュアルのサンプル値を正確に再現していますが、リクエストは、まだ NewebPay のサーバーに対して実行していません。フィールドの一覧は出発点として扱い、加盟店の管理画面から入手できる最新のマニュアルと照らし合わせて確認してください。
{: .warning}

NewebPay（藍新金流）は、自社でホストする決済ページを MPG と呼んでいます。「multi payment gateway」の略です。全体の構造は ECPay と同じです。購入者のブラウザーが署名済みの注文を NewebPay に POST し、購入者はそこで支払い、NewebPay のサーバーが結果を自社のサーバーに知らせます。異なるのは、メッセージを保護する方法です。

## ECPay との比較 {#compared}

| | ECPay | NewebPay |
| --- | --- | --- |
| リクエストの保護方法 | フィールドは平文で、[CheckMacValue](../ecpay/check-mac-value.md) のハッシュを付ける | フィールドを暗号化して [`TradeInfo`](trade-info.md) に入れ、暗号文のハッシュである `TradeSha` を付ける |
| 暗号方式 | 決済では使わない | AES-256-CBC |
| `HashKey` と `HashIV` の長さ | 16 文字と 16 文字 | 32 文字と 16 文字 |
| テスト加盟店 | 公開されており、共用 | 自分で登録する |
| コールバックへの応答 | `1\|OK` という文字列 | HTTP 200 であれば何でもよい |
| サーバーへのコールバックの送信先 | `ReturnURL` | `NotifyURL`。NewebPay の `ReturnURL` は、購入者のブラウザーが戻ってくる URL です。 |

## 環境 {#environments}

| | テスト環境 | 本番環境 |
| --- | --- | --- |
| API ホスト | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| 加盟店サイト | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

共用のテスト加盟店はありません。テストサイトで会員アカウントを登録し、店舗を作成して、その店舗の API 設定から加盟店 ID（`MS` で始まります）、`HashKey`、`HashIV` をコピーします。サイトは中国語のみで、登録には台湾の携帯電話番号が必要です。手順は [Sandbox setup](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md)（英語）で順を追って説明しています。

## エンドポイント {#endpoints}

| パス | 呼び出し元 | 用途 |
| --- | --- | --- |
| `/MPG/mpg_gateway` | 購入者のブラウザー | 決済を開始する |
| `/API/QueryTradeInfo` | 自社のサーバー | 注文の状態を問い合わせる |
| `/API/CreditCard/Cancel` | 自社のサーバー | カードのオーソリ（与信）を取り消す |
| `/API/CreditCard/Close` | 自社のサーバー | カード決済の売上確定（請款）または返金を行う |

## 決済の開始 {#checkout}

ブラウザーが、4 つのフィールドを持つフォームを `/MPG/mpg_gateway` に POST します。

| フィールド | 値 |
| --- | --- |
| `MerchantID` | 加盟店 ID |
| `TradeInfo` | 暗号化した注文。[TradeInfo と TradeSha](trade-info.md) を参照してください。 |
| `TradeSha` | `TradeInfo` のハッシュ |
| `Version` | `2.0` |

注文そのものは、URL エンコードしたクエリ文字列として `TradeInfo` の中に入れます。どの注文にも必要なフィールドは、次のとおりです。

| フィールド | ルール |
| --- | --- |
| `MerchantID` | 加盟店 ID。ここにも入れます |
| `RespondType` | `JSON`。NewebPay が返すデータの形式を指定します。 |
| `TimeStamp` | 秒単位の Unix 時間。NewebPay は、120 秒を超えてずれているリクエストを拒否します。 |
| `Version` | `2.0` |
| `MerchantOrderNo` | 自社の注文番号。英字、数字、アンダースコアが使え、最大 30 文字で、一意でなければなりません。 |
| `Amt` | 新台湾ドル（TWD）の整数 |
| `ItemDesc` | 注文の説明。最大 50 文字 |
| `NotifyURL` | NewebPay のサーバーが結果を POST する URL |
| `ReturnURL` | 支払い後に購入者のブラウザーが送られる URL |

> `NotifyURL` と `ReturnURL` に同じ URL を使わないでください。一方は NewebPay のサーバーから、もう一方は購入者のブラウザーから呼び出されます。どちらにも結果が届くので、エンドポイントが 1 つだと注文を 2 回処理することになります。
{: .warning}

## コールバック {#callback}

NewebPay のサーバーが、`NotifyURL` にフォームを POST します。

| フィールド | 意味 |
| --- | --- |
| `Status` | 決済が成功した場合は `SUCCESS` です。それ以外の場合はエラーコードが入ります。 |
| `MerchantID` | 加盟店 ID |
| `TradeInfo` | 結果。リクエストと同じ方法で暗号化されています |
| `TradeSha` | `TradeInfo` のハッシュ |
| `Version` | API のバージョン |

次の順序で処理します。

1. 受け取った `TradeInfo` と、自分のキーおよび IV から、**`TradeSha` を再計算します**。一致しない場合は、処理を止めます。
2. **`TradeInfo` を復号します。** `RespondType` が `JSON` の場合、中身は JSON オブジェクトです。`Status` と `Message` のほか、`MerchantOrderNo`、`Amt`、`TradeNo`、`PaymentType`、`PayTime` を含む `Result` を持ちます。
3. 外側の値ではなく、**復号した `Status` を信頼します**。ハッシュで保護されているのは、暗号化された部分だけです。
4. 想定していた金額と **`Amt` を比較し**、更新処理は冪等にします。
5. **HTTP 200 で応答します。**

## 注文の照会 {#query}

`/API/QueryTradeInfo` は、暗号化しない通常のフォームフィールドを受け取ります。`MerchantID`、`Version` `1.3`、`RespondType`、`TimeStamp`、`MerchantOrderNo`、`Amt`、そして `CheckValue` です。`TradeInfo` は使いません。ハッシュは、決まった順序で並べたフィールドから作ります。リクエストとレスポンスでは、この順序が異なります。

| | SHA-256 でハッシュ化し、大文字にする文字列 |
| --- | --- |
| 自分で送信する `CheckValue` | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| NewebPay が返す `CheckCode` | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

どちらも IV で始まってキーで終わり、`TradeSha` とは順序が逆であること、そして 2 つの文字列では、キーと IV の名前さえ同じではないことに注意してください。レスポンスを信用する前に、`CheckCode` を検証してください。
