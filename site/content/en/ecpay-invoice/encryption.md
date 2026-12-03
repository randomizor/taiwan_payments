---
title: Encrypting Data
description: The JSON envelope around every ECPay e-invoice call, and how its Data member is URL-encoded, encrypted with AES-128-CBC and written as Base64.
---

An e-invoice request does not carry a signature. The request fields are encrypted with your `HashKey` and `HashIV`, and being able to produce text that decrypts properly is what proves the request came from you.

## The envelope {#envelope}

A request body looks like this. The fields of the operation itself are inside `Data`.

{{file ecpay-invoice/issue.request.json}}

| Member | Chinese name | Meaning |
| --- | --- | --- |
| `MerchantID` | 特店編號 | Your e-invoice merchant ID. |
| `RqHeader.Timestamp` | 傳入時間 | Unix time in seconds. ECPay refuses the request when this differs from its own clock by more than 10 minutes. |
| `Data` | 加密資料 | The request fields, encrypted as described below. |

Send it with `Content-Type: application/json`.

## Encrypting {#encrypting}

1. Write the request fields as **JSON** text.
2. **URL-encode** the JSON text.
3. Encrypt with **AES-128-CBC** and PKCS7 padding. The key is the 16 bytes of your `HashKey`, and the initialisation vector is the 16 bytes of your `HashIV`.
4. Write the result as **Base64**.

Decrypting is the same in reverse: Base64 to bytes, AES decrypt, URL-decode, parse the JSON.

ECPay publishes a test vector. With the test merchant's key and IV, `{"Name":"Test","ID":"A123456789"}` encrypts to the first line of the output below. Each tab encrypts it, prints the result, and decrypts it again.

{{example ecpay-invoice/encrypt}}

## Reading the answer {#answer}

The answer is an envelope too:

{{file ecpay-invoice/issue.response.json}}

Read it in two steps.

**First, `TransCode`.** `1` means ECPay could read your request. With any other value, `Data` is null and `TransMsg` says what went wrong. This is the answer when the keys are wrong:

{{file ecpay-invoice/error.response.json}}

**Then, `RtnCode` inside `Data`.** Decrypt `Data` to get the result of the operation:

{{file ecpay-invoice/issue.result.json}}

`RtnCode` `1` is success. Anything else is a refusal, with ECPay's reason in `RtnMsg`. See [Error codes](errors.md).

## Things that go wrong {#pitfalls}

- **Skipping the URL-encoding.** The JSON text must be URL-encoded before it is encrypted. Encrypting the JSON directly gives `TransCode` 110, the same answer as a wrong key.
- **Decoding `+` wrongly.** ECPay writes a space as `+` in what it sends back. JavaScript's `decodeURIComponent` leaves `+` alone, so replace it with a space first. PHP's `urldecode` and Python's `unquote_plus` already do.
- **Expecting a random IV.** The IV is your `HashIV`, the same for every message. Nothing is prepended to the ciphertext.
- **Using the payment keys.** The e-invoice product has its own merchant ID, key and IV.
- **A clock that is wrong.** A timestamp more than 10 minutes from ECPay's clock, early or late, gives `TransCode` 104 with HTTP status 500.
- **Trusting types.** You send `MerchantID` as a string, and ECPay answers with it as a number. `RtnCode` is a number as well. Compare values after converting them.
- **Worrying about the encoder.** ECPay URL-decodes whatever arrives, so `%20` and `+` are both accepted for a space. Only the published test vector depends on the exact form: it expects uppercase hexadecimal digits, as PHP's `urlencode` produces.

Using Ruby? `taiwan_payments ecpay decrypt` reads an encrypted payload from the terminal.
