// Encrypts and decrypts the Data of an ECPay e-invoice request. Go standard library only.
package main

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"encoding/base64"
	"fmt"
	"net/url"
)

var (
	hashKey = []byte("ejCk326UnaZWKisg") // ECPay's public e-invoice test merchant
	hashIV  = []byte("q9jcZX8Ib9LM8wYk")
)

// JSON text -> URL-encode -> AES-128-CBC with PKCS7 padding -> Base64
func encrypt(json string) (string, error) {
	block, err := aes.NewCipher(hashKey)
	if err != nil {
		return "", err
	}
	plain := []byte(url.QueryEscape(json))
	pad := aes.BlockSize - len(plain)%aes.BlockSize
	plain = append(plain, bytes.Repeat([]byte{byte(pad)}, pad)...)
	out := make([]byte, len(plain))
	cipher.NewCBCEncrypter(block, hashIV).CryptBlocks(out, plain)
	return base64.StdEncoding.EncodeToString(out), nil
}

// Base64 -> AES-128-CBC -> URL-decode -> JSON text
func decrypt(data string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(data)
	if err != nil {
		return "", err
	}
	block, err := aes.NewCipher(hashKey)
	if err != nil {
		return "", err
	}
	if len(raw) == 0 || len(raw)%aes.BlockSize != 0 {
		return "", fmt.Errorf("data is not a whole number of AES blocks")
	}
	plain := make([]byte, len(raw))
	cipher.NewCBCDecrypter(block, hashIV).CryptBlocks(plain, raw)
	pad := int(plain[len(plain)-1])
	if pad < 1 || pad > aes.BlockSize {
		return "", fmt.Errorf("bad padding: wrong key or IV")
	}
	return url.QueryUnescape(string(plain[:len(plain)-pad]))
}

func main() {
	data, err := encrypt(`{"Name":"Test","ID":"A123456789"}`)
	if err != nil {
		panic(err)
	}
	fmt.Println(data)
	json, err := decrypt(data)
	if err != nil {
		panic(err)
	}
	fmt.Println(json)
}
