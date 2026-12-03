require "taiwan_payments"

invoices = TaiwanPayments::ECPay::InvoiceClient.sandbox # ECPay's public e-invoice test merchant
record = invoices.find(order_no: ARGV.fetch(0))

if record.nil?
  puts "ECPay has no invoice for this order"
else
  puts "#{record.invoice_no}: NT$#{record.total}, #{record.voided? ? "voided" : "valid"}, NT$#{record.remaining_allowance_amount} left to credit"
end
