---
title: TradeInfo and TradeSha
description: How NewebPay encrypts an order into TradeInfo with AES-256-CBC and signs it with TradeSha, step by step, with the sample values from NewebPay's manual.
---

NewebPay does not send order fields in the clear. They are encrypted into one field, `TradeInfo`, and a second field, `TradeSha`, proves that the ciphertext was made with your key. The callback uses the same two fields in the other direction.

## Building TradeInfo {#trade-info}

1. Write the order fields as a **URL-encoded query string**, like a form body: `Name=Value` pairs joined by `&`. The order of the fields does not matter.
2. Encrypt it with **AES-256-CBC** and PKCS7 padding. The key is the 32 bytes of your `HashKey`, and the initialisation vector is the 16 bytes of your `HashIV`.
3. Write the result as **lowercase hexadecimal**. Not Base64.

## Building TradeSha {#trade-sha}

1. Put `HashKey=<your key>&` in front of the `TradeInfo` text and `&HashIV=<your IV>` behind it.
2. Hash that string with SHA-256.
3. Write the result as **uppercase hexadecimal**.

Nothing is URL-encoded in this step. `TradeInfo` is already plain hexadecimal.

## In code {#code}

NewebPay's manual gives sample values: the key `12345678901234567890123456789012`, the IV `1234567890123456`, and the fields in the code below. Each tab prints the `TradeInfo`, the `TradeSha`, and the query string it gets by decrypting `TradeInfo` again. The first two lines match the manual.

{{example newebpay/trade_info}}

## Reading what NewebPay sends {#reading}

The callback and the browser return both carry `TradeInfo` and `TradeSha`.

1. Compute `TradeSha` from the `TradeInfo` you received, exactly as above, and compare it with the one you received. Stop if they differ.
2. Turn the hexadecimal text back into bytes.
3. Decrypt with AES-256-CBC, the same key and IV, and PKCS7 padding.
4. Parse the result. It is JSON when the order was sent with `RespondType` `JSON`.

## Things that go wrong {#pitfalls}

- **Using AES-128.** The key is 32 characters, which selects AES-256. Code copied from an ECPay integration uses the wrong cipher.
- **Base64.** `TradeInfo` is hexadecimal. A Base64 library default is the usual culprit.
- **Uppercase `TradeInfo`.** The hexadecimal text must be lowercase before it goes into `TradeSha`. `TradeSha` itself is uppercase.
- **A random IV.** The IV is your `HashIV`, the same for every message.
- **Padding by hand.** Older sample code pads and strips the plaintext itself. Every current crypto library does PKCS7 for you, and doing it twice corrupts the message.
- **Trusting a value outside `TradeInfo`.** In a callback, only what is inside the encrypted field is covered by `TradeSha`.
- **Keys with whitespace.** A key pasted with a trailing space or newline is no longer 32 bytes. Most libraries then fail with a key length error, which at least is easy to spot.
