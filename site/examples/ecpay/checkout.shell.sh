#!/usr/bin/env bash
# Builds a signed ECPay checkout and writes a page that sends the browser to it.
# Needs bash, jq and openssl.
set -euo pipefail

MERCHANT_ID="3002607" # ECPay's public test merchant
HASH_KEY="pwFHCqoQZGmho4w6"
HASH_IV="EkRm7iFT261dpevs"
ENDPOINT="https://payment-stage.ecpay.com.tw/Cashier/AioCheckOut/V5"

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

ORDER_NO="DEMO$(date +%s)"
PARAMS="MerchantID=${MERCHANT_ID}
MerchantTradeNo=${ORDER_NO}
MerchantTradeDate=$(TZ=Asia/Taipei date '+%Y/%m/%d %H:%M:%S')
PaymentType=aio
TotalAmount=100
TradeDesc=Test order
ItemName=Oolong tea x1
ReturnURL=https://example.com/webhooks/ecpay
ChoosePayment=ALL
EncryptType=1"
MAC=$(printf '%s\n' "$PARAMS" | check_mac_value)

# ECPay answers with its payment page, so the customer's browser has to send this.
{
  echo "<form id=\"checkout\" method=\"post\" action=\"${ENDPOINT}\">"
  printf '%s\nCheckMacValue=%s\n' "$PARAMS" "$MAC" | while IFS='=' read -r name value; do
    echo "  <input type=\"hidden\" name=\"${name}\" value=\"${value}\">"
  done
  echo '</form>'
  echo '<script>document.getElementById("checkout").submit()</script>'
} > checkout.html

echo "Wrote checkout.html for order ${ORDER_NO}. Open it in a browser to pay."
