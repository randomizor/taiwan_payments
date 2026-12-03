<?php
// Builds ezPay's PostData_, computes the CheckCode of an answer, then decrypts
// PostData_ again. The key, IV and fields are the sample values from ezPay's
// own manual. Needs the openssl extension.

const HASH_KEY = 'abcdefghijklmnopqrstuvwxyzabcdef';
const HASH_IV = '1234567891234567';

// The fields as a URL-encoded query string.
$query = http_build_query([
    'RespondType' => 'JSON',
    'Version' => '1.4',
    'TimeStamp' => '1444963784',
    'TransNum' => '',
    'MerchantOrderNo' => '201409170000001',
    'BuyerName' => '王大品',
    'BuyerUBN' => '54352706',
    'BuyerAddress' => '台北市南港區南港路二段97號8樓',
    'BuyerEmail' => '54352706@pay2go.com',
    'Category' => 'B2B',
    'TaxType' => '1',
    'TaxRate' => '5',
    'Amt' => '490',
    'TaxAmt' => '10',
    'TotalAmt' => '500',
    'CarrierType' => '',
    'CarrierNum' => '',
    'LoveCode' => '',
    'PrintFlag' => 'Y',
    'ItemName' => '商品一|商品二',
    'ItemCount' => '1|2',
    'ItemUnit' => '個|個',
    'ItemPrice' => '300|100',
    'ItemAmt' => '300|200',
    'Comment' => '備註',
    'CreateStatusTime' => '',
    'Status' => '1',
]);

// PostData_: ezPay pads to a 32-byte block, twice what AES needs, so the
// padding is added by hand and openssl's own is switched off.
$padding = 32 - (strlen($query) % 32);
$padded = $query . str_repeat(chr($padding), $padding);
$postData = bin2hex(openssl_encrypt($padded, 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA | OPENSSL_ZERO_PADDING, HASH_IV));
echo $postData, "\n";

// CheckCode: SHA-256 of the IV, five fields of the answer in this order, and
// the key, written as uppercase hex. Compare it with the CheckCode ezPay sent.
$answer = [
    'InvoiceTransNo' => '14061313541640927',
    'MerchantID' => '3622183',
    'MerchantOrderNo' => '201409170000001',
    'RandomNum' => '0142',
    'TotalAmt' => '500',
];
$pairs = [];
foreach ($answer as $name => $value) {
    $pairs[] = "{$name}={$value}";
}
echo strtoupper(hash('sha256', 'HashIV=' . HASH_IV . '&' . implode('&', $pairs) . '&HashKey=' . HASH_KEY)), "\n";

// Reading a PostData_ back: hex to bytes, decrypt, then drop the padding.
// Pass a PostData_ as the first argument to read that one instead.
$received = $argv[1] ?? $postData;
$plain = (string) openssl_decrypt(hex2bin($received), 'aes-256-cbc', HASH_KEY, OPENSSL_RAW_DATA | OPENSSL_ZERO_PADDING, HASH_IV);
// The last byte says how many bytes to drop, from 1 to 32.
$padding = ord(substr($plain, -1));
if ($padding < 1 || $padding > 32) {
    throw new RuntimeException('bad padding: wrong key or IV');
}
echo substr($plain, 0, -$padding), "\n";
