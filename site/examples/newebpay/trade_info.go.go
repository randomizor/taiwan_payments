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
	"os"
	"strings"
)

const (
	hashKey = "Fs5cX1TGqYM2PpdbE14a9H83YQSQF5jn"
	hashIV  = "C6AcmfqJILwgnhIP"
)

func main() {
	// The parameters as a URL-encoded query string, in any order.
	params := [][2]string{
		{"MerchantID", "MS127874575"}, {"RespondType", "String"}, {"TimeStamp", "1695795410"}, {"Version", "2.0"},
		{"MerchantOrderNo", "Vanespl_ec_1695795410"}, {"Amt", "30"}, {"ItemDesc", "test"},
		{"NotifyURL", "https://webhook.site/d4db5ad1-2278-466a-9d66-78585c0dbadb"},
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
	// Pass a TradeInfo as the first argument to read that one instead.
	received := tradeInfo
	if len(os.Args) > 1 {
		received = os.Args[1]
	}
	raw, err := hex.DecodeString(received)
	if err != nil || len(raw) == 0 || len(raw)%aes.BlockSize != 0 {
		panic("TradeInfo is not a whole number of AES blocks")
	}
	plain := make([]byte, len(raw))
	cipher.NewCBCDecrypter(block, []byte(hashIV)).CryptBlocks(plain, raw)
	// NewebPay pads to a 32-byte block, so the last byte says how many bytes
	// to drop, from 1 to 32.
	padding := int(plain[len(plain)-1])
	if padding < 1 || padding > 32 || padding > len(plain) {
		panic("bad padding: wrong key or IV")
	}
	fmt.Println(string(plain[:len(plain)-padding]))
}
