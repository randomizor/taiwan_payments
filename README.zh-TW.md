# taiwan_payments

[English](README.md) | **繁體中文** | [日本語](README.ja.md)

[![Buy me a coffee](https://img.shields.io/badge/Buy%20me%20a%20coffee-ffdd00?logo=buymeacoffee&logoColor=black)](https://buymeacoffee.com/randomizor)

用 Ruby 在台灣收款並開立電子發票。目前支援綠界（ECPay）金流與電子發票，藍新（NewebPay）金流與 ezPay 簡單付電子發票為實驗性支援。

```ruby
payments = TaiwanPayments::ECPay::PaymentClient.sandbox # 綠界公開的測試特店，不需要申請帳號
form = payments.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  items: ["Oolong tea x2"], return_url: "https://shop.example/webhooks/ecpay/payment")
form.to_html # 把這段 HTML 送到消費者的瀏覽器，就會進入綠界的付款頁
```

## 為什麼用這個 gem

- **一分鐘就能跑起來。** 內建綠界公開的測試特店，還沒申請帳號就能完成結帳與開立發票。
- **金流與電子發票一次搞定。** 在台灣做生意兩者缺一不可：先收款，再為這筆交易開立統一發票。
- **看不懂中文的人能用，看得懂的人也好用。** API 與文件以英文為主，錯誤訊息提供英文、中文與日文，並附上[欄位對照表](docs/glossary/)，每個廠商欄位都有中文名稱與說明。
- **沒有任何相依套件。** 只用 Ruby 標準函式庫。Rails 整合只有在 Rails 存在時才會載入。
- **有驗證，不靠猜。** 簽章與加密都以綠界公布的測試向量驗證。每一支 API 都實際呼叫過綠界測試環境，測試用的就是當時的真實回應。行覆蓋率與分支覆蓋率皆為 100%。
- **預設就安全。** 通知必須先通過簽章驗證才能讀取。金鑰與消費者個資在紀錄中會被遮蔽。任何牽涉金流的動作都不會自動重試。
- **容易測試。** 內建的輔助方法可以產生簽章正確的假通知與加密過的假 API 回應，你的測試不需要連網。

| | 金流 | 電子發票 |
| --- | --- | --- |
| 綠界 ECPay | 支援 | 支援（B2C API，含打統編的發票） |
| 藍新 NewebPay | [實驗性支援](#藍新金流實驗性支援) | |
| ezPay 簡單付 | | [實驗性支援](#ezpay-電子發票實驗性支援) |

第一次接觸台灣的金流嗎？請先讀[台灣金流入門](docs/taiwan-payments-101.zh-TW.md)，十分鐘了解載具、統編、超商付款與統一發票對獎。

不寫 Ruby？[API 指南](https://randomizor.github.io/taiwan_payments/zh-TW/)以不限程式語言的方式說明同樣的請求、簽章與通知，附 curl、PHP、Node.js、Python 與 Go 的可執行範例，提供 English、繁體中文與日本語三種版本。其中的[名詞對照表](https://randomizor.github.io/taiwan_payments/zh-TW/glossary.html)把載具、折讓、字軌等名詞的中文、英文、日文說法並列。

## 安裝

```ruby
# Gemfile
gem "taiwan_payments"
```

需要 Ruby 3.2 以上。Rails 為選用，已測試 7.1 到 8.1。

## Rails 快速上手

```sh
bin/rails generate taiwan_payments:install
```

這會產生 `config/initializers/taiwan_payments.rb`、`Webhooks::EcpayController` 以及對應的路由。在正式環境以外，initializer 會使用綠界的測試特店；正式環境則從 Rails credentials 讀取你的金鑰。

把消費者導向付款頁：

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

消費者付款後，綠界會呼叫你的伺服器：

```ruby
module Webhooks
  class EcpayController < ApplicationController
    include TaiwanPayments::Webhooks

    def payment
      notification = ecpay_payment_notification # 已驗證簽章，驗證失敗會直接回應 400
      order = Order.find_by!(number: notification.order_no)
      order.mark_paid!(trade_no: notification.trade_no) if notification.paid? && !order.paid?
      render_ecpay_ack # 綠界會一直重送，直到收到 "1|OK"
    end
  end
end
```

`return_url` 必須是綠界連得到的公開網址，開發時請使用 ngrok 或 cloudflared 之類的通道。[Webhooks](docs/webhooks.md) 說明三種通知的差別，以及哪些錯誤會讓訂單漏單。[Rails](docs/rails.md) 說明 helper、concern 與產生器。

## 金流

<!-- runnable -->
```ruby
require "taiwan_payments"

payments = TaiwanPayments::ECPay::PaymentClient.sandbox
# 使用自己的金鑰：
# TaiwanPayments::ECPay::PaymentClient.new(merchant_id: "...", hash_key: "...", hash_iv: "...", env: :production)

form = payments.checkout(
  order_no: "ORD1001",                 # 你的訂單編號，不可重複，最多 20 碼英數字
  amount: 1200,                        # 新台幣整數金額
  description: "Order 1001",
  items: ["Oolong tea x2", "Shipping"],
  return_url: "https://shop.example/webhooks/ecpay/payment",
  payment_method: :credit              # 或 :atm、:cvs、:barcode、:web_atm、:apple_pay 等，預設為 :all
)

form.action_url             # => "https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"
form.fields["TotalAmount"]  # => "1200"
form.fields["ChoosePayment"] # => "Credit"
```

綠界只接受由消費者瀏覽器以表單 POST 送出的結帳請求，所以這個 gem 不會自己呼叫綠界，而是把表單交給你。你可以直接輸出 `form.to_html`，或用 `form.action_url` 與 `form.fields` 自己組表單。

收到通知時，把 POST 進來的欄位交給 `notification`。如果不是綠界用你的金鑰簽的，會拋出 `TaiwanPayments::SignatureError`。

<!-- runnable -->
```ruby
require "taiwan_payments/testing" # 產生一筆簽章正確的通知，在這裡代替綠界
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

notification = payments.notification(params)
notification.paid?          # => true
notification.order_no       # => "ORD1001"
notification.amount         # => 1200
notification.payment_method # => :credit
notification.status         # => :paid
notification.ack            # => "1|OK"
```

`status` 可能是 `:paid`（已付款）、`:awaiting_payment`（已取得 ATM 虛擬帳號或超商代碼，消費者尚未繳費）、`:simulated`（有人在綠界後台按了「模擬付款」，實際上沒有金流）或 `:failed`（失敗）。

如果一直沒收到通知，可以主動向綠界查詢：

<!-- runnable -->
```ruby
trade = payments.query(order_no: "ORD1001") # 綠界查無此訂單時回傳 nil
trade.paid?    # => true
trade.amount   # => 1200
trade.trade_no # => "2612031748190001"
```

信用卡交易可以用 `payments.refund(order_no:, trade_no:, amount:)` 退刷。所有選項、各種付款方式、分期，以及關帳與退刷，請見 [ECPay payments](docs/ecpay-payments.md)。

## 電子發票

發票只需要描述一次。這個模型不綁定綠界，同一個物件也能用在 [ezPay](#ezpay-電子發票實驗性支援)。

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

買受人如何取得發票，是新手最容易卡住的地方。模型會挑選最常見的預設值，你也可以自行指定：

| 買受人 | 傳入 | 結果 |
| --- | --- | --- |
| 沒有特別要求 | 不用傳 | 存入綠界會員載具，綠界會寄信通知買受人 |
| 有手機條碼 | `carrier: "/ABC+123"` | 存入買受人自己的載具 |
| 想捐贈發票 | `donation_code: "168001"` | 捐給該受捐贈單位 |
| 是公司（要打統編） | `buyer: {tax_id: "53538851", name: "...", address: "...", email: "..."}` | 開立有統編的發票並列印 |
| 想要紙本 | `print: true`，並提供買受人姓名與地址 | 列印 |

退款有兩種做法。在同一個兩個月的申報期內可以直接作廢發票；過了申報期，或只退部分金額，則要開立折讓單。

<!-- runnable -->
```ruby
invoices.void(invoice_no: "OQ13570511", issued_on: result.issued_at, reason: "Order cancelled") # => true

credit = invoices.allowance(invoice_no: "OQ13570511", issued_on: result.issued_at,
  items: [{name: "Shipping", unit_price: 50}], email: "buyer@example.com")
credit.remaining_amount # => 1000

record = invoices.find(order_no: "ORD1001") # 查無發票時回傳 nil
record.voided? # => false
record.total   # => 1050
```

課稅類別、零稅率、延遲開立、列印，以及捐贈碼與手機條碼的驗證，請見 [ECPay e-invoices](docs/ecpay-invoices.md)。

## 藍新金流（實驗性支援）

> 藍新金流的支援目前為實驗性質。依官方規格開發並完成離線測試，但尚未在藍新的測試環境實際驗證。如果你有測試商店的金鑰，非常歡迎協助驗證。

藍新沒有公開的測試商店，所以需要使用你自己的金鑰：

```ruby
newebpay = TaiwanPayments::NewebPay::PaymentClient.new(merchant_id: "MS12345678",
  hash_key: ENV.fetch("NEWEBPAY_HASH_KEY"), hash_iv: ENV.fetch("NEWEBPAY_HASH_IV"), env: :sandbox)

form = newebpay.checkout(order_no: "ORD1001", amount: 1200, description: "Order 1001",
  notify_url: "https://shop.example/webhooks/newebpay/payment")

# 在 notify_url 對應的 action 中：
notification = newebpay.notification(request.request_parameters) # 驗證 TradeSha 並解密 TradeInfo
notification.paid? # 款項確實入帳才為 true，只取得繳費代碼時不算
```

這個 client 也能查詢訂單、對信用卡交易請款與退款，以及辦理電子錢包退款。執行 `bin/rails generate taiwan_payments:install --newebpay` 會加上對應的 controller 與設定。

細節請見 [NewebPay payments](docs/newebpay-payments.md)。該文件列出藍新手冊與實際行為不一致的每一處；如果你有測試商店，文末的[兩個指令](docs/newebpay-payments.md#help-verify-it)就能釐清大部分尚待確認的問題。

## ezPay 電子發票（實驗性支援）

> ezPay 電子發票的支援目前為實驗性質。依官方規格開發並完成離線測試，但尚未在 ezPay 的測試環境實際驗證。如果你有測試商店的金鑰，非常歡迎協助驗證。

ezPay 簡單付是藍新的關係企業，使用藍新金流的商店多半透過它開立發票。它同樣沒有公開的測試商店，所以需要使用你自己的金鑰。發票就是上面那個物件：

```ruby
ezpay = TaiwanPayments::EzPay::InvoiceClient.new(merchant_id: "34567890",
  hash_key: ENV.fetch("EZPAY_HASH_KEY"), hash_iv: ENV.fetch("EZPAY_HASH_IV"), env: :sandbox)

result = ezpay.issue(invoice) # 回應若沒有 ezPay 的 CheckCode，會拋出 SignatureError
result.invoice_no

ezpay.void(invoice_no: result.invoice_no, reason: "Order cancelled")
ezpay.allowance(invoice_no: result.invoice_no, order_no: "ORD1001", items: [{name: "Shipping", unit_price: 50}])
ezpay.find(order_no: "ORD1001", amount: 1050) # 查無發票時回傳 nil
```

這個 client 也能預約或暫緩開立發票、確認與作廢折讓，以及驗證手機條碼與捐贈碼。作廢、折讓與查詢時，ezPay 要求的資料與綠界不同，所以這幾個方法的參數也不一樣。執行 `bin/rails generate taiwan_payments:install --ezpay` 會加上對應的設定。

細節請見 [ezPay e-invoices](docs/ezpay-invoices.md)。該文件列出 ezPay 手冊與其他串接者回報的實際行為不一致的每一處；如果你有測試商店，文末的[兩個指令](docs/ezpay-invoices.md#help-verify-it)就能釐清大部分尚待確認的問題。

## 三種語言的錯誤訊息

這個 gem 拋出的例外都是 `TaiwanPayments::Error`，同時帶有英文、中文與日文訊息。綠界原本的訊息是中文，所以常見的代碼都附上英文與日文說明。

<!-- runnable -->
```ruby
begin
  invoices.issue(invoice) # 上面已經用過這個訂單編號，所以綠界會拒絕
rescue TaiwanPayments::ApiError => error
  error.code       # => "5070357"
  error.message    # => "ECPay error 5070357: This order number (RelateNumber) already has an invoice."
  error.message_zh # => "ECPay 錯誤 5070357：B2C開立發票 自訂編號重覆，請重新設定"
  error.message_ja # => "ECPay エラー 5070357：この注文番号（RelateNumber）の発票はすでに発行されています。"
end
```

| 例外 | 意義 |
| --- | --- |
| `ValidationError` | 輸入的資料不符合廠商規則。在連線之前就會拋出，`error.field` 會指出是哪個參數。 |
| `ApiError` | 廠商拒絕了這個請求。`error.code` 是廠商的代碼。 |
| `SignatureError` | 通知或回應不是用你的金鑰簽的，請視為惡意請求。 |
| `TransportError` | 網路連線失敗。`HttpError` 與 `RateLimitedError` 是它的子類別。 |
| `ConfigurationError` | 金鑰缺漏或格式不正確。 |

設定 `TaiwanPayments.locale = :zh_tw` 之後，`message` 會回傳中文訊息；設定為 `:ja` 則回傳日文訊息。

## 測試你的應用程式

<!-- runnable -->
```ruby
require "taiwan_payments/testing"

# 一筆你的 controller 會視為真實的通知：
params = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

# 一份加密過的 API 回應，可搭配 WebMock 之類的工具使用：
body = TaiwanPayments::Testing.ecpay_invoice_issued_body(invoices, invoice_no: "AB12345678")
```

```ruby
# 在 request spec 中：
post webhooks_ecpay_payment_path, params: params
expect(response.body).to eq("1|OK")
```

付款失敗、ATM 與超商代碼，以及如何檢查送出的內容，請見 [Testing](docs/testing.md)。

## 命令列工具

```sh
taiwan_payments glossary 載具            # 載具是什麼？對應哪個欄位？
taiwan_payments glossary RelateNumber
taiwan_payments tax-id 53538851          # 檢查統一編號
taiwan_payments ecpay checkout --open    # 在瀏覽器開啟測試付款頁
taiwan_payments ecpay query ORD1001      # 向綠界查詢訂單
taiwan_payments ecpay invoice            # 開立一張測試發票
taiwan_payments ecpay mac 'A=1&B=2'      # 計算或驗證 CheckMacValue
taiwan_payments ecpay decrypt 'BASE64'   # 解開電子發票的加密內容
taiwan_payments newebpay checkout --open # 用你自己的測試金鑰開啟藍新的測試付款頁
taiwan_payments newebpay decrypt 'HEX'   # 解開藍新的通知內容
taiwan_payments ezpay invoice            # 用你自己的測試金鑰開立一張 ezPay 測試發票
taiwan_payments ezpay decrypt 'HEX'      # 解開送給 ezPay 的內容
```

## 文件

以下文件除特別標示外皆為英文。

- [API 指南](https://randomizor.github.io/taiwan_payments/zh-TW/)：不限程式語言的廠商 API 說明（English、繁體中文、日本語）
- [名詞對照表](https://randomizor.github.io/taiwan_payments/zh-TW/glossary.html)：金流與發票名詞的中文、英文、日文對照
- [台灣金流入門](docs/taiwan-payments-101.zh-TW.md)（[English](docs/taiwan-payments-101.md)、[日本語](docs/taiwan-payments-101.ja.md)）
- [ECPay payments](docs/ecpay-payments.md)：綠界金流
- [ECPay e-invoices](docs/ecpay-invoices.md)：綠界電子發票
- [NewebPay payments](docs/newebpay-payments.md)：藍新金流（實驗性支援）
- [ezPay e-invoices](docs/ezpay-invoices.md)：ezPay 電子發票（實驗性支援）
- [Webhooks](docs/webhooks.md)：付款通知
- [Rails](docs/rails.md)
- [Testing](docs/testing.md)：測試
- [Sandbox setup](docs/sandbox-setup.md)：測試環境
- 對照表（中英並列）：[名詞解釋](docs/glossary/concepts.md)、[綠界金流欄位](docs/glossary/ecpay-payment.md)、[綠界電子發票欄位](docs/glossary/ecpay-invoice.md)、[藍新金流欄位](docs/glossary/newebpay-payment.md)、[ezPay 電子發票欄位](docs/glossary/ezpay-invoice.md)。日文版：[用語](docs/glossary/concepts.ja.md)、[ECPay 決済フィールド](docs/glossary/ecpay-payment.ja.md)、[電子発票フィールド](docs/glossary/ecpay-invoice.ja.md)、[NewebPay 決済フィールド](docs/glossary/newebpay-payment.ja.md)、[ezPay 電子発票フィールド](docs/glossary/ezpay-invoice.ja.md)

## 開發

```sh
bundle install
bundle exec rake                                          # 測試與程式碼風格檢查
TAIWAN_PAYMENTS_SANDBOX=1 bundle exec rspec --tag sandbox # 同時呼叫綠界測試環境
```

請見 [CONTRIBUTING.md](CONTRIBUTING.md)。安全性問題請依 [SECURITY.md](SECURITY.md) 的方式回報。

## 支持這個專案

如果這個 gem 幫你省下了時間，歡迎[請我喝杯咖啡](https://buymeacoffee.com/randomizor)。

## 授權

MIT，詳見 [LICENSE.txt](LICENSE.txt)。

本專案與綠界科技、藍新金流、ezPay 無任何關係。
