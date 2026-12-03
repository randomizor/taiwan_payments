#!/usr/bin/env bash
# Computes an ECPay CheckMacValue. Needs bash, jq and openssl.
set -euo pipefail

HASH_KEY="pwFHCqoQZGmho4w6" # ECPay's public test merchant
HASH_IV="EkRm7iFT261dpevs"

# Reads one Name=Value per line and prints the CheckMacValue.
check_mac_value() {
  local query encoded
  # 1. Sort by name, ignoring case, and join with "&".
  query=$(LC_ALL=C sort -f -t '=' -k1,1 | paste -sd'&' -)
  # 2. Put the key in front and the IV behind.
  query="HashKey=${HASH_KEY}&${query}&HashIV=${HASH_IV}"
  # 3. URL-encode as .NET does (space is "+", and - _ . ! * ( ) stay), then lowercase.
  encoded=$(jq -rn --arg s "$query" '$s | @uri' \
    | sed -e 's/%20/+/g' -e 's/%21/!/g' -e 's/%2A/*/g' -e 's/%28/(/g' -e 's/%29/)/g' -e 's/~/%7E/g' -e "s/'/%27/g" \
    | tr 'A-Z' 'a-z')
  # 4. SHA-256, written as uppercase hex.
  printf '%s' "$encoded" | openssl dgst -sha256 -r | cut -d' ' -f1 | tr 'a-f' 'A-F'
}

check_mac_value <<'PARAMS'
MerchantID=3002607
MerchantTradeNo=ecpay20230312153023
MerchantTradeDate=2023/03/12 15:30:23
PaymentType=aio
TotalAmount=30000
TradeDesc=促銷方案
ItemName=Apple iphone 15
ReturnURL=https://www.ecpay.com.tw/receive.php
ChoosePayment=ALL
EncryptType=1
PARAMS
