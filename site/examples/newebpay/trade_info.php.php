<?php
// Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
// The key, IV and parameters are the sample values from NewebPay's own manual.
// Needs the openssl extension.

const HASH_KEY = 'Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn';
const HASH_IV = 'C6AcmfqJILwgnhIP';

// The parameters as a URL-encoded query string, in any order.
$query = http_build_query([
    'MerchantID' => 'MS127874575',
    'RespondType' => 'String',
    'TimeStamp' => 1695795410,
    'Version' => '2.0',
    'MerchantOrderNo' => 'Vanespl_ec_1695795410',
    'Amt' => 30,
    'ItemDesc' => 'test',
    'NotifyURL' => 'https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb',
]);

// TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
$tradeInfo = bin2hex(openssl_encrypt($query, 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA, HASH_IV));
// TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
$tradeSha = strtoupper(hash('sha256', 'HashKey=' . HASH_KEY . "&{$tradeInfo}&HashIV=" . HASH_IV));

echo $tradeInfo, "\n";
echo $tradeSha, "\n";

// Reading what NewebPay sends back: hex to bytes, then decrypt.
// Pass a TradeInfo as the first argument to read that one instead.
$received = $argv[1] ?? $tradeInfo;
// NewebPay pads to a 32-byte block, which openssl's own unpadding rejects. So
// it is switched off, and the last byte says how many bytes to drop, from 1 to 32.
$padded = (string) openssl_decrypt(hex2bin($received), 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA | OPENSSL_ZERO_PADDING, HASH_IV);
$padding = ord(substr($padded, -1));
if ($padding < 1 || $padding > 32) {
    throw new RuntimeException('bad padding: wrong key or IV');
}
echo substr($padded, 0, -$padding), "\n";
