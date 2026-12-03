#!/usr/bin/env bash
# Looks up an e-invoice by your order number. Needs bash, curl, jq and openssl.
# Usage: find.curl.sh ORDER_NO
set -euo pipefail

MERCHANT_ID="2000132" # ECPay's public e-invoice test merchant
HASH_KEY="ejCk326UnaZWKisg"
HASH_IV="q9jcZX8Ib9LM8wYk"

hex() { printf '%s' "$1" | od -An -tx1 | tr -d ' \n'; }

# JSON text -> URL-encode -> AES-128-CBC with PKCS7 padding -> Base64
encrypt() {
  jq -rn --arg s "$1" '$s | @uri' | tr -d '\n' \
    | openssl enc -aes-128-cbc -K "$(hex "$HASH_KEY")" -iv "$(hex "$HASH_IV")" -base64 -A
}

# Base64 -> AES-128-CBC -> URL-decode -> JSON text
decrypt() {
  local encoded
  encoded=$(printf '%s' "$1" | openssl enc -d -aes-128-cbc -K "$(hex "$HASH_KEY")" -iv "$(hex "$HASH_IV")" -base64 -A)
  printf '%b' "$(printf '%s' "$encoded" | sed -e 's/+/ /g' -e 's/%/\\x/g')"
}

# Wraps the encrypted Data in ECPay's envelope, posts it, and prints the decrypted answer.
call() {
  local body response encrypted
  body=$(jq -cn --arg merchant "$MERCHANT_ID" --arg data "$(encrypt "$2")" --argjson now "$(date +%s)" \
    '{MerchantID: $merchant, RqHeader: {Timestamp: $now}, Data: $data}')
  response=$(curl -sS "https://einvoice-stage.ecpay.com.tw$1" -H 'Content-Type: application/json' -d "$body")
  # TransCode 1 means ECPay could read the request. The result itself is inside Data.
  echo "$response" | jq -c '{TransCode, TransMsg}'
  encrypted=$(echo "$response" | jq -r '.Data // empty')
  if [ -n "$encrypted" ]; then decrypt "$encrypted" | jq "${3:-.}"; fi
}

ORDER_NO="$1"
DATA=$(jq -cn --arg merchant "$MERCHANT_ID" --arg order "$ORDER_NO" '{MerchantID: $merchant, RelateNumber: $order}')

# The full answer is long, so print the fields that matter most.
call /B2CInvoice/GetIssue "$DATA" \
  '{RtnCode, RtnMsg, IIS_Number, IIS_Relate_Number, IIS_Sales_Amount, IIS_Create_Date, IIS_Invalid_Status, IIS_Remain_Allowance_Amt}'
