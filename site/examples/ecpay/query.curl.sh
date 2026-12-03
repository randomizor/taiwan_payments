#!/usr/bin/env bash
# Asks ECPay for the state of an order. Needs bash, curl, jq and openssl.
set -euo pipefail

ORDER_NO="${1:-ORD1001}"
MERCHANT_ID="3002607" # ECPay's public test merchant
HASH_KEY="pwFHCqoQZGmho4w6"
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

TIMESTAMP=$(date +%s) # ECPay refuses a request more than 3 minutes old
MAC=$(check_mac_value <<PARAMS
MerchantID=${MERCHANT_ID}
MerchantTradeNo=${ORDER_NO}
TimeStamp=${TIMESTAMP}
PARAMS
)

curl -sS https://payment-stage.ecpay.com.tw/Cashier/QueryTradeInfo/V5 \
  --data-urlencode "MerchantID=${MERCHANT_ID}" \
  --data-urlencode "MerchantTradeNo=${ORDER_NO}" \
  --data-urlencode "TimeStamp=${TIMESTAMP}" \
  --data-urlencode "CheckMacValue=${MAC}"
echo
