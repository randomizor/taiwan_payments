# Changelog

All notable changes to this project are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project follows [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0]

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
