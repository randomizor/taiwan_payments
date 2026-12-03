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
