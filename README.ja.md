# taiwan_payments

[English](README.md) | [繁體中文](README.zh-TW.md) | **日本語**

[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-ffdd00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/randomizor)

Ruby で台湾の決済を受け付け、電子発票（電子發票）を発行できます。現在は ECPay（綠界科技）の決済と電子発票に対応しています。NewebPay（藍新金流）の決済と ezPay（簡單付）の電子発票には、実験的に対応しています。

```ruby
payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay の公開テスト加盟店。アカウント登録は不要です
form = payments.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  items: ["Oolong tea x2"], return_url: "https://shop.example/webhooks/ecpay/payment")
form.to_html # これを購入者のブラウザーに送ると、ECPay の決済ページに移動します
```

## この gem を選ぶ理由

- **1 分で動きます。** ECPay の公開テスト加盟店を組み込んであるので、アカウントを作る前から決済と発票の発行を試せます。
- **決済と電子発票をまとめて扱えます。** 台湾で販売するには両方が必要です。決済を受け、その取引に対して、政府が定める統一発票（統一發票）を発行します。
- **中国語が読めない人にも、読める人にも使いやすくしています。** API とドキュメントは英語が基本です。エラーメッセージは英語・中国語・日本語で用意しています。[用語集](docs/glossary/)では、ベンダーのすべてのフィールドについて、中国語名と意味を確認できます。
- **依存ライブラリはありません。** 標準ライブラリだけで動く素の Ruby です。Rails 連携は、Rails があるときだけ読み込まれます。
- **推測ではなく、検証しています。** 署名と暗号化は、ECPay が公開しているテストベクターで検証済みです。すべての API 呼び出しを ECPay のテスト環境で実行し、その実際のレスポンスを spec のフィクスチャにしています。行カバレッジと分岐カバレッジはどちらも 100% です。
- **既定で安全です。** コールバック（Webhook 通知）は、署名検証を通過するまで読めません。キーと購入者の情報は、ログではマスクされます。お金が動く処理は、自動ではリトライしません。
- **テストしやすくしています。** ヘルパーを使うと、正しく署名された偽のコールバックと、暗号化された偽の API レスポンスを作れます。アプリの spec にネットワークは必要ありません。

| | 決済 | 電子発票 |
| --- | --- | --- |
| ECPay | 対応済み | 対応済み。B2C API が対象で、会社の統一編号（統一編號）付きの発票も発行できます。 |
| NewebPay | [実験的に対応](#newebpay実験的な対応) | |
| ezPay | | [実験的に対応](#ezpay実験的な対応) |

台湾の決済が初めての方は、まず[台湾決済入門](docs/taiwan-payments-101.ja.md)を読んでください。キャリア（載具）、統一編号、コンビニ決済、統一発票の宝くじを 10 分で説明しています。

Ruby 以外の言語を使う場合は、[API ガイド](https://randomizor.github.io/taiwan_payments/ja/)を参照してください。同じリクエスト、署名、コールバックを、どの言語でも使えるように、curl、PHP、Node.js、Python、Go の実行できる例付きで説明しています。英語、繁体字中国語、日本語で読めます。[用語集](https://randomizor.github.io/taiwan_payments/ja/glossary.html)では、載具、折譲、字軌などの用語を中国語、英語、日本語で対照できます。

## インストール

```ruby
# Gemfile
gem "taiwan_payments"
```

Ruby 3.2 以降が必要です。Rails は必須ではありません。Rails 7.1 から 8.1 までをテストしています。

## Rails でのクイックスタート

```sh
bin/rails generate taiwan_payments:install
```

このコマンドは、`config/initializers/taiwan_payments.rb`、`Webhooks::EcpayController`、そのルートを生成します。本番環境以外では、initializer は ECPay のテスト加盟店を使います。本番環境では、Rails credentials からキーを読み込みます。

購入者を決済ページへ送ります。

```ruby
class CheckoutsController < ApplicationController
  def create
    order = current_user.orders.find(params[:order_id])
    @form = TaiwanPayments.ecpay_payments.checkout(
      order_no: order.number,
      amount: order.total,
      description: "Order #{order.number}",
      items: order.line_items.map(&:name),
      return_url: webhooks_ecpay_payment_url,
      client_back_url: order_url(order)
    )
  end
end
```

```erb
<%# app/views/checkouts/create.html.erb %>
<%= taiwan_payments_form(@form) %>
```

購入者が支払いを終えると、ECPay がサーバーを呼び出します。

```ruby
module Webhooks
  class EcpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = ecpay_payment_notification # 検証済み。検証に失敗したリクエストには 400 を返します
      order = Order.find_by!(number: notification.order_no)
      order.mark_paid!(trade_no: notification.trade_no) if notification.paid? && !order.paid?
      render_ecpay_ack # ECPay は "1|OK" を受け取るまで再送します
    end
  end
end
```

`return_url` には、ECPay からアクセスできる公開 URL が必要です。開発中は ngrok や cloudflared などのトンネルを使ってください。[Webhooks](docs/webhooks.md) では、3 種類のコールバックと、注文の取りこぼしにつながる間違いを説明しています。[Rails](docs/rails.md) では、ヘルパー、concern、ジェネレーターを説明しています。

## 決済

<!-- runnable -->
```ruby
require "taiwan_payments"

payments = TaiwanPayments::ECPay::PaymentClient.sandbox
# 自分のキーを使う場合：
# TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "...", hash_key: "...", hash_iv: "...", env: :production)

form = payments.checkout(
  order_no: "ORD1001",                 # 自社で決める注文番号。一意で、英数字 20 文字まで
  amount: 1200,                        # 新台湾ドル（TWD）の整数
  description: "Order 1001",
  items: ["Oolong tea x2", "Shipping"],
  return_url: "https://shop.example/webhooks/ecpay/payment",
  payment_method: :credit              # ほかに :atm、:cvs、:barcode、:web_atm、:apple_pay など。既定値は :all
)

form.action_url             # => "https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"
form.fields["TotalAmount"]  # => "1200"
form.fields["ChoosePayment"] # => "Credit"
```

ECPay は、購入者のブラウザーからフォームの POST として届いた決済リクエストだけを受け付けます。そのため、この gem は ECPay を直接呼び出さず、フォームを返します。`form.to_html` を出力するか、`form.action_url` と `form.fields` から自分でフォームを組み立ててください。

コールバックが届いたら、POST されたフィールドを `notification` に渡します。ECPay が加盟店のキーで署名したデータでなければ、`TaiwanPayments::SignatureError` が発生します。

<!-- runnable -->
```ruby
require "taiwan_payments/testing" # ここでは ECPay の代わりに、署名付きのコールバックを作ります
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

notification = payments.notification(params)
notification.paid?          # => true
notification.order_no       # => "ORD1001"
notification.amount         # => 1200
notification.payment_method # => :credit
notification.status         # => :paid
notification.ack            # => "1|OK"
```

`status` は `:paid`、`:awaiting_payment`、`:simulated`、`:failed` のいずれかです。`:awaiting_payment` は、ATM 振込用のバーチャル口座またはコンビニ決済コード（超商代碼）が発行済みで、購入者の支払いを待っている状態です。`:simulated` は、ECPay の管理画面で誰かが「支払いシミュレーション」（模擬付款）ボタンを押したことを表し、お金は動いていません。

コールバックが届かない場合は、ECPay に照会します。

<!-- runnable -->
```ruby
trade = payments.query(order_no: "ORD1001") # ECPay にその注文がない場合は nil
trade.paid?    # => true
trade.amount   # => 1200
trade.trade_no # => "2612031748190001"
```

クレジットカード決済は `payments.refund(order_no:, trade_no:, amount:)` で返金できます。すべてのオプション、各支払い方法、分割払い、売上確定（請款）と返金については、[ECPay payments](docs/ecpay-payments.md) を参照してください。

## 電子発票

発票の内容は一度だけ記述します。このモデルは ECPay に依存していないので、同じオブジェクトを [ezPay](#ezpay実験的な対応) でも使えます。

<!-- runnable -->
```ruby
invoice = TaiwanPayments::Invoice.new(
  order_no: "ORD1001",
  buyer: {email: "buyer@example.com"},
  items: [
    {name: "Oolong tea", quantity: 2, unit_price: 500},
    {name: "Shipping", unit_price: 50}
  ]
)
invoice.total # => 1050

invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox
result = invoices.issue(invoice)
result.invoice_no    # => "OQ13570511"
result.random_number # => "5248"
```

購入者が発票をどう受け取るかは、初めての人が戸惑いやすい部分です。モデルは一般的な既定値を選びます。必要に応じて上書きできます。

| 購入者の状況 | 渡す引数 | 結果 |
| --- | --- | --- |
| 特に指定しない | なし | ECPay の会員キャリア（會員載具）に保存されます。ECPay が購入者にメールを送ります。 |
| モバイルバーコード（手機條碼）を持っている | `carrier: "/ABC+123"` | 購入者自身のキャリアに保存されます。 |
| 発票を寄付したい | `donation_code: "168001"` | その慈善団体に寄付されます。 |
| 会社として購入する | `buyer: {tax_id: "53538851", name: "...", address: "...", email: "..."}` | 事業者向けの発票になり、印刷されます。 |
| 紙で受け取りたい | `print: true` と、購入者の氏名と住所 | 印刷されます。 |

返金時の発票の処理は 2 通りあります。2 か月の課税期間内であれば、発票を無効化（作廢）します。期間を過ぎた場合や一部返金の場合は、折譲（折讓、発行後の減額）を発行します。折譲はクレジットノートにあたります。

<!-- runnable -->
```ruby
invoices.void(invoice_no: "OQ13570511", issued_on: result.issued_at, reason: "Order cancelled") # => true

credit = invoices.allowance(invoice_no: "OQ13570511", issued_on: result.issued_at,
  items: [{name: "Shipping", unit_price: 50}], email: "buyer@example.com")
credit.remaining_amount # => 1000

record = invoices.find(order_no: "ORD1001") # 該当する発票がない場合は nil
record.voided? # => false
record.total   # => 1050
```

[ECPay e-invoices](docs/ecpay-invoices.md) では、課税区分、ゼロ税率の販売、発票の予約発行、印刷、寄付コード（愛心碼）とモバイルバーコードの確認を説明しています。

## NewebPay（実験的な対応）

> NewebPay 対応は実験的な段階です。公式仕様に基づいて実装し、オフラインでテスト済みですが、NewebPay のサンドボックスではまだ検証できていません。テスト用の認証情報をお持ちでしたら、ぜひご協力ください。

NewebPay（藍新金流）には公開のテスト加盟店がないため、ご自身のキーを使います。

```ruby
newebpay = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS12345678",
  hash_key: ENV.fetch("NEWEBPAY_HASH_KEY"), hash_iv: ENV.fetch("NEWEBPAY_HASH_IV"), env: :sandbox)

form = newebpay.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  notify_url: "https://shop.example/webhooks/newebpay/payment")

# notify_url に対応するアクションの中で：
notification = newebpay.notification(request.request_parameters) # TradeSha を検証し、TradeInfo を復号します
notification.paid? # 実際に入金されたときだけ true。支払いコードの発行だけでは true になりません
```

このクライアントは、注文の照会、カード決済の請求確定と返金、電子ウォレット決済の返金にも対応しています。`bin/rails generate taiwan_payments:install --newebpay` を実行すると、対応するコントローラーと設定が追加されます。

詳しくは [NewebPay payments](docs/newebpay-payments.md) をご覧ください。NewebPay のマニュアルと実際の挙動が食い違う箇所をすべて挙げています。テスト加盟店をお持ちであれば、末尾の [2 つのコマンド](docs/newebpay-payments.md#help-verify-it)で未確認の点の大半を確かめられます。

## ezPay（実験的な対応）

> ezPay 対応は実験的な段階です。公式仕様に基づいて実装し、オフラインでテスト済みですが、ezPay のサンドボックスではまだ検証できていません。テスト用の認証情報をお持ちでしたら、ぜひご協力ください。

ezPay（簡單付）は NewebPay の関連会社で、NewebPay で決済を受け付ける店舗の多くが ezPay で発票を発行しています。こちらも公開のテスト加盟店がないため、ご自身のキーを使います。発票は上と同じオブジェクトです。

```ruby
ezpay = TaiwanPayments::EzPay::InvoiceClient.new(merchant_id: "34567890",
  hash_key: ENV.fetch("EZPAY_HASH_KEY"), hash_iv: ENV.fetch("EZPAY_HASH_IV"), env: :sandbox)

result = ezpay.issue(invoice) # 応答に ezPay の CheckCode がなければ SignatureError が発生します
result.invoice_no

ezpay.void(invoice_no: result.invoice_no, reason: "Order cancelled")
ezpay.allowance(invoice_no: result.invoice_no, order_no: "ORD1001", items: [{name: "Shipping", unit_price: 50}])
ezpay.find(order_no: "ORD1001", amount: 1050) # 該当する発票がなければ nil
```

このクライアントは、発票の予約発行と保留、折譲の確定と無効化、モバイルバーコードと寄付コード（愛心碼）の確認にも対応しています。無効化、折譲、照会で ezPay が求める情報は ECPay と異なるため、これらのメソッドは引数が異なります。`bin/rails generate taiwan_payments:install --ezpay` を実行すると、対応する設定が追加されます。

詳しくは [ezPay e-invoices](docs/ezpay-invoices.md) をご覧ください。ezPay のマニュアルと、ほかの開発者が報告している実際の挙動が食い違う箇所をすべて挙げています。テスト加盟店をお持ちであれば、末尾の [2 つのコマンド](docs/ezpay-invoices.md#help-verify-it)で未確認の点の大半を確かめられます。

## 3 言語のエラーメッセージ

この gem が発生させる例外はすべて `TaiwanPayments::Error` で、英語・中国語・日本語のメッセージを持っています。ECPay 自身のメッセージは中国語なので、よくあるコードには英語と日本語の説明を用意しています。

<!-- runnable -->
```ruby
begin
  invoices.issue(invoice) # この注文番号は上で使用済みなので、ECPay が拒否します
rescue TaiwanPayments::ApiError => error
  error.code       # => "5070357"
  error.message    # => "ECPay error 5070357: This order number (RelateNumber) already has an invoice."
  error.message_zh # => "ECPay 錯誤 5070357：B2C開立發票 自訂編號重覆，請重新設定"
  error.message_ja # => "ECPay エラー 5070357：この注文番号（RelateNumber）の発票はすでに発行されています。"
end
```

| エラー | 意味 |
| --- | --- |
| `ValidationError` | 入力がベンダーの規則に違反しています。ネットワーク呼び出しの前に発生します。`error.field` で該当する引数がわかります。 |
| `ApiError` | ベンダーがリクエストを拒否しました。`error.code` はベンダーのコードです。 |
| `SignatureError` | コールバックまたはレスポンスが、加盟店のキーで署名されていません。悪意のあるものとして扱ってください。 |
| `TransportError` | ネットワークでエラーが発生しました。`HttpError` と `RateLimitedError` はそのサブクラスです。 |
| `ConfigurationError` | 認証情報が不足しているか、形式が正しくありません。 |

`TaiwanPayments.locale = :ja` を設定すると、`message` が日本語のメッセージを返します。`:zh_tw` を設定すると中国語になります。

## アプリのテスト

<!-- runnable -->
```ruby
require "taiwan_payments/testing"

# コントローラーが本物として受け付けるコールバック：
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

# WebMock などでスタブするための、暗号化済みの API レスポンス：
body = TaiwanPayments::Testing.ecpay_invoice_issued_body(invoices, invoice_no: "AB12345678")
```

```ruby
# request spec の中で：
post webhooks_ecpay_payment_path, params: params
expect(response.body).to eq("1|OK")
```

失敗した決済、ATM 振込とコンビニ決済コード、送信内容の検証については、[Testing](docs/testing.md) を参照してください。

## コマンドライン

```sh
taiwan_payments glossary 載具            # キャリア（載具）とは何か、どのフィールドにあたるかを調べます
taiwan_payments glossary RelateNumber
taiwan_payments tax-id 53538851          # 会社の統一編号を検証します
taiwan_payments ecpay checkout --open    # テスト用の決済ページをブラウザーで開きます
taiwan_payments ecpay query ORD1001      # ECPay に注文を照会します
taiwan_payments ecpay invoice            # テスト用の発票を発行します
taiwan_payments ecpay mac 'A=1&B=2'      # CheckMacValue を計算または検証します
taiwan_payments ecpay decrypt 'BASE64'   # 電子発票のペイロードを読みます
taiwan_payments newebpay checkout --open # ご自身のテスト用キーで、NewebPay のテスト決済ページを開きます
taiwan_payments newebpay decrypt 'HEX'   # NewebPay のコールバックを読みます
taiwan_payments ezpay invoice            # ご自身のテスト用キーで、ezPay のテスト用の発票を発行します
taiwan_payments ezpay decrypt 'HEX'      # ezPay に送った内容を読みます
```

## ドキュメント

以下のガイドは、特に記載がない限り英語です。

- [API ガイド](https://randomizor.github.io/taiwan_payments/ja/)：ベンダーの API を、どの言語でも使えるように解説（日本語、English、繁體中文）
- [用語集](https://randomizor.github.io/taiwan_payments/ja/glossary.html)：決済と発票の用語を中国語、英語、日本語で対照
- [台湾決済入門](docs/taiwan-payments-101.ja.md)（[English](docs/taiwan-payments-101.md)、[繁體中文](docs/taiwan-payments-101.zh-TW.md)）
- [ECPay payments](docs/ecpay-payments.md)：ECPay の決済
- [ECPay e-invoices](docs/ecpay-invoices.md)：ECPay の電子発票
- [NewebPay payments](docs/newebpay-payments.md)：NewebPay の決済（実験的な対応）
- [ezPay e-invoices](docs/ezpay-invoices.md)：ezPay の電子発票（実験的な対応）
- [Webhooks](docs/webhooks.md)：コールバックの受信
- [Rails](docs/rails.md)
- [Testing](docs/testing.md)：テスト
- [Sandbox setup](docs/sandbox-setup.md)：テスト環境の準備
- 用語集（日本語）：[用語](docs/glossary/concepts.ja.md)、[ECPay の決済フィールド](docs/glossary/ecpay-payment.ja.md)、[ECPay の電子発票フィールド](docs/glossary/ecpay-invoice.ja.md)、[NewebPay の決済フィールド](docs/glossary/newebpay-payment.ja.md)、[ezPay の電子発票フィールド](docs/glossary/ezpay-invoice.ja.md)。英語版：[concepts](docs/glossary/concepts.md)、[ECPay payment fields](docs/glossary/ecpay-payment.md)、[ECPay e-invoice fields](docs/glossary/ecpay-invoice.md)、[NewebPay payment fields](docs/glossary/newebpay-payment.md)、[ezPay e-invoice fields](docs/glossary/ezpay-invoice.md)

## 開発

```sh
bundle install
bundle exec rake                                          # spec と lint
TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox # ECPay のテスト環境も呼び出します
```

[CONTRIBUTING.md](CONTRIBUTING.md) を参照してください。セキュリティ上の問題は、[SECURITY.md](SECURITY.md) に記載の方法で報告してください。

## サポート

この gem が役に立ったら、[コーヒーをおごって](https://buymeacoffee.com/randomizor)いただけるとうれしいです。

## ライセンス

MIT ライセンスです。[LICENSE.txt](LICENSE.txt) を参照してください。

このプロジェクトは ECPay、NewebPay、ezPay とは関係ありません。
