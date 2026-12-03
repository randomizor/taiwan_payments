// Encrypts and decrypts the Data of an ECPay e-invoice request. Node.js standard library only.
const crypto = require("node:crypto");

const HASH_KEY = "ejCk326UnaZWKisg"; // ECPay's public e-invoice test merchant
const HASH_IV = "q9jcZX8Ib9LM8wYk";

// JSON text -> URL-encode -> AES-128-CBC with PKCS7 padding -> Base64
function encrypt(data) {
  const cipher = crypto.createCipheriv("aes-128-cbc", HASH_KEY, HASH_IV);
  const encoded = encodeURIComponent(JSON.stringify(data));
  return Buffer.concat([cipher.update(encoded, "utf8"), cipher.final()]).toString("base64");
}

// Base64 -> AES-128-CBC -> URL-decode -> JSON text
function decrypt(data) {
  const decipher = crypto.createDecipheriv("aes-128-cbc", HASH_KEY, HASH_IV);
  const encoded = Buffer.concat([decipher.update(data, "base64"), decipher.final()]).toString("utf8");
  // ECPay writes a space as "+", which decodeURIComponent leaves alone.
  return JSON.parse(decodeURIComponent(encoded.replace(/\+/g, "%20")));
}

const data = encrypt({ Name: "Test", ID: "A123456789" });
console.log(data);
console.log(JSON.stringify(decrypt(data)));
