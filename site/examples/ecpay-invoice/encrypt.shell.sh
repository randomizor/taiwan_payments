#!/usr/bin/env bash
# Encrypts and decrypts the Data of an ECPay e-invoice request.
# Needs bash, jq and openssl.
set -euo pipefail

HASH_KEY="ejCk326UnaZWKisg" # ECPay's public e-invoice test merchant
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

DATA=$(encrypt '{"Name":"Test","ID":"A123456789"}')
echo "$DATA"
decrypt "$DATA"
echo
