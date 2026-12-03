---
title: 決済リクエストの作成
description: 決済を開始するために、購入者のブラウザーが ECPay に POST するフォームを説明します。必須フィールド、支払い方法、実行できる例、注文が拒否される原因になる間違いを取り上げます。
---

決済リクエストは、購入者のブラウザーが ECPay に POST する HTML フォームです。ECPay は決済ページを返すので、このリクエストをサーバーから送ることはできません。サーバーの役割は、フィールドを組み立てて署名し、自動で送信されるフォームを出力することです。

## リクエスト {#request}

| | |
| --- | --- |
| メソッド | `POST`（ブラウザーが送信します） |
| テスト環境 | `https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| 本番環境 | `https://payment.ecpay.com.tw/Cashier/AioCheckOut/V5` |
| ボディ | `application/x-www-form-urlencoded` |
| レスポンス | ECPay の決済ページ（HTML） |

## 必須フィールド {#required}

| フィールド | 中国語名 | ルール |
| --- | --- | --- |
| `MerchantID` | 特店編號 | 加盟店 ID です。 |
| `MerchantTradeNo` | 特店訂單編號 | 自社で決める注文番号です。1〜20 文字の英数字で、一意でなければなりません。ECPay は、一度受け取った番号を、そのときの試行が失敗していても拒否します。 |
| `MerchantTradeDate` | 特店交易時間 | 注文の作成日時です。台湾時間で、`yyyy/MM/dd HH:mm:ss` の形式で指定します。 |
| `PaymentType` | 交易類型 | 常に `aio` です。 |
| `TotalAmount` | 交易金額 | 新台湾ドル（TWD）の整数です。小数点は付けません。 |
| `TradeDesc` | 交易描述 | 注文の説明です。長さの上限は 200 文字です。安全のため、バイト数で数えてください。中国語の文字は 1 文字で 3 バイトになります。 |
| `ItemName` | 商品名稱 | 決済ページに表示される商品名です。長さの上限は 400 文字で、数え方は同じです。複数の商品は `#` で区切ります。 |
| `ReturnURL` | 付款完成通知回傳網址 | ECPay のサーバーが決済結果を POST する URL です。[コールバック](callbacks.md)を参照してください。 |
| `ChoosePayment` | 選擇預設付款方式 | 提示する支払い方法です。`ALL` にすると購入者が選べます。 |
| `EncryptType` | CheckMacValue 加密類型 | 常に `1` です。SHA-256 を意味します。 |
| `CheckMacValue` | 檢查碼 | ほかのすべてのフィールドに対する[署名](check-mac-value.md)です。 |

## 支払い方法 {#methods}

| `ChoosePayment` | 購入者に表示されるもの |
| --- | --- |
| `ALL` | 契約で利用できるすべての支払い方法。購入者が 1 つを選びます。 |
| `Credit` | クレジットカード |
| `ATM` | 1 回限りの ATM 振込用バーチャル口座（虛擬帳號）への振込 |
| `CVS` | 店頭端末で支払うためのコンビニ決済コード（超商代碼） |
| `BARCODE` | レジで支払うためのコンビニバーコード（超商條碼） |
| `WebATM` | カードリーダーを使ったキャッシュカードでの支払い |
| `ApplePay` | Apple Pay |
| `TWQR` | TWQR のモバイル決済 |
| `BNPL` | 後払い（Buy Now, Pay Later） |
| `WeiXin` | WeChat Pay |
| `DigitalPayment` | そのほかのデジタルウォレット |

どの支払い方法が使えるかは、ECPay との契約内容によって決まります。`ALL` を指定した場合は、`IgnorePayment` を渡すと一部を非表示にできます。たとえば `IgnorePayment=BARCODE#WebATM` のように指定します。

ATM、CVS、BARCODE は即時に完了しません。購入者はまず支払いに必要な情報を受け取り、あとで支払います。数日後になることもあります。その場合に何が届くかは、[コールバック](callbacks.md#payment-codes)で説明しています。

## 任意フィールド {#optional}

| フィールド | 用途 |
| --- | --- |
| `ClientBackURL` | ECPay のページに「ショップに戻る」リンクを追加します。決済結果は渡されません。 |
| `OrderResultURL` | 支払い後、ECPay の結果ページが表示される代わりに、購入者のブラウザーが決済結果とともにここへ POST されます。`ReturnURL` と同じ URL にしてはいけません。 |
| `PaymentInfoURL` | ECPay のサーバーが、発行した ATM 振込用のバーチャル口座またはコンビニ決済コードを POST する URL です。 |
| `ClientRedirectURL` | ECPay のページが表示される代わりに、購入者のブラウザーが ATM 振込用のバーチャル口座またはコンビニ決済コードとともにここへ POST されます。 |
| `IgnorePayment` | `ChoosePayment` が `ALL` のときに非表示にする支払い方法です。`#` でつなぎます。 |
| `Language` | 決済ページの言語です。`ENG`、`JPN`、`KOR`、または簡体字中国語の `CHI` のいずれかで、省略すると繁体字中国語になります。 |
| `CustomField1`〜`CustomField4` | 自由に使えるデータで、それぞれ最大 50 文字です。コールバックでそのまま返されます。 |
| `NeedExtraPaidInfo` | `Y` にすると、カード番号の一部や銀行コードなどの詳細がコールバックに追加されます。 |
| `ExpireDate` | ATM 振込の支払い猶予日数です。1〜60 を指定します。 |
| `StoreExpireDate` | コンビニでの支払い猶予時間です。`CVS` の場合は分単位、`BARCODE` の場合は日単位です。 |
| `CreditInstallment` | 提示する分割払いの回数です。たとえば `3,6,12` のように指定します。 |
| `StoreID` | 自社の支店コードまたは店舗コードです。コールバックでそのまま返されます。 |

そのほかのフィールドは、[用語集](https://github.com/randomizor/taiwan_payments/blob/main/docs/glossary/ecpay-payment.ja.md)で説明しています。

## 例 {#example}

どちらのタブも、ECPay のテスト加盟店に対する 100 新台湾ドルの注文を作り、`checkout.html` を書き出します。このファイルをブラウザーで開くと、ECPay の決済ページに移動します。

{{example ecpay/checkout}}

署名が正しければ、ECPay は決済ページを返します。ページのタイトルは「選擇支付方式」（支払い方法の選択）です。署名が間違っている場合も ECPay は HTTP 200 を返しますが、ページのタイトルは「交易失敗」（取引失敗）になり、`CheckMacValue Error.` と表示されます。成功と失敗をステータスコードで見分けないでください。

## よくある間違い {#pitfalls}

- **サーバーから POST する。** レスポンスは、人が見るための Web ページです。フォームは、購入者のブラウザーから送信する必要があります。
- **注文番号を使い回す。** 購入者が支払いをやり直すときは、新しい `MerchantTradeNo` が必要です。試行ごとに接尾辞を付け、自社の注文との対応を保存しておいてください。
- **小数の金額を送る。** `TotalAmount` に指定できるのは整数だけです。`100.0` ではなく `100` を送ってください。
- **ローカル時刻や UTC を使う。** `MerchantTradeDate` は台湾時間です。
- **ECPay からアクセスできない `ReturnURL` を指定する。** ポート 80 または 443 の公開 URL でなければなりません。`localhost` は使えません。開発中はトンネルを起動し、その URL を渡してください。
- **`ReturnURL` と `OrderResultURL` に同じ URL を使う。** どちらにも同じフィールドが届きます。エンドポイントが 1 つだと注文を 2 回処理することになり、購入者には `1|OK` という文字列が表示されます。
- **上限を超える長さのテキストを送る。** ECPay は、署名の計算が済んだあとで `TradeDesc` と `ItemName` を切り詰め、その結果、署名を拒否します。署名する前に短くしておいてください。
- **フォームをエスケープしない。** Shell タブでは、そのまま HTML に書き込んでも安全な値を使っています。実際の商品名はそうではありません。フォームを出力するときは、すべての値をエスケープしてください。
