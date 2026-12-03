require "taiwan_payments"

payments = TaiwanPayments::ECPay::PaymentClient.sandbox # ECPay's public test merchant
trade = payments.query(order_no: ARGV.fetch(0, "ORD1001"))

if trade.nil?
  puts "ECPay has no such order"
else
  puts "#{trade.order_no}: #{trade.status}, NT$#{trade.amount}, ECPay trade #{trade.trade_no}"
end
