"""Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.

The key, IV and parameters are the sample values from NewebPay's own manual.
Needs the cryptography package: pip install cryptography
"""
import hashlib
from urllib.parse import urlencode

from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

HASH_KEY = "12345678901234567890123456789012"
HASH_IV = "1234567890123456"


def aes():
    return Cipher(algorithms.AES(HASH_KEY.encode()), modes.CBC(HASH_IV.encode()))


# The parameters as a URL-encoded query string, in any order.
query = urlencode(
    {
        "MerchantID": "3430112",
        "RespondType": "JSON",
        "TimeStamp": 1485232229,
        "Version": "1.4",
        "MerchantOrderNo": "S_1485232229",
        "Amt": 40,
        "ItemDesc": "UnitTest",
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
decryptor = aes().decryptor()
unpadder = padding.PKCS7(128).unpadder()
padded = decryptor.update(bytes.fromhex(trade_info)) + decryptor.finalize()
print((unpadder.update(padded) + unpadder.finalize()).decode("utf-8"))
