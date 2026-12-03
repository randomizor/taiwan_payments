---
title: TradeInfo and TradeSha
description: How NewebPay encrypts an order into TradeInfo with AES-256-CBC and signs it with TradeSha, step by step, with the sample values from NewebPay's manual, and why the padding of what it sends back has to come off by hand.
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

NewebPay's manual prints sample values beside its examples: the merchant `MS127874575`, a `HashKey` and a `HashIV` for it, and the fields in the code below. Each tab prints the `TradeInfo`, the `TradeSha`, and the query string it gets by decrypting `TradeInfo` again. The first two lines match the manual.

{{example newebpay/trade_info}}

The code sends `Version` `2.0` and `RespondType` `String` because the manual's sample does, and the output has to match it. Send `2.3` and `JSON` in your own requests. Give any tab a `TradeInfo` as its first argument and it decrypts that one in place of its own, which is a quick way to read a callback you have captured. The Ruby tab uses the taiwan_payments gem, whose NewebPay support is experimental and needs version 0.2.0 or later.

## Reading what NewebPay sends {#reading}

The callback and the browser return both carry `TradeInfo` and `TradeSha`.

1. Compute `TradeSha` from the `TradeInfo` you received, exactly as above, and compare it with the one you received. Stop if they differ.
2. Turn the hexadecimal text back into bytes.
3. Decrypt with AES-256-CBC and the same key and IV, with the library's automatic padding **switched off**.
4. Remove the padding yourself. The last byte says how many bytes to drop, from 1 to 32. Any other value means the key or the IV is wrong.
5. Parse the result. It is JSON when the order was sent with `RespondType` `JSON`, and a query string when it was sent with `String`.

Step 4 is done by hand because NewebPay does not pad the way a crypto library expects. Its own code pads to a block of 32 bytes where AES uses 16, so what it sends can end in up to 32 bytes of padding. A library's unpadding accepts 16 at most and reports a decryption error for anything longer, which is about half of all callbacks. Which half depends only on the length of the message, so the failure looks random: the same code reads one callback and rejects the next.

Nothing changes in the other direction. NewebPay accepts a request with ordinary PKCS7 padding, which is what every tab above sends.

## Things that go wrong {#pitfalls}

- **Using AES-128.** The key is 32 characters, which selects AES-256. Code copied from an ECPay integration uses the wrong cipher.
- **Base64.** `TradeInfo` is hexadecimal. A Base64 library default is the usual culprit.
- **Uppercase `TradeInfo`.** The hexadecimal text must be lowercase before it goes into `TradeSha`. `TradeSha` itself is uppercase.
- **A random IV.** The IV is your `HashIV`, the same for every message.
- **Letting the library strip the padding when reading.** It works for about half of all callbacks and fails for the rest, as explained above. Switch automatic padding off for decryption and remove the padding yourself.
- **Trusting a value outside `TradeInfo`.** In a callback, only what is inside the encrypted field is covered by `TradeSha`.
- **Keys with whitespace.** A key pasted with a trailing space or newline is no longer 32 bytes. Most libraries then fail with a key length error, which at least is easy to spot.
