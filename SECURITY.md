# Security

This gem handles payment callbacks and merchant keys, so security reports are taken seriously.

## Reporting a vulnerability

Please report privately. On the GitHub repository, open the **Security** tab and choose **Report a vulnerability**. Do not open a public issue or pull request for a suspected vulnerability.

Include what you found, how to reproduce it and which version is affected. You will get an acknowledgement, and a fix or an explanation will follow as quickly as possible.

Things that count:

- A way to make `notification` accept a callback that the vendor did not sign.
- Keys or customer details leaking into logs, error messages or `inspect` output.
- Anything that sends requests somewhere other than the vendor's hosts.

## How the gem protects you

- Callbacks are verified before any data can be read from them, with a constant-time comparison.
- Signatures on ECPay query responses are verified.
- Credentials are redacted from `inspect`. Instrumentation payloads have keys, signatures and customer details masked.
- Money-moving requests are never retried automatically.
- There are no runtime dependencies.

## Your side

- Keep production keys in your secret store, never in the repository.
- Use `paid?`, which is false for simulated payments.
- Compare the callback's amount with your order's.
- The keys in this repository are ECPay's public test keys. They protect nothing.
