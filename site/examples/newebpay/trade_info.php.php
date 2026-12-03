<?php
// Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
// The key, IV and parameters are the sample values from NewebPay's own manual.
// Needs the openssl extension.

const HASH_KEY = '12345678901234567890123456789012';
const HASH_IV = '1234567890123456';

// The parameters as a URL-encoded query string, in any order.
$query = http_build_query([
    'MerchantID' => '3430112',
    'RespondType' => 'JSON',
    'TimeStamp' => 1485232229,
    'Version' => '1.4',
    'MerchantOrderNo' => 'S_1485232229',
    'Amt' => 40,
    'ItemDesc' => 'UnitTest',
]);

// TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
$tradeInfo = bin2hex(openssl_encrypt($query, 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA, HASH_IV));
// TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
$tradeSha = strtoupper(hash('sha256', 'HashKey=' . HASH_KEY . "&{$tradeInfo}&HashIV=" . HASH_IV));

echo $tradeInfo, "\n";
echo $tradeSha, "\n";

// Reading what NewebPay sends back: hex to bytes, then decrypt.
echo openssl_decrypt(hex2bin($tradeInfo), 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA, HASH_IV), "\n";
