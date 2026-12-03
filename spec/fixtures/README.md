# Fixtures

Files under `ecpay/` are real responses recorded from ECPay's public stage
environment on 2026-12-03 using the test merchants ECPay publishes for
everyone (`3002607` for payments, `2000132` for e-invoices). They are signed
or encrypted with those public test keys, so the specs verify and decrypt
them exactly as production code would.

Two changes were made after recording:

- Invoice query responses had the caller's IP address (`IIS_IP`) replaced
  with `203.0.113.10` and were re-encrypted with the same public keys.
- Trailing newlines were added by the editor; the code strips them.

To record new ones, run the sandbox specs (`TAIWAN_PAYMENTS_SANDBOX=1 bundle
exec rspec --tag sandbox`) or call the stage API with the sandbox clients and
save `response.body` here. Never commit a response produced with real
merchant keys.

## NewebPay

Files under `newebpay/manual/` are not recordings. They are the sample values
printed in NewebPay's own manual (NDNF-1.2.6, 線上交易─幕前支付技術串接手冊),
copied character for character, and made with the sample merchant the manual
prints beside them (`MS127874575`):

- `checkout_trade_info.txt`: the encrypted `TradeInfo` of section 4.1.1.
- `notify_trade_info.txt`: the `TradeInfo` of the NotifyURL callback in
  sections 4.1.3 and 4.2.2.
- `query_response.json`: the QueryTradeInfo response of section 4.3.2.

The gem has not been run against NewebPay's test environment yet, so there
are no recorded responses. When there are, they go beside these, recorded
with a test merchant's keys and never a production merchant's.

## ezPay

Files under `ezpay/manual/` are not recordings either. They are sample values
printed in ezPay's e-invoice manual (EZP_INVI_1.2.2, 電子發票技術串接手冊), with
the line breaks of the printed page removed:

- `issue_post_data.txt`: the encrypted `PostData_` of appendix 1, made with
  the sample keys the manual prints beside it.
- `issue_response.json`, `trigger_response.json`, `void_response.json`,
  `allowance_response.json`, `void_allowance_response.json` and
  `search_response.json`: the JSON examples of sections 4 to 8.

The responses show what ezPay's answers look like, and nothing more: each
`CheckCode` in them was made with a key the manual does not print, and two
of the examples share one. Specs that need a `CheckCode` that verifies build
their response with `TaiwanPayments::Testing`.

The gem has not been run against ezPay's test environment yet. Recorded
responses, when there are some, go beside these.
