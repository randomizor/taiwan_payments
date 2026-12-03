#!/usr/bin/env bash
# Sends your endpoint the callback ECPay sends after a card payment, signed
# with the public test keys. Needs bash, curl, jq and openssl.
set -euo pipefail

ENDPOINT="${1:-http://localhost:3000/webhooks/ecpay/payment}"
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

PARAMS="MerchantID=3002607
MerchantTradeNo=ORD1001
StoreID=
TradeNo=2612031748190001
TradeAmt=1200
TradeDate=2026/12/03 17:48:19
CustomField1=
CustomField2=
CustomField3=
CustomField4=
RtnCode=1
RtnMsg=交易成功
PaymentDate=2026/12/03 17:50:12
PaymentType=Credit_CreditCard
PaymentTypeChargeFee=25
SimulatePaid=0"
MAC=$(printf '%s\n' "$PARAMS" | check_mac_value)

FIELDS=()
while IFS='=' read -r name value; do
  FIELDS+=(--data-urlencode "${name}=${value}")
done <<< "$PARAMS"

# A correct endpoint answers with exactly 1|OK.
curl -sS "$ENDPOINT" "${FIELDS[@]}" --data-urlencode "CheckMacValue=${MAC}"
echo
