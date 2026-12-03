// Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
// The key, IV and parameters are the sample values from NewebPay's own manual.
// Node.js standard library only.
const crypto = require("node:crypto");

const HASH_KEY = "12345678901234567890123456789012";
const HASH_IV = "1234567890123456";

// The parameters as a URL-encoded query string, in any order.
const query = new URLSearchParams({
  MerchantID: "3430112",
  RespondType: "JSON",
  TimeStamp: 1485232229,
  Version: "1.4",
  MerchantOrderNo: "S_1485232229",
  Amt: 40,
  ItemDesc: "UnitTest",
}).toString();

// TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
const cipher = crypto.createCipheriv("aes-256-cbc", HASH_KEY, HASH_IV);
const tradeInfo = Buffer.concat([cipher.update(query, "utf8"), cipher.final()]).toString("hex");
// TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
const tradeSha = crypto
  .createHash("sha256")
  .update(`HashKey=${HASH_KEY}&${tradeInfo}&HashIV=${HASH_IV}`)
  .digest("hex")
  .toUpperCase();

console.log(tradeInfo);
console.log(tradeSha);

// Reading what NewebPay sends back: hex to bytes, then decrypt.
const decipher = crypto.createDecipheriv("aes-256-cbc", HASH_KEY, HASH_IV);
console.log(Buffer.concat([decipher.update(tradeInfo, "hex"), decipher.final()]).toString("utf8"));
