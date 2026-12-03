---
title: CheckMacValue
description: The SHA-256 signature on every ECPay payment message, step by step, with ECPay's published test vector and the encoding details that usually break it.
---

`CheckMacValue` (檢查碼) is a SHA-256 hash of all the fields in a message together with your `HashKey` and `HashIV`. You add it to every request, and you check it on every callback and query response. If it does not match, ECPay rejects the request, and you must reject the callback.

## The algorithm {#algorithm}

1. Take every field in the message except `CheckMacValue` itself.
2. Sort the fields by name from A to Z, **ignoring case**, and join them as `Name=Value` with `&`. Use the raw values here, not URL-encoded ones.
3. Put `HashKey=<your key>&` in front and `&HashIV=<your IV>` at the end.
4. URL-encode the whole string, following the [encoding rules](#encoding) below.
5. Convert the encoded string to lowercase.
6. Hash it with SHA-256 and write the result as uppercase hexadecimal.

## A worked example {#worked-example}

ECPay publishes a test vector. The key is `pwFHCqoQZGmho4w6`, the IV is `EkRm7iFT261dpevs`, and the fields are those in the code further down. If your implementation produces the same strings at each step, it is correct.

After step 2, sorted and joined:

{{file ecpay/check_mac_value.sorted.txt}}

After step 3, with the key and IV:

{{file ecpay/check_mac_value.wrapped.txt}}

After steps 4 and 5, URL-encoded and lowercased:

{{file ecpay/check_mac_value.encoded.txt}}

After step 6, the SHA-256 of that string in uppercase:

{{file ecpay/check_mac_value.out}}

## In code {#code}

Each tab computes the test vector and prints the same value.

{{example ecpay/check_mac_value}}

## The encoding rules {#encoding}

Step 4 is where most implementations go wrong. ECPay's servers encode the way .NET's `HttpUtility.UrlEncode` does, and no other language's standard encoder matches it exactly. The string you hash must follow these rules:

| Character | Must become |
| --- | --- |
| Letters and digits | Unchanged |
| `-` `_` `.` | Unchanged |
| `!` `*` `(` `)` | Unchanged |
| Space | `+` |
| `~` | `%7e` |
| `'` | `%27` |
| Everything else, including `/` `:` `=` `&` and non-ASCII text as UTF-8 bytes | `%xx` |

Because the whole string is lowercased in step 5, the hexadecimal digits in `%xx` end up lowercase too.

Start from your language's form encoder and correct the differences:

| Language | Start with | Then fix |
| --- | --- | --- |
| PHP | `urlencode` | Restore `%21` `%2A` `%28` `%29` to `!` `*` `(` `)` |
| JavaScript | `encodeURIComponent` | `%20` to `+`, `~` to `%7E`, `'` to `%27` |
| Python | `urllib.parse.quote_plus(text, safe="-_.!*()")` | `~` to `%7E` |
| Go | `url.QueryEscape` | Restore `%21` `%2A` `%28` `%29`, and `~` to `%7E` |
| Ruby | `URI.encode_www_form_component` | Restore `%21` `%28` `%29` to `!` `(` `)` |
| Java | `URLEncoder.encode(text, "UTF-8")` | Restore `%21` `%28` `%29` to `!` `(` `)` |
| C# | `HttpUtility.UrlEncode` | Nothing. This is the encoder ECPay uses. |

The test vector contains a space, a slash, a colon and Chinese text, but none of `!`, `*`, `(`, `)`, `~` or `'`. An implementation can pass the vector and still fail on the first product name with a bracket in it. The examples on this page are tested with those characters as well.

## Verifying what ECPay sends {#verifying}

A **callback** arrives as a form post. Decode the form as usual, then run the same algorithm over every field you received except `CheckMacValue`, and compare your result with the one ECPay sent.

- Use all the fields, including ones you have never heard of. ECPay adds fields over time, and they are part of the signature.
- Use only the fields from the POST body. Leave out anything your framework adds, such as route parameters or the query string.
- Compare with a constant-time function when your language has one, so that an attacker cannot learn the signature one character at a time.

A **query response** is different. Its body is `Name=Value` pairs joined by `&`, already in signing order, and the values are not URL-encoded. A value that contains `&` or `=` cannot be split back into fields reliably. So do not parse first: take everything before `&CheckMacValue=` as it stands, apply steps 3 to 6, and compare.

## Things that go wrong {#pitfalls}

- **Sorting with case.** A plain byte sort puts every capital letter before every lowercase one. ECPay sorts without regard to case, which matters as soon as a field such as `card4no` appears in a callback.
- **Encoding each value instead of the whole string.** The `=` and `&` separators are encoded too. Join first, then encode everything once.
- **Lowercasing at the wrong time.** Lowercase after encoding and before hashing.
- **Leaving out empty fields.** A field with an empty value still counts. It is signed as `Name=`.
- **Changing a value after signing.** Trimming whitespace, re-encoding or cutting a long product name between signing and sending breaks the signature. ECPay also shortens `TradeDesc` and `ItemName` values that are too long, and then the signature no longer matches, so shorten them yourself before signing.
- **Leaving out `EncryptType`.** Send `EncryptType=1` and include it in the signature. It selects SHA-256.
- **Using the wrong keys.** The e-invoice product's keys and the other environment's keys both give a well-formed signature that ECPay rejects.

Using Ruby? `taiwan_payments ecpay mac` prints the CheckMacValue for a set of fields from the terminal.
