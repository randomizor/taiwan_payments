// Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
// The key, IV and parameters are the sample values from NewebPay's own manual.
// Node.js standard library only.
const crypto = require("node:crypto");

const HASH_KEY = "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn";
const HASH_IV = "C6AcmfqJILwgnhIP";

// The parameters as a URL-encoded query string, in any order.
const query = new URLSearchParams({
  MerchantID: "MS127874575",
  RespondType: "String",
  TimeStamp: 1695795410,
  Version: "2.0",
  MerchantOrderNo: "Vanespl_ec_1695795410",
  Amt: 30,
  ItemDesc: "test",
  NotifyURL: "https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb",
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
// Pass a TradeInfo as the first argument to read that one instead.
const received = process.argv[2] ?? tradeInfo;
// NewebPay pads to a 32-byte block, which the built-in unpadding rejects. So
// it is switched off, and the last byte says how many bytes to drop, from 1 to 32.
const decipher = crypto.createDecipheriv("aes-256-cbc", HASH_KEY, HASH_IV).setAutoPadding(false);
const padded = Buffer.concat([decipher.update(received, "hex"), decipher.final()]);
const padding = padded[padded.length - 1];
if (padding < 1 || padding > 32) throw new Error("bad padding: wrong key or IV");
console.log(padded.subarray(0, padded.length - padding).toString("utf8"));
