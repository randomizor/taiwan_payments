#!/usr/bin/env bash
# Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
# Needs bash, openssl and perl. The key, IV and parameters are the sample
# values from NewebPay's own manual.
set -euo pipefail

HASH_KEY="Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn"
HASH_IV="C6AcmfqJILwgnhIP"

hex() { od -An -tx1 | tr -d ' \n'; }
aes() { openssl enc "$@" -aes-256-cbc -K "$(printf '%s' "$HASH_KEY" | hex)" -iv "$(printf '%s' "$HASH_IV" | hex)"; }

# The parameters as a URL-encoded query string, in any order.
QUERY="MerchantID=MS127874575&RespondType=String&TimeStamp=1695795410&Version=2.0&MerchantOrderNo=Vanespl_ec_1695795410&Amt=30&ItemDesc=test&NotifyURL=https%3A%2F%2Fwebhook.site%2Fd4db5ad1-2278-466a-9d66-78585c0dbadb"

# TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
TRADE_INFO=$(printf '%s' "$QUERY" | aes -e | hex)
# TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
TRADE_SHA=$(printf 'HashKey=%s&%s&HashIV=%s' "$HASH_KEY" "$TRADE_INFO" "$HASH_IV" \
  | openssl dgst -sha256 -r | cut -d' ' -f1 | tr 'a-f' 'A-F')

echo "$TRADE_INFO"
echo "$TRADE_SHA"

# Reading what NewebPay sends back: hex to bytes, then decrypt.
# Pass a TradeInfo as the first argument to read that one instead.
RECEIVED="${1:-$TRADE_INFO}"
# NewebPay pads to a 32-byte block, which openssl's own unpadding rejects. So
# it is switched off with -nopad, and the last byte says how many bytes to
# drop, from 1 to 32.
printf '%s' "$RECEIVED" | perl -ne 'print pack("H*", $_)' | aes -d -nopad | perl -0777 -pe '
  my $padding = ord(substr($_, -1));
  die "bad padding: wrong key or IV\n" if $padding < 1 || $padding > 32;
  $_ = substr($_, 0, -$padding);
'
echo
