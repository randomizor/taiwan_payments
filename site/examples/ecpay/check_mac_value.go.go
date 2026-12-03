// Computes an ECPay CheckMacValue. Go standard library only.
package main

import (
	"crypto/sha256"
	"fmt"
	"net/url"
	"sort"
	"strings"
)

const (
	hashKey = "pwFHCqoQZGmho4w6" // ECPay's public test merchant
	hashIV  = "EkRm7iFT261dpevs"
)

func checkMacValue(params map[string]string) string {
	// 1. Sort by name, ignoring case, and join with "&".
	names := make([]string, 0, len(params))
	for name := range params {
		if name != "CheckMacValue" {
			names = append(names, name)
		}
	}
	sort.Slice(names, func(i, j int) bool { return strings.ToLower(names[i]) < strings.ToLower(names[j]) })
	pairs := make([]string, len(names))
	for i, name := range names {
		pairs[i] = name + "=" + params[name]
	}
	// 2. Put the key in front and the IV behind.
	wrapped := "HashKey=" + hashKey + "&" + strings.Join(pairs, "&") + "&HashIV=" + hashIV
	// 3. URL-encode as .NET does (space is "+", and - _ . ! * ( ) stay), then lowercase.
	encoded := url.QueryEscape(wrapped)
	encoded = strings.NewReplacer("%21", "!", "%2A", "*", "%28", "(", "%29", ")", "~", "%7E").Replace(encoded)
	encoded = strings.ToLower(encoded)
	// 4. SHA-256, written as uppercase hex.
	return fmt.Sprintf("%X", sha256.Sum256([]byte(encoded)))
}

func main() {
	fmt.Println(checkMacValue(map[string]string{
		"MerchantID":        "3002607",
		"MerchantTradeNo":   "ecpay20230312153023",
		"MerchantTradeDate": "2023/03/12 15:30:23",
		"PaymentType":       "aio",
		"TotalAmount":       "30000",
		"TradeDesc":         "促銷方案",
		"ItemName":          "Apple iphone 15",
		"ReturnURL":         "https://www.ecpay.com.tw/receive.php",
		"ChoosePayment":     "ALL",
		"EncryptType":       "1",
	}))
}
