require "taiwan_payments"

payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant
order_no = "DEMO#{Time.now.to_i}"

form = payments.checkout(
  order_no: order_no,
  amount: 100,
  description: "Test order",
  items: ["Oolong tea x1"],
  return_url: "https://example.com/webhooks/ecpay"
)

# A page that submits the signed form as soon as the browser opens it.
File.write("checkout.html", form.to_html)
puts "Wrote checkout.html for order #{order_no}. Open it in a browser to pay."
