---
title: PostData_ and CheckCode
description: How ezPay encrypts a request into PostData_ with AES-256-CBC and a 32-byte padding block, and how to verify the CheckCode of its answer, step by step, with the sample values from ezPay's manual.
---

ezPay does not take invoice fields in the clear. They are encrypted into one field, `PostData_`. Its answer comes back readable, with a `CheckCode` that proves it was made with your keys.

## Building PostData_ {#post-data}

1. Write the fields as a **URL-encoded query string**, like a form body: `Name=Value` pairs joined by `&`.
2. **Pad it to a multiple of 32 bytes.** Count how many bytes are missing, from 1 to 32, and append that many bytes, each holding that count. This is the PKCS7 rule, applied to a block of 32 where AES itself uses 16.
3. Encrypt it with **AES-256-CBC** and no further padding. The key is the 32 bytes of your `HashKey`, and the initialisation vector is the 16 bytes of your `HashIV`.
4. Write the result as **lowercase hexadecimal**. Not Base64.

## Verifying CheckCode {#check-code}

1. Take five fields from `Result` and write them as `Name=Value` pairs joined by `&`, in this order: `InvoiceTransNo`, `MerchantID`, `MerchantOrderNo`, `RandomNum`, `TotalAmt`.
2. Put `HashIV=<your IV>&` in front and `&HashKey=<your key>` behind.
3. Hash that string with SHA-256 and write the result as **uppercase hexadecimal**.
4. Compare it with the `CheckCode` in `Result`.

Nothing is URL-encoded in this step. The IV comes first and the key last, which is the reverse of NewebPay's `TradeSha`.

The formula needs all five fields, and only the answers that describe one invoice have them: issuing, triggering a held invoice, and a lookup. The answers to voiding and to allowances carry a `CheckCode` as well, but the manual gives no formula for it.

## In code {#code}

ezPay's manual prints sample values beside its PHP example: a `HashKey`, a `HashIV`, the fields of an invoice, and elsewhere the five fields of an answer with their `CheckCode`. Each tab prints the `PostData_`, the `CheckCode`, and the query string it gets by decrypting `PostData_` again. The first two lines match the manual.

{{example ezpay/post_data}}

The code sends `Version` `1.4` and amounts that do not follow from a 5% tax, because the manual's sample does, and the output has to match it. Send `1.5` and real arithmetic in your own requests. Give any tab a `PostData_` as its first argument and it decrypts that one in place of its own, which is a quick way to read a request copied from a log. The Ruby tab uses the taiwan_payments gem, whose ezPay support is experimental and needs version 0.3.0 or later.

## Why the padding is done by hand {#padding}

A crypto library pads AES input to 16 bytes by itself. ezPay's samples pad to 32, and its manual says a request padded any other way is refused with `KEY10002`. The two agree whenever the message leaves 1 to 16 bytes of its last 32-byte block free, and differ otherwise, so code that lets the library pad passes some tests and fails others, depending only on the length of the message.

That is why every tab above switches the library's padding off, appends the bytes itself, and removes them itself after decrypting. When reading, accept any count from 1 to 32: a library's own unpadding refuses more than 16.

Integrations that pad to 16 bytes are reported to work too. Padding to 32 is what ezPay documents, so it is the safer choice.

## The two checks {#checks}

`/Api_inv_application/checkBarCode` and `/Api_inv_application/checkLoveCode` ask the Ministry of Finance whether a mobile barcode or a donation code exists. They use the same cipher with a different wrapping:

| Form field | Value |
| --- | --- |
| `MerchantID_` | Your merchant ID |
| `Version` | `1.0` |
| `RespondType` | `JSON` |
| `PostData_` | `TimeStamp` and either `CellphoneBarcode` or `LoveCode`, encrypted as above |
| `CheckValue` | SHA-256 of `HashKey=<your key>&<PostData_>&HashIV=<your IV>`, in uppercase hexadecimal |

The answer's `Result` is encrypted the same way as `PostData_`, and its `CheckCode` is the SHA-256 of `HashIV=<your IV>&<Result>&HashKey=<your key>`, in uppercase hexadecimal. Verify the hash, decrypt `Result`, and read `IsExist`: `Y` or `N`. The answer spells the donation code's field `Lovecode`, with a small c.

## Things that go wrong {#pitfalls}

- **Dropping the underscores.** The form fields are `MerchantID_` and `PostData_`. Without the underscore ezPay answers `KEY10010` or `KEY10011`.
- **Using AES-128.** The key is 32 characters, which selects AES-256. Code copied from an ECPay integration uses the wrong cipher.
- **Base64.** `PostData_` is hexadecimal.
- **NewebPay's keys.** They have the same lengths and still do not work. ezPay issues its own.
- **Sorting or encoding the `CheckCode` fields.** Their order is fixed, and their values go in as they came.
- **A `|` in an item name.** It separates the lines of an invoice, so one inside a name shifts every list.
- **Encoding `CarrierNum` twice.** A mobile barcode may contain `+`, which the query string turns into `%2B`. Encoding it again before that is what the manual describes, and not what ezPay's own plugin does.
- **Keys with whitespace.** A key pasted with a trailing space or newline is no longer 32 bytes.
