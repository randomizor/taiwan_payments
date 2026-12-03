require "net/http"
require "taiwan_payments"
require "taiwan_payments/testing"

endpoint = URI(ARGV.fetch(0, "http://localhost:3000/webhooks/ecpay/payment"))
payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant

# The fields ECPay sends after a card payment, signed with the client's keys.
fields = TaiwanPayments::Testing.ecpay_payment_notification(payments, order_no: "ORD1001", amount: 1200)

# A correct endpoint answers with exactly 1|OK.
puts Net::HTTP.post_form(endpoint, fields).body
