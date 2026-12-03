"""Computes an ECPay CheckMacValue. Python standard library only."""
import hashlib
from urllib.parse import quote_plus

HASH_KEY = "pwFHCqoQZGmho4w6"  # ECPay's public test merchant
HASH_IV = "EkRm7iFT261dpevs"


def check_mac_value(params):
    # 1. Sort by name, ignoring case, and join with "&".
    names = sorted((name for name in params if name != "CheckMacValue"), key=str.lower)
    query = "&".join(f"{name}={params[name]}" for name in names)
    # 2. Put the key in front and the IV behind.
    wrapped = f"HashKey={HASH_KEY}&{query}&HashIV={HASH_IV}"
    # 3. URL-encode as .NET does (space is "+", and - _ . ! * ( ) stay), then lowercase.
    encoded = quote_plus(wrapped, safe="-_.!*()").replace("~", "%7E").lower()
    # 4. SHA-256, written as uppercase hex.
    return hashlib.sha256(encoded.encode("utf-8")).hexdigest().upper()


print(
    check_mac_value(
        {
            "MerchantID": "3002607",
            "MerchantTradeNo": "ecpay20230312153023",
            "MerchantTradeDate": "2023/03/12 15:30:23",
            "PaymentType": "aio",
            "TotalAmount": 30000,
            "TradeDesc": "促銷方案",
            "ItemName": "Apple iphone 15",
            "ReturnURL": "https://www.ecpay.com.tw/receive.php",
            "ChoosePayment": "ALL",
            "EncryptType": 1,
        }
    )
)
