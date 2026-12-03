// Builds NewebPay's TradeInfo and TradeSha, then decrypts TradeInfo again.
// The key, IV and parameters are the sample values from NewebPay's own manual.
// Go standard library only.
package main

import (
	"bytes"
	"crypto/aes"
	"crypto/cipher"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/url"
	"strings"
)

const (
	hashKey = "12345678901234567890123456789012"
	hashIV  = "1234567890123456"
)

func main() {
	// The parameters as a URL-encoded query string, in any order.
	params := [][2]string{
		{"MerchantID", "3430112"}, {"RespondType", "JSON"}, {"TimeStamp", "1485232229"}, {"Version", "1.4"},
		{"MerchantOrderNo", "S_1485232229"}, {"Amt", "40"}, {"ItemDesc", "UnitTest"},
	}
	pairs := make([]string, len(params))
	for i, pair := range params {
		pairs[i] = url.QueryEscape(pair[0]) + "=" + url.QueryEscape(pair[1])
	}
	query := []byte(strings.Join(pairs, "&"))

	block, err := aes.NewCipher([]byte(hashKey))
	if err != nil {
		panic(err)
	}

	// TradeInfo: AES-256-CBC with PKCS7 padding, written as lowercase hex.
	pad := aes.BlockSize - len(query)%aes.BlockSize
	padded := append(query, bytes.Repeat([]byte{byte(pad)}, pad)...)
	encrypted := make([]byte, len(padded))
	cipher.NewCBCEncrypter(block, []byte(hashIV)).CryptBlocks(encrypted, padded)
	tradeInfo := hex.EncodeToString(encrypted)
	// TradeSha: SHA-256 of the key, TradeInfo and the IV, written as uppercase hex.
	tradeSha := fmt.Sprintf("%X", sha256.Sum256([]byte("HashKey="+hashKey+"&"+tradeInfo+"&HashIV="+hashIV)))

	fmt.Println(tradeInfo)
	fmt.Println(tradeSha)

	// Reading what NewebPay sends back: hex to bytes, then decrypt.
	raw, err := hex.DecodeString(tradeInfo)
	if err != nil || len(raw) == 0 || len(raw)%aes.BlockSize != 0 {
		panic("TradeInfo is not a whole number of AES blocks")
	}
	plain := make([]byte, len(raw))
	cipher.NewCBCDecrypter(block, []byte(hashIV)).CryptBlocks(plain, raw)
	fmt.Println(string(plain[:len(plain)-int(plain[len(plain)-1])]))
}
