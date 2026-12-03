#!/usr/bin/env bash
# Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
# Needs bash, openssl and perl. The key, IV and parameters are the sample
# values from NewebPay's own manual.
set -euo pipefail

HASH_KEY="12345678901234567890123456789012"
HASH_IV="1234567890123456"

hex() { od -An -tx1 | tr -d ' \n'; }
aes() { openssl enc "$1" -aes-256-cbc -K "$(printf '%s' "$HASH_KEY" | hex)" -iv "$(printf '%s' "$HASH_IV" | hex)"; }

# The parameters as a URL-encoded query string, in any order.
QUERY="MerchantID=3430112&RespondType=JSON&TimeStamp=1485232229&Version=1.4&MerchantOrderNo=S_1485232229&Amt=40&ItemDesc=UnitTest"

# TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
TRADE_INFO=$(printf '%s' "$QUERY" | aes -e | hex)
# TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
TRADE_SHA=$(printf 'HashKey=%s&%s&HashIV=%s' "$HASH_KEY" "$TRADE_INFO" "$HASH_IV" \
  | openssl dgst -sha256 -r | cut -d' ' -f1 | tr 'a-f' 'A-F')

echo "$TRADE_INFO"
echo "$TRADE_SHA"

# Reading what NewebPay sends back: hex to bytes, then decrypt.
printf '%s' "$TRADE_INFO" | perl -ne 'print pack("H*", $_)' | aes -d
echo
