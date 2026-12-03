// Builds ezPay's PostData_, computes the CheckCode of an answer, then decrypts
// PostData_ again. The key, IV and fields are the sample values from ezPay's
// own manual. Go standard library only.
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
	hashKey = "abcdefghijklmnopqrstuvwxyzabcdef"
	hashIV  = "1234567891234567"
)

func main() {
	// The fields as a URL-encoded query string.
	params := [][2]string{
		{"RespondType", "JSON"}, {"Version", "1.4"}, {"TimeStamp", "1444963784"}, {"TransNum", ""},
		{"MerchantOrderNo", "201409170000001"}, {"BuyerName", "王大品"}, {"BuyerUBN", "54352706"},
		{"BuyerAddress", "台北市南港區南港路二段97號8樓"}, {"BuyerEmail", "54352706@pay2go.com"}, {"Category", "B2B"},
		{"TaxType", "1"}, {"TaxRate", "5"}, {"Amt", "490"}, {"TaxAmt", "10"}, {"TotalAmt", "500"},
		{"CarrierType", ""}, {"CarrierNum", ""}, {"LoveCode", ""}, {"PrintFlag", "Y"},
		{"ItemName", "商品一|商品二"}, {"ItemCount", "1|2"}, {"ItemUnit", "個|個"}, {"ItemPrice", "300|100"}, {"ItemAmt", "300|200"},
		{"Comment", "備註"}, {"CreateStatusTime", ""}, {"Status", "1"},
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

	// PostData_: ezPay pads to a 32-byte block, twice what AES needs.
	pad := 32 - len(query)%32
	padded := append(query, bytes.Repeat([]byte{byte(pad)}, pad)...)
	encrypted := make([]byte, len(padded))
	cipher.NewCBCEncrypter(block, []byte(hashIV)).CryptBlocks(encrypted, padded)
	postData := hex.EncodeToString(encrypted)
	fmt.Println(postData)

	// CheckCode: SHA-256 of the IV, five fields of the answer in this order,
	// and the key, written as uppercase hex. Compare it with the CheckCode
	// ezPay sent.
	answer := [][2]string{
		{"InvoiceTransNo", "14061313541640927"}, {"MerchantID", "3622183"}, {"MerchantOrderNo", "201409170000001"},
		{"RandomNum", "0142"}, {"TotalAmt", "500"},
	}
	fields := make([]string, len(answer))
	for i, pair := range answer {
		fields[i] = pair[0] + "=" + pair[1]
	}
	fmt.Printf("%X\n", sha256.Sum256([]byte("HashIV="+hashIV+"&"+strings.Join(fields, "&")+"&HashKey="+hashKey)))

	// Reading a PostData_ back: hex to bytes, decrypt, then drop the padding.
	// Pass a PostData_ as the first argument to read that one instead.
	received := postData
	if len(os.Args) > 1 {
		received = os.Args[1]
	}
	raw, err := hex.DecodeString(received)
	if err != nil || len(raw) == 0 || len(raw)%aes.BlockSize != 0 {
		panic("PostData_ is not a whole number of AES blocks")
	}
	plain := make([]byte, len(raw))
	cipher.NewCBCDecrypter(block, []byte(hashIV)).CryptBlocks(plain, raw)
	// The last byte says how many bytes to drop, from 1 to 32.
	padding := int(plain[len(plain)-1])
	if padding < 1 || padding > 32 || padding > len(plain) {
		panic("bad padding: wrong key or IV")
	}
	fmt.Println(string(plain[:len(plain)-padding]))
}
