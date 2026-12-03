#!/usr/bin/env bash
# Issues a test e-invoice on ECPay's stage environment. Needs bash, curl, jq and openssl.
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

ORDER_NO="${1:-DEMO$(date +%s)}"
DATA=$(jq -cn --arg merchant "$MERCHANT_ID" --arg order "$ORDER_NO" '{
  MerchantID: $merchant,
  RelateNumber: $order,
  CustomerEmail: "buyer@example.com",
  Print: "0",
  Donation: "0",
  CarrierType: "1",
  TaxType: "1",
  SalesAmount: 1050,
  InvType: "07",
  vat: "1",
  Items: [
    {ItemSeq: 1, ItemName: "Oolong tea", ItemCount: 2, ItemWord: "罐", ItemPrice: 500, ItemTaxType: "1", ItemAmount: 1000},
    {ItemSeq: 2, ItemName: "Shipping", ItemCount: 1, ItemWord: "式", ItemPrice: 50, ItemTaxType: "1", ItemAmount: 50}
  ]
}')

call /B2CInvoice/Issue "$DATA"
