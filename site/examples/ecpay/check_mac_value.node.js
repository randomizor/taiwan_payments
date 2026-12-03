// Computes an ECPay CheckMacValue. Node.js standard library only.
const crypto = require("node:crypto");

const HASH_KEY = "pwFHCqoQZGmho4w6"; // ECPay's public test merchant
const HASH_IV = "EkRm7iFT261dpevs";

function checkMacValue(params) {
  // 1. Sort by name, ignoring case, and join with "&".
  const byName = (a, b) => (a.toLowerCase() < b.toLowerCase() ? -1 : 1);
  const query = Object.keys(params)
    .filter((name) => name !== "CheckMacValue")
    .sort(byName)
    .map((name) => `${name}=${params[name]}`)
    .join("&");
  // 2. Put the key in front and the IV behind.
  const wrapped = `HashKey=${HASH_KEY}&${query}&HashIV=${HASH_IV}`;
  // 3. URL-encode as .NET does (space is "+", and - _ . ! * ( ) stay), then lowercase.
  const encoded = encodeURIComponent(wrapped)
    .replace(/%20/g, "+")
    .replace(/~/g, "%7E")
    .replace(/'/g, "%27")
    .toLowerCase();
  // 4. SHA-256, written as uppercase hex.
  return crypto.createHash("sha256").update(encoded).digest("hex").toUpperCase();
}

console.log(
  checkMacValue({
    MerchantID: "3002607",
    MerchantTradeNo: "ecpay20230312153023",
    MerchantTradeDate: "2023/03/12 15:30:23",
    PaymentType: "aio",
    TotalAmount: 30000,
    TradeDesc: "促銷方案",
    ItemName: "Apple iphone 15",
    ReturnURL: "https://www.ecpay.com.tw/receive.php",
    ChoosePayment: "ALL",
    EncryptType: 1,
  })
);
