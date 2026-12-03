require "taiwan_payments"

invoice_no, invoice_date = ARGV # for example AB12345678 2026-12-03
invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox # ECPay's public e-invoice test merchant

invoices.void(invoice_no: invoice_no, issued_on: invoice_date, reason: "Order cancelled")
puts "Voided #{invoice_no}"
