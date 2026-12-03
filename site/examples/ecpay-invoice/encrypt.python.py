"""Encrypts and decrypts the Data of an ECPay e-invoice request.

Needs the cryptography package: pip install cryptography
"""
import base64
import json
from urllib.parse import quote_plus, unquote_plus

from cryptography.hazmat.primitives import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

HASH_KEY = b"ejCk326UnaZWKisg"  # ECPay's public e-invoice test merchant
HASH_IV = b"q9jcZX8Ib9LM8wYk"


def encrypt(data):
    """JSON text -> URL-encode -> AES-128-CBC with PKCS7 padding -> Base64"""
    encoded = quote_plus(json.dumps(data, separators=(",", ":"), ensure_ascii=False)).encode("utf-8")
    padder = padding.PKCS7(128).padder()
    encryptor = Cipher(algorithms.AES(HASH_KEY), modes.CBC(HASH_IV)).encryptor()
    padded = padder.update(encoded) + padder.finalize()
    return base64.b64encode(encryptor.update(padded) + encryptor.finalize()).decode("ascii")


def decrypt(data):
    """Base64 -> AES-128-CBC -> URL-decode -> JSON text"""
    decryptor = Cipher(algorithms.AES(HASH_KEY), modes.CBC(HASH_IV)).decryptor()
    unpadder = padding.PKCS7(128).unpadder()
    padded = decryptor.update(base64.b64decode(data)) + decryptor.finalize()
    encoded = unpadder.update(padded) + unpadder.finalize()
    return json.loads(unquote_plus(encoded.decode("utf-8")))


data = encrypt({"Name": "Test", "ID": "A123456789"})
print(data)
print(json.dumps(decrypt(data), separators=(",", ":"), ensure_ascii=False))
