"""Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.

The key, IV and parameters are the sample values from NewebPay's own manual.
Needs the cryptography package: pip install cryptography
"""
import hashlib
import sys
from urllib.parse import urlencode

from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

HASH_KEY = "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn"
HASH_IV = "C6AcmfqJILwgnhIP"


def aes():
    return Cipher(algorithms.AES(HASH_KEY.encode()), modes.CBC(HASH_IV.encode()))


# The parameters as a URL-encoded query string, in any order.
query = urlencode(
    {
        "MerchantID": "MS127874575",
        "RespondType": "String",
        "TimeStamp": 1695795410,
        "Version": "2.0",
        "MerchantOrderNo": "Vanespl_ec_1695795410",
        "Amt": 30,
        "ItemDesc": "test",
        "NotifyURL": "https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb",
    }
)

# TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
padder = padding.PKCS7(128).padder()
encryptor = aes().encryptor()
padded = padder.update(query.encode("utf-8")) + padder.finalize()
trade_info = (encryptor.update(padded) + encryptor.finalize()).hex()
# TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
trade_sha = hashlib.sha256(f"HashKey={HASH_KEY}&{trade_info}&HashIV={HASH_IV}".encode()).hexdigest().upper()

print(trade_info)
print(trade_sha)

# Reading what NewebPay sends back: hex to bytes, then decrypt.
# Pass a TradeInfo as the first argument to read that one instead.
received = sys.argv[1] if len(sys.argv) > 1 else trade_info
decryptor = aes().decryptor()
padded = decryptor.update(bytes.fromhex(received)) + decryptor.finalize()
# NewebPay pads to a 32-byte block, which a PKCS7(128) unpadder rejects. So the
# padding comes off by hand: the last byte says how many bytes to drop, from 1 to 32.
pad = padded[-1]
if not 1 <= pad <= 32:
    raise ValueError("bad padding: wrong key or IV")
print(padded[:-pad].decode("utf-8"))
