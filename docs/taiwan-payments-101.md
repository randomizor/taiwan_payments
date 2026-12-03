# Taiwan payments 101

**English** | [繁體中文](taiwan-payments-101.zh-TW.md) | [日本語](taiwan-payments-101.ja.md)

A ten-minute briefing for developers who are new to selling online in Taiwan. It explains the ideas behind the fields you will meet in `taiwan_payments` and in the vendors' documentation. For a term-by-term lookup, see the [concepts glossary](glossary/concepts.md).

This is a developer's orientation, not tax or legal advice. Ask your accountant (會計師 or 記帳士) about your own obligations.

## The short version

1. You do not talk to banks. You sign up with a payment provider (金流公司) such as ECPay (綠界) or NewebPay (藍新), which gives you a merchant ID and keys.
2. To take a payment you send the customer's browser to the provider's page. The provider tells your server the result with a signed callback.
3. Several popular payment methods are not instant. The customer gets a bank account number or a convenience store code and pays hours or days later.
4. Every sale needs a uniform invoice (統一發票). Online shops issue it electronically through a provider, which reports it to the Ministry of Finance.
5. Invoices are lottery tickets, so customers care where theirs goes. That is what carriers (載具) and donation codes (捐贈碼) are about.

## Part 1: Payments

### How a payment flows

```
your server                 customer's browser                 provider
    |  build signed form  ->       |                               |
    |                              |  POST the form  ------------> |
    |                              |          pays on the provider's page
    |  <---------------- signed callback (server to server) ------ |
    |  answer "1|OK"  -------------------------------------------> |
    |                              |  <---- sent back to your site |
```

Two things follow from this shape.

**The server callback is the truth.** The customer may close the tab before being sent back to you, so never mark an order paid because the browser returned. Mark it paid when the signed callback says so. `taiwan_payments` verifies the signature before it lets you read anything.

**The checkout must come from the browser.** Providers reject a checkout request made from your server. That is why `checkout` returns a form for you to render instead of making an HTTP call.

### Payment methods

| Method | Chinese | How the customer pays | Instant? |
| --- | --- | --- | --- |
| Credit card | 信用卡 | Card number on the provider's page, usually with an SMS code | Yes |
| Instalments | 分期付款 | Card payment split over 3 to 30 months | Yes |
| ATM transfer | ATM 轉帳、虛擬帳號 | The provider issues a one-off account number. The customer transfers to it at an ATM or in a banking app. | No |
| WebATM | 網路 ATM | A bank card in a card reader attached to the customer's computer | Yes |
| Convenience store code | 超商代碼 | The customer types a code into the store's kiosk, then pays cash at the counter | No |
| Convenience store barcode | 超商條碼 | The customer shows three barcodes at the counter and pays cash | No |
| Mobile wallets | Apple Pay、TWQR 等 | In an app or by scanning a code | Yes |

Convenience stores (7-ELEVEN, FamilyMart, Hi-Life, OK Mart) are everywhere and open all night, and many people prefer paying cash there to typing a card number online. If you sell to consumers, expect a meaningful share of orders to use the methods that are not instant.

### Payments that are not instant

For ATM and convenience store payments the flow has an extra step:

1. The customer chooses the method. The provider issues a payment code (取號).
2. Your server receives a callback that says a code was issued. In `taiwan_payments` this is `notification.awaiting_payment?`, and `notification.payment_instructions` holds the account number or code and its deadline.
3. The customer pays, perhaps days later. Your server receives a second callback that says the order is paid.
4. If the deadline passes, nothing arrives. Expire the order yourself.

Design your order states with this in mind: created, awaiting payment, paid, expired.

### Card vocabulary

- **Authorisation (授權)** reserves the money on the card.
- **Capture (請款, or 關帳 at ECPay)** actually collects it. Most merchants have this done automatically each day.
- **Refund (退款, or 退刷 for cards)** returns money after capture.
- **Reward points (紅利折抵)** let the customer pay part of the price with card points.

### Testing

Each provider has a separate test environment with its own keys. ECPay publishes shared test merchants that anyone may use, which is why `PaymentClient.sandbox` works with no setup. Providers also have a "simulate payment" (模擬付款) button in their back office that sends a fake paid callback. `taiwan_payments` reports those as `simulated?` and never as `paid?`, because the button exists in production too.

## Part 2: Invoices

### The uniform invoice

A business in Taiwan must issue a uniform invoice (統一發票) for each sale. It is the official record of the sale for business tax (營業稅), which is 5% and already included in consumer prices.

The Ministry of Finance turns every invoice into a lottery ticket. Each invoice has a number, two letters and eight digits such as `AB-12345678`. Every two months winning numbers are drawn, with prizes from NT$200 up to NT$10 million. The scheme exists to make consumers ask for invoices, which keeps sales on the books. It works, and that is why your customers will notice if their invoice is missing or goes to the wrong place.

### E-invoices

An e-invoice (電子發票) is a uniform invoice issued electronically. An online shop does not print invoices itself. It calls a certified provider (加值服務中心) such as ECPay or ezPay, which assigns the number, reports the invoice to the Ministry of Finance, and notifies the buyer.

Invoice numbers come from ranges (字軌) that the tax office allots to your business for each two-month period. Your provider manages them once your account is set up. An error about 字軌 means the range is missing or used up.

### Where does the buyer's invoice go?

This is the question behind most of the invoice fields. There are four answers.

**A carrier (載具).** A carrier is an identifier that paperless invoices are filed under, so the buyer can find them and collect lottery prizes.

- The **mobile barcode (手機條碼)** is the common one. It looks like `/ABC+123`: a slash and seven characters. A person registers once with the Ministry of Finance and shows the barcode whenever they buy something.
- The **citizen digital certificate (自然人憑證)** is a government ID card whose number, two letters and fourteen digits, also works as a carrier.
- The **member carrier (會員載具)** belongs to the provider. It is keyed by the buyer's email or phone, needs no number from the buyer, and the provider emails them the invoice. This is what shops use when the buyer gives nothing, and it is the default in `taiwan_payments`.

**A charity.** The buyer gives a donation code (捐贈碼, also called 愛心碼) of three to seven digits. The invoice, and any prize, goes to that charity. A donated invoice cannot be printed and cannot be taken back.

**Paper.** The buyer asks for a printed copy (列印). A printed invoice is not stored in a carrier.

**A company's books.** See the next section.

### Company invoices and the tax ID

Every company and organisation has an 8-digit tax ID (統一編號, often shortened to 統編). A buyer who is purchasing for a company gives this number so the invoice can go into the company's accounts and the tax on it can be deducted. Asking for this is called 打統編, and checkout pages in Taiwan nearly always offer a field for it.

An invoice with a tax ID:

- shows the tax amount separately,
- cannot be donated,
- takes no part in the lottery,
- is normally printed or sent to the company, and can also be stored under a mobile barcode.

A tax ID carries a checksum over its eight digits. `TaiwanPayments::TaxId.valid?` checks it, so you can catch typos in your own form.

### Fixing mistakes: void and allowance

- **Void (作廢)** cancels an invoice completely. It is for a sale that is cancelled outright, and it is only possible while the two-month period the invoice belongs to is still open.
- **Allowance (折讓)** is a credit note against an invoice. Use it for a partial refund, or for any refund after the period has closed.

In `taiwan_payments` these are `void` and `allowance`.

### Tax types

| Type | Chinese | When |
| --- | --- | --- |
| Taxable | 應稅 | Almost everything sold domestically. 5% business tax, included in the price. |
| Zero-rated | 零稅率 | Mostly exports. Needs a customs mark and, since 2026, a statutory reason code. |
| Exempt | 免稅 | Specific goods and services named in the tax law. |

Most shops only ever issue taxable invoices, which is the default.

## Where to go next

- [ECPay payments](ecpay-payments.md) and [ECPay e-invoices](ecpay-invoices.md) for the API.
- [Webhooks](webhooks.md) for receiving callbacks safely.
- The glossaries, to translate any field you meet: [concepts](glossary/concepts.md), [ECPay payment fields](glossary/ecpay-payment.md), [ECPay e-invoice fields](glossary/ecpay-invoice.md).
- From a terminal: `taiwan_payments glossary 載具`.
