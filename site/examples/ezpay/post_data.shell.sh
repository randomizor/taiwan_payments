#!/usr/bin/env bash
# Builds ezPay's PostData_, computes the CheckCode of an answer, then decrypts
# PostData_ again. Needs bash, openssl and perl. The key, IV and fields are
# the sample values from ezPay's own manual.
set -euo pipefail

HASH_KEY="abcdefghijklmnopqrstuvwxyzabcdef"
HASH_IV="1234567891234567"

hex() { od -An -tx1 | tr -d ' \n'; }
# -nopad: ezPay's padding is added and removed by hand below.
aes() { openssl enc "$@" -aes-256-cbc -nopad -K "$(printf '%s' "$HASH_KEY" | hex)" -iv "$(printf '%s' "$HASH_IV" | hex)"; }

# The fields as a URL-encoded query string.
QUERY="RespondType=JSON&Version=1.4&TimeStamp=1444963784&TransNum=&MerchantOrderNo=201409170000001"
QUERY+="&BuyerName=%E7%8E%8B%E5%A4%A7%E5%93%81&BuyerUBN=54352706"
QUERY+="&BuyerAddress=%E5%8F%B0%E5%8C%97%E5%B8%82%E5%8D%97%E6%B8%AF%E5%8D%80%E5%8D%97%E6%B8%AF%E8%B7%AF%E4%BA%8C%E6%AE%B597%E8%99%9F8%E6%A8%93"
QUERY+="&BuyerEmail=54352706%40pay2go.com&Category=B2B&TaxType=1&TaxRate=5&Amt=490&TaxAmt=10&TotalAmt=500"
QUERY+="&CarrierType=&CarrierNum=&LoveCode=&PrintFlag=Y"
QUERY+="&ItemName=%E5%95%86%E5%93%81%E4%B8%80%7C%E5%95%86%E5%93%81%E4%BA%8C&ItemCount=1%7C2&ItemUnit=%E5%80%8B%7C%E5%80%8B"
QUERY+="&ItemPrice=300%7C100&ItemAmt=300%7C200&Comment=%E5%82%99%E8%A8%BB&CreateStatusTime=&Status=1"

# PostData_: ezPay pads to a 32-byte block, twice what AES needs.
POST_DATA=$(printf '%s' "$QUERY" | perl -0777 -pe 'my $pad = 32 - length($_) % 32; $_ .= chr($pad) x $pad' | aes -e | hex)
echo "$POST_DATA"

# CheckCode: SHA-256 of the IV, five fields of the answer in this order, and
# the key, written as uppercase hex. Compare it with the CheckCode ezPay sent.
FIELDS="InvoiceTransNo=14061313541640927&MerchantID=3622183&MerchantOrderNo=201409170000001&RandomNum=0142&TotalAmt=500"
printf 'HashIV=%s&%s&HashKey=%s' "$HASH_IV" "$FIELDS" "$HASH_KEY" | openssl dgst -sha256 -r | cut -d' ' -f1 | tr 'a-f' 'A-F'

# Reading a PostData_ back: hex to bytes, decrypt, then drop the padding.
# Pass a PostData_ as the first argument to read that one instead.
RECEIVED="${1:-$POST_DATA}"
# The last byte says how many bytes to drop, from 1 to 32.
printf '%s' "$RECEIVED" | perl -ne 'print pack("H*", $_)' | aes -d | perl -0777 -pe '
  my $padding = ord(substr($_, -1));
  die "bad padding: wrong key or IV\n" if $padding < 1 || $padding > 32;
  $_ = substr($_, 0, -$padding);
'
echo
