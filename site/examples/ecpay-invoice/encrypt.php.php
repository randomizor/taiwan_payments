<?php
// Encrypts and decrypts the Data of an ECPay e-invoice request. Needs the openssl extension.

const HASH_KEY = 'ejCk326UnaZWKisg'; // ECPay's public e-invoice test merchant
const HASH_IV = 'q9jcZX8Ib9LM8wYk';

// JSON text -> URL-encode -> AES-128-CBC with PKCS7 padding -> Base64
function encrypt(array $data): string
{
    return openssl_encrypt(urlencode(json_encode($data)), 'aes-128-cbc', HASH_KEY, 0, HASH_IV);
}

// Base64 -> AES-128-CBC -> URL-decode -> JSON text
function decrypt(string $data): array
{
    return json_decode(urldecode(openssl_decrypt($data, 'aes-128-cbc', HASH_KEY, 0, HASH_IV)), true);
}

$data = encrypt(['Name' => 'Test', 'ID' => 'A123456789']);
echo $data, "\n";
echo json_encode(decrypt($data)), "\n";
