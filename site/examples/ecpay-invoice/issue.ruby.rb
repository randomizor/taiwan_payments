require "taiwan_payments"

invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox # ECPay's public e-invoice test merchant

invoice = TaiwanPayments::Invoice.new(
  order_no: ARGV.fetch(0, "DEMO#{Time.now.to_i}"),
  buyer: {email: "buyer@example.com"},
  items: [
    {name: "Oolong tea", quantity: 2, unit: "罐", unit_price: 500},
    {name: "Shipping", unit_price: 50}
  ]
)

result = invoices.issue(invoice)
puts "Issued #{result.invoice_no} on #{result.issued_at.strftime("%F")}, random number #{result.random_number}"
