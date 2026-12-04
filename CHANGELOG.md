# Changelog

All notable changes to this project are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project follows [Semantic Versioning](https://semver.org/).

## [0.3.0] - 2026-12-04

ezPay e-invoices, marked experimental until they have been run against ezPay's sandbox.

### Added

- **ezPay e-invoices, experimental.** `TaiwanPayments::EzPay::InvoiceClient` takes the same `TaiwanPayments::Invoice` as the ECPay client: issue now, on a set day or when triggered, void, issue an allowance and confirm, cancel or void it, look an invoice up, and check mobile barcodes and donation codes. Built from ezPay's manuals (EZP_INVI_1.2.2 and EZP_BDV_1.0.1) and tested offline against the sample values printed in them, but not yet verified against ezPay's sandbox. [docs/ezpay-invoices.md](docs/ezpay-invoices.md) lists where the manual and what integrators report differ, and what the ezPay client asks for that the ECPay one does not.
- The `CheckCode` of an issued, triggered or looked-up ezPay invoice is verified, and a mismatch raises `SignatureError`.
- `config.ezpay_invoices` and `TaiwanPayments.ezpay_invoices`, and an `--ezpay` option for the install generator.
- `TaiwanPayments::Testing` builders for ezPay's answers: `ezpay_invoice_issued_body`, `ezpay_invoice_body`, `ezpay_invoice_error_body`, `ezpay_check_body` and `ezpay_invoice_request`.
- `taiwan_payments ezpay decrypt`, `invoice` and `find`.
- A glossary of ezPay's e-invoice fields, and English and Japanese explanations for every error code in its manuals.
- The guide site covers ezPay in English, Traditional Chinese and Japanese: how its e-invoice API differs from ECPay's, and how to build `PostData_` and verify `CheckCode`, with examples in six languages that reproduce the sample values of ezPay's manual.

## [0.2.0] - 2026-12-04

NewebPay payments, marked experimental until they have been run against NewebPay's sandbox.

### Added

- **NewebPay payments, experimental.** `TaiwanPayments::NewebPay::PaymentClient`: hosted checkout form (MPG), verified and decrypted callbacks, order query, card capture, refund and cancellation, and e-wallet refunds. Built from NewebPay's manual (NDNF-1.2.6) and tested offline against the sample values printed in it, but not yet verified against NewebPay's sandbox. [docs/newebpay-payments.md](docs/newebpay-payments.md) lists where the manual and NewebPay's recorded behaviour differ.
- `config.newebpay_payments`, `newebpay_payment_notification` and `render_newebpay_ack` in the `TaiwanPayments::Webhooks` concern, and a `--newebpay` option for the install generator.
- `TaiwanPayments::Testing` builders for NewebPay callbacks and API responses.
- `taiwan_payments newebpay decrypt`, `sha`, `checkout` and `query`.
- A glossary of NewebPay's payment fields, and English and Japanese explanations for every error code in its manual.
- `HttpClient.new(user_agent:)`, because NewebPay's network edge refuses the default names of some HTTP clients.
- `TaiwanPayments::PaymentInstructions`, the same type for both providers. `TaiwanPayments::ECPay::PaymentInstructions` still resolves to it.

### Changed

- The `Webhooks` concern answers a `DecryptionError` with HTTP 400, as it does a `SignatureError`.
- A time written straight after its date, as in `2014-06-2516:43:49`, is read as that time. It used to be read as midnight.
- Instrumentation payloads mask `CheckValue`.
- The guide site's NewebPay pages follow the current manual: `Version` 2.3, the manual's present sample values, the test for whether a callback means money moved, and a list of where the manual and NewebPay's servers differ.

### Fixed

- The guide site's NewebPay examples let the crypto library strip the padding of a callback. NewebPay pads to a 32-byte block, so that fails for about half of real callbacks. Every example now removes the padding itself, and a spec feeds each one the callback printed in NewebPay's manual and payloads with 19 and 32 bytes of padding.

## [0.1.0] - 2026-12-03

First release. ECPay payments and e-invoices.

### Added

- `TaiwanPayments::ECPay::PaymentClient`: hosted checkout form, verified callbacks, order query, and card capture, refund, cancel and void.
- `TaiwanPayments::ECPay::InvoiceClient`: issue, schedule and trigger, void, allowance, void allowance, lookup, print link, and donation code and mobile barcode checks.
- `TaiwanPayments::Invoice`, a provider-neutral invoice model with exact decimal arithmetic and sensible defaults for carriers.
- `TaiwanPayments::TaxId.valid?` for company tax IDs (統一編號).
- Errors that carry an English, a Chinese and a Japanese message, with English and Japanese explanations for common ECPay codes. `TaiwanPayments.locale` chooses which one `message` returns.
- `TaiwanPayments::Testing`: signed callbacks and encrypted API responses for application specs.
- Optional Rails integration: `taiwan_payments_form`, the `TaiwanPayments::Webhooks` concern, an install generator and an `ActiveSupport::Notifications` bridge.
- `TaiwanPayments.configure` for apps with one merchant per product.
- The `taiwan_payments` command: glossary lookup, tax ID check, CheckMacValue and e-invoice payload debugging, and test checkouts, queries and invoices against ECPay's stage environment.
- Glossaries that map every ECPay field to its Chinese name and its meaning in English and Japanese.
- A README and a primer on payments and invoices in Taiwan, in English, Traditional Chinese and Japanese.
- A guide site for any programming language, in English, Traditional Chinese and Japanese. It explains ECPay's payment and e-invoice APIs and NewebPay's signing step by step, with tested examples in curl, Ruby, PHP, Node.js, Python and Go, error code tables, a glossary of payment and invoice terms in Chinese, English and Japanese, and a list of maintained libraries for each language.
