---
title: NewebPay 決済
nav: 概要
description: NewebPay の MPG 決済 API が ECPay とどう違うかを説明します。ホスト、エンドポイント、暗号化された TradeInfo、コールバックの内容、そして NewebPay のマニュアルと実際のサーバーの動作が食い違う点を取り上げます。
---

> これらのページは、NewebPay の連携マニュアル（バージョン `NDNF-1.2.6`）と、NewebPay 公式のプラグインやほかの連携実装からわかるサーバーの動作をもとに書いています。次のページの暗号化とハッシュは、マニュアルのサンプル値を正確に再現していますが、私たち自身は、まだこれらのリクエストを NewebPay に対して実行していません。[マニュアルと実際の動作の違い](#drift)を読んだうえで、フィールドの一覧は、加盟店の管理画面から入手できる最新のマニュアルと照らし合わせて確認してください。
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
| サーバーがコールバックに正しく応答できなかった場合 | あとで再送される | 3 回再送され、それ以降は送られない |
| サーバーへのコールバックの送信先 | `ReturnURL` | `NotifyURL`。NewebPay の `ReturnURL` は、購入者のブラウザーが戻ってくる URL です。 |

## 環境 {#environments}

| | テスト環境 | 本番環境 |
| --- | --- | --- |
| API ホスト | `https://ccore.newebpay.com` | `https://core.newebpay.com` |
| 加盟店サイト | `https://cwww.newebpay.com` | `https://www.newebpay.com` |

共用のテスト加盟店はありません。テストサイトで会員アカウントを登録し、店舗を作成して、その店舗の API 設定から加盟店 ID（`MS` で始まります）、`HashKey`、`HashIV` をコピーします。サイトは中国語のみで、登録には台湾の携帯電話番号が必要です。手順は [Sandbox setup](https://github.com/randomizor/taiwan_payments/blob/main/docs/sandbox-setup.md#newebpay-register-a-test-merchant)（英語）で順を追って説明しています。

## エンドポイント {#endpoints}

| パス | 呼び出し元 | 用途 |
| --- | --- | --- |
| `/MPG/mpg_gateway` | 購入者のブラウザー | 決済を開始する |
| `/API/QueryTradeInfo` | 自社のサーバー | 注文の状態を問い合わせる |
| `/API/CreditCard/Cancel` | 自社のサーバー | カードのオーソリ（与信）を取り消す |
| `/API/CreditCard/Close` | 自社のサーバー | カード決済の売上確定（請款）または返金を行う |
| `/API/EWallet/refund` | 自社のサーバー | 電子ウォレット決済を返金する |

## 決済の開始 {#checkout}

ブラウザーが、4 つのフィールドを持つフォームを `/MPG/mpg_gateway` に POST します。

| フィールド | 値 |
| --- | --- |
| `MerchantID` | 加盟店 ID |
| `TradeInfo` | 暗号化した注文。[TradeInfo と TradeSha](trade-info.md) を参照してください。 |
| `TradeSha` | `TradeInfo` のハッシュ |
| `Version` | `2.3` |

このフォームは、購入者のブラウザーが、独立したページとして送信しなければなりません。リクエストがサーバーから送られた場合や、プロキシを経由した場合、iframe の中にある場合、NewebPay は `MPG02005` を返します。

注文そのものは、URL エンコードしたクエリ文字列として `TradeInfo` の中に入れます。どの注文にも必要なフィールドは、次のとおりです。

| フィールド | ルール |
| --- | --- |
| `MerchantID` | 加盟店 ID。ここにも入れます |
| `RespondType` | `JSON`。NewebPay が返すデータの形式を指定します。 |
| `TimeStamp` | 秒単位の Unix 時間。NewebPay は、120 秒を超えてずれているリクエストを拒否します。 |
| `Version` | `2.3`。外側と同じ値です |
| `MerchantOrderNo` | 自社の注文番号。英字、数字、アンダースコアが使え、最大 30 文字で、一意でなければなりません。誰も支払わなかった決済でも、番号は使用済みになります。もう一度送ると、`MPG03008` で拒否されます。 |
| `Amt` | 新台湾ドル（TWD）の整数 |
| `ItemDesc` | 注文の説明。最大 50 文字 |
| `NotifyURL` | NewebPay のサーバーが結果を POST する URL |
| `ReturnURL` | 支払い後に購入者のブラウザーが送られる URL |

支払い方法は、1 つずつ有効にします。`CREDIT`、`WEBATM`、`VACC`、`CVS`、`BARCODE` といったフィールドを `1` にしてください。どれも送らなければ、NewebPay の管理画面でその店舗に対して有効になっている支払い方法が、すべてページに表示されます。

> `NotifyURL` と `ReturnURL` に同じ URL を使わないでください。一方は NewebPay のサーバーから、もう一方は購入者のブラウザーから呼び出されます。どちらにも結果が届くので、エンドポイントが 1 つだと注文を 2 回処理することになります。
{: .warning}

## コールバック {#callback}

NewebPay のサーバーが、`NotifyURL` にフォームを POST します。

| フィールド | 意味 |
| --- | --- |
| `Status` | `SUCCESS` またはエラーコードです。`TradeInfo` の中にある値の写しで、ハッシュの対象にはなっていません。 |
| `MerchantID` | 加盟店 ID |
| `TradeInfo` | 結果。リクエストと同じ方法で暗号化されています |
| `TradeSha` | `TradeInfo` のハッシュ |
| `Version` | API のバージョン |

次の順序で処理します。

1. 受け取った `TradeInfo` と、自分のキーおよび IV から、**`TradeSha` を再計算します**。一致しない場合は、処理を止めます。
2. **`TradeInfo` を復号し**、パディングは自分で取り除きます。方法は[次のページ](trade-info.md#reading)で説明しています。`RespondType` が `JSON` の場合、中身は JSON オブジェクトです。`Status` と `Message` のほか、`MerchantOrderNo`、`Amt`、`TradeNo`、`PaymentType`、`PayTime` を含む `Result` を持ちます。
3. 外側の値ではなく、**復号した `Status` を信頼します**。ハッシュで保護されているのは、暗号化された部分だけです。
4. **実際に入金されたことを確認します。** 決済が完了すると `Status` は `SUCCESS` になりますが、ATM の振込先口座やコンビニの支払いコードが発行されただけで、まだ誰も支払っていないときも同じ値になります。注文を支払い済みとして扱うのは、`Status` が `SUCCESS` で、かつ `PayTime` に時刻が入っているときだけにしてください。後払い（BNPL）の決済では、さらに `TradeStatus` が `1` であることも必要です。
5. 想定していた金額と **`Amt` を比較し**、更新処理は冪等にします。
6. **HTTP 200 で応答します。** ボディの内容は問われません。リダイレクトは失敗として扱われます。

200 で応答されなかった通知を、NewebPay はあと 3 回試し、加盟店にメールを送って、それきり諦めます。この動作を観察した連携実装によると、再試行は数秒おきに届くので、タイミングの悪いデプロイがあると通知は失われます。いつまでも未払いのままの注文は、次のセクションの方法で NewebPay に問い合わせてください。

## 注文の照会 {#query}

`/API/QueryTradeInfo` は、暗号化しない通常のフォームフィールドを受け取ります。`MerchantID`、`Version` `1.3`、`RespondType`、`TimeStamp`、`MerchantOrderNo`、`Amt`、そして `CheckValue` です。`TradeInfo` は使いません。ハッシュは、決まった順序で並べたフィールドから作ります。リクエストとレスポンスでは、この順序が異なります。

| | SHA-256 でハッシュ化し、大文字にする文字列 |
| --- | --- |
| 自分で送信する `CheckValue` | `IV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&Key=<HashKey>` |
| NewebPay が返す `CheckCode` | `HashIV=<HashIV>&Amt=<Amt>&MerchantID=<MerchantID>&MerchantOrderNo=<MerchantOrderNo>&TradeNo=<TradeNo>&HashKey=<HashKey>` |

どちらも IV で始まってキーで終わり、`TradeSha` とは順序が逆であること、そして 2 つの文字列では、キーと IV の名前さえ同じではないことに注意してください。レスポンスを信用する前に、`CheckCode` を検証してください。

レスポンスの `TradeStatus` は、`0` が未払い、`1` が支払い済み、`2` が失敗、`3` が取り消し、`6` が返金済みです。NewebPay が見たことのない注文番号を問い合わせると、`TRA10021` が返ります。購入者が決済ページまで進まなかった場合には、これは正常な応答です。存在しない番号を 1 時間のうちに何度も問い合わせると、NewebPay は `TRA10071` を返し、その加盟店の照会機能を 4 時間ロックします。そのため、購入者を実際に NewebPay へ送った注文だけを問い合わせてください。

## マニュアルと実際の動作の違い {#drift}

NewebPay のマニュアルとサーバーの動作は、いつも一致するとは限りません。以下の違いは、NewebPay 公式の WooCommerce プラグインと、ほかの連携実装が公開しているコールバックの内容や障害報告にもとづいています。私たち自身は、まだ NewebPay に対して確認できていません。

| 項目 | マニュアルの記載 | 連携実装で確認されている動作 |
| --- | --- | --- |
| パディング | AES-256-CBC と PKCS7 | NewebPay が送るデータは、公式プラグインと同じく 32 バイトのブロックに合わせてパディングされています。コールバックのおよそ半分は末尾に 17 から 32 バイトのパディングが付き、ライブラリの自動処理では拒否されます。 |
| 支払い済み | 決済が成功すると `Status` は `SUCCESS` になる | 支払いコードが発行されたときにも `SUCCESS` が届きますが、`PayTime` はありません |
| `Status` | `SUCCESS` またはエラーコード | NewebPay のプラグインは、支払いコードが発行された場合の `CUSTOM` も処理しています |
| `ExpireTime` | `235959` | `23:59:59` |
| 照会で返る、未払いの注文の `PayTime` | 記載なし | 空の値ではなく、`0000-00-00 00:00:00` です |
| `Version` | `2.3` を要求し、古いバージョンには `MPG02010` を返すとしているが、サンプルは `2.0` を送っている | `2.0` もまだ受け付けられているようです。`2.3` を送ってください。 |
| ウォレットの名前 | ある章では `EZPALIPAY` と `EZPWECHAT`、別の章では `EZALIPAY` と `EZWECHAT` | `PaymentType` では、どちらのつづりも受け付けてください |
| 自社のサーバーから送るリクエスト | 記載なし | いくつかの HTTP ライブラリの既定の `User-Agent` に対して、NewebPay のネットワークエッジは HTTP 403 と HTML のページを返します。独自の名前を送ってください。 |

[taiwan_payments の NewebPay に関する説明](https://github.com/randomizor/taiwan_payments/blob/main/docs/newebpay-payments.md)（英語）には、さらに多くの違いと、それぞれに対するこの gem の対応がまとめてあります。
