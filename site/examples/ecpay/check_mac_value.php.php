<?php
// Computes an ECPay CheckMacValue. PHP standard library only.

const HASH_KEY = 'pwFHCqoQZGmho4w6'; // ECPay's public test merchant
const HASH_IV = 'EkRm7iFT261dpevs';

function check_mac_value(array $params): string
{
    unset($params['CheckMacValue']);
    // 1. Sort by name, ignoring case, and join with "&".
    uksort($params, 'strcasecmp');
    $pairs = [];
    foreach ($params as $name => $value) {
        $pairs[] = "{$name}={$value}";
    }
    // 2. Put the key in front and the IV behind.
    $wrapped = 'HashKey=' . HASH_KEY . '&' . implode('&', $pairs) . '&HashIV=' . HASH_IV;
    // 3. URL-encode as .NET does (space is "+", and - _ . ! * ( ) stay), then lowercase.
    $encoded = strtolower(urlencode($wrapped));
    $encoded = str_replace(['%21', '%2a', '%28', '%29'], ['!', '*', '(', ')'], $encoded);
    // 4. SHA-256, written as uppercase hex.
    return strtoupper(hash('sha256', $encoded));
}

echo check_mac_value([
    'MerchantID' => '3002607',
    'MerchantTradeNo' => 'ecpay20230312153023',
    'MerchantTradeDate' => '2023/03/12 15:30:23',
    'PaymentType' => 'aio',
    'TotalAmount' => 30000,
    'TradeDesc' => '促銷方案',
    'ItemName' => 'Apple iphone 15',
    'ReturnURL' => 'https://www.ecpay.com.tw/receive.php',
    'ChoosePayment' => 'ALL',
    'EncryptType' => 1,
]), "\n";
