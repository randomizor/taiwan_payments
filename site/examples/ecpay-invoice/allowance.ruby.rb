require "taiwan_payments"

invoice_no, invoice_date = ARGV # for example AB12345678 2026-12-03
invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox # ECPay's public e-invoice test merchant

credit = invoices.allowance(invoice_no: invoice_no, issued_on: invoice_date, items: [{name: "Shipping", unit_price: 50}])
puts "Allowance #{credit.allowance_no}, NT$#{credit.remaining_amount} left to credit"
