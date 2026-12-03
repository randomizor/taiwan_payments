// Builds ezPay's PostData_, computes the CheckCode of an answer, then decrypts
// PostData_ again. The key, IV and fields are the sample values from ezPay's
// own manual. Node.js standard library only.
const crypto = require("node:crypto");

const HASH_KEY = "abcdefghijklmnopqrstuvwxyzabcdef";
const HASH_IV = "1234567891234567";

// The fields as a URL-encoded query string.
const query = new URLSearchParams({
  RespondType: "JSON",
  Version: "1.4",
  TimeStamp: "1444963784",
  TransNum: "",
  MerchantOrderNo: "201409170000001",
  BuyerName: "王大品",
  BuyerUBN: "54352706",
  BuyerAddress: "台北市南港區南港路二段97號8樓",
  BuyerEmail: "54352706@pay2go.com",
  Category: "B2B",
  TaxType: "1",
  TaxRate: "5",
  Amt: "490",
  TaxAmt: "10",
  TotalAmt: "500",
  CarrierType: "",
  CarrierNum: "",
  LoveCode: "",
  PrintFlag: "Y",
  ItemName: "商品一|商品二",
  ItemCount: "1|2",
  ItemUnit: "個|個",
  ItemPrice: "300|100",
  ItemAmt: "300|200",
  Comment: "備註",
  CreateStatusTime: "",
  Status: "1",
}).toString();

// PostData_: ezPay pads to a 32-byte block, twice what AES needs, so the
// padding is added by hand and the built-in one is switched off.
const plain = Buffer.from(query, "utf8");
const pad = 32 - (plain.length % 32);
const cipher = crypto.createCipheriv("aes-256-cbc", HASH_KEY, HASH_IV).setAutoPadding(false);
const postData = Buffer.concat([cipher.update(Buffer.concat([plain, Buffer.alloc(pad, pad)])), cipher.final()]).toString("hex");
console.log(postData);

// CheckCode: SHA-256 of the IV, five fields of the answer in this order, and
// the key, written as uppercase hex. Compare it with the CheckCode ezPay sent.
const answer = [
  ["InvoiceTransNo", "14061313541640927"],
  ["MerchantID", "3622183"],
  ["MerchantOrderNo", "201409170000001"],
  ["RandomNum", "0142"],
  ["TotalAmt", "500"],
];
const fields = answer.map(([name, value]) => `${name}=${value}`).join("&");
console.log(crypto.createHash("sha256").update(`HashIV=${HASH_IV}&${fields}&HashKey=${HASH_KEY}`).digest("hex").toUpperCase());

// Reading a PostData_ back: hex to bytes, decrypt, then drop the padding.
// Pass a PostData_ as the first argument to read that one instead.
const received = process.argv[2] ?? postData;
const decipher = crypto.createDecipheriv("aes-256-cbc", HASH_KEY, HASH_IV).setAutoPadding(false);
const padded = Buffer.concat([decipher.update(received, "hex"), decipher.final()]);
// The last byte says how many bytes to drop, from 1 to 32.
const padding = padded[padded.length - 1];
if (padding < 1 || padding > 32) throw new Error("bad padding: wrong key or IV");
console.log(padded.subarray(0, padded.length - padding).toString("utf8"));
