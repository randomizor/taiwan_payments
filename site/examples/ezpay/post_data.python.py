"""Builds ezPay's PostData_, computes the CheckCode of an answer, then decrypts
PostData_ again.

The key, IV and fields are the sample values from ezPay's own manual.
Needs the cryptography package: pip install cryptography
"""
import hashlib
import sys
from urllib.parse import urlencode

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

HASH_KEY = "abcdefghijklmnopqrstuvwxyzabcdef"
HASH_IV = "1234567891234567"


def aes():
    return Cipher(algorithms.AES(HASH_KEY.encode()), modes.CBC(HASH_IV.encode()))


# The fields as a URL-encoded query string.
query = urlencode(
    {
        "RespondType": "JSON",
        "Version": "1.4",
        "TimeStamp": "1444963784",
        "TransNum": "",
        "MerchantOrderNo": "201409170000001",
        "BuyerName": "王大品",
        "BuyerUBN": "54352706",
        "BuyerAddress": "台北市南港區南港路二段97號8樓",
        "BuyerEmail": "54352706@pay2go.com",
        "Category": "B2B",
        "TaxType": "1",
        "TaxRate": "5",
        "Amt": "490",
        "TaxAmt": "10",
        "TotalAmt": "500",
        "CarrierType": "",
        "CarrierNum": "",
        "LoveCode": "",
        "PrintFlag": "Y",
        "ItemName": "商品一|商品二",
        "ItemCount": "1|2",
        "ItemUnit": "個|個",
        "ItemPrice": "300|100",
        "ItemAmt": "300|200",
        "Comment": "備註",
        "CreateStatusTime": "",
        "Status": "1",
    }
).encode("utf-8")

# PostData_: ezPay pads to a 32-byte block, twice what AES needs, so the
# padding is added by hand.
pad = 32 - len(query) % 32
encryptor = aes().encryptor()
post_data = (encryptor.update(query + bytes([pad]) * pad) + encryptor.finalize()).hex()
print(post_data)

# CheckCode: SHA-256 of the IV, five fields of the answer in this order, and
# the key, written as uppercase hex. Compare it with the CheckCode ezPay sent.
answer = {
    "InvoiceTransNo": "14061313541640927",
    "MerchantID": "3622183",
    "MerchantOrderNo": "201409170000001",
    "RandomNum": "0142",
    "TotalAmt": "500",
}
fields = "&".join(f"{name}={value}" for name, value in answer.items())
print(hashlib.sha256(f"HashIV={HASH_IV}&{fields}&HashKey={HASH_KEY}".encode()).hexdigest().upper())

# Reading a PostData_ back: hex to bytes, decrypt, then drop the padding.
# Pass a PostData_ as the first argument to read that one instead.
received = sys.argv[1] if len(sys.argv) > 1 else post_data
decryptor = aes().decryptor()
padded = decryptor.update(bytes.fromhex(received)) + decryptor.finalize()
# The last byte says how many bytes to drop, from 1 to 32.
padding = padded[-1]
if not 1 <= padding <= 32:
    raise ValueError("bad padding: wrong key or IV")
print(padded[:-padding].decode("utf-8"))
